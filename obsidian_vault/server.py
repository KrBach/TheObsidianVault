"""A tiny local web server: serves the game and streams Tally's replies. Standard library only."""

from __future__ import annotations

import hmac
import json
import os
import secrets
import subprocess
import sys
import threading
import time
import urllib.request
import webbrowser
from pathlib import Path
from http.cookies import SimpleCookie
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

from .auth import COOKIE, SESSION_DAYS, Auth, AuthError
from .board import Board, BoardError
from .character import CharacterError, portrait_file
from . import character, ledger as ledger_mod, settings
from .brains import Brain, make_brain, make_guest_brain, write_mcp_config
from .errands import ErrandError, Errands
from .config import REPO_ROOT, Config, load_config, short_path
from .ledger import Ledger, LedgerError
from .moves import MoveLog
from . import vault_rooms
from .art import ArtChoice, ArtError
from .atelier import Atelier, claude_painter
from .plan_usage import PlanUsage
from .assets import list_assets
from .persona import Persona, guest_shelves, load_guest_persona, load_persona, vault_shelves
from .rotation import Rotation
from .brass import Brass, BrassTalk
from .cat import ACTIONS as CAT_ACTIONS, Cat, CatError
from .scheduler import Scheduler, queue_status, queue_view
from .tick import Ticker
from .usage import Meter
from .vellum import VellumParser, tile_at
from .world import World, WorldError

ART_DIR = REPO_ROOT / "art"  # the game's art: assets, portraits, sprites and fonts (the Godot client reads it)
ART_TYPES = {".png", ".jpg", ".jpeg", ".webp", ".ttf", ".woff2", ".json"}  # what the art route hands out
# The shape of the /api/ endpoints (docs/api.md). Raise it whenever an endpoint changes what it takes
# or returns, and regenerate tests/api_examples/ (scripts/api_examples.py). Clients check it at start.
API_VERSION = 1


class Game:
    def __init__(self, cfg: Config):
        self.cfg = cfg
        self.persona: Persona = load_persona(cfg)
        self.brain: Brain = make_brain(cfg, self.persona)
        self.meter = Meter(cfg)
        self.plan_usage = PlanUsage(cfg.state_dir)  # the plan's own figures, from each turn's rate_limit_event
        self.errands = Errands(cfg, on_finish=lambda: self.scheduler.poke())
        self.scheduler = Scheduler(cfg, self.errands, self.meter)  # its timer starts in main()
        for title in self.errands.close_interrupted():  # cut off by the last restart
            print(f"  errand interrupted by the restart: {title}")
        self.board = Board(cfg)
        self.ledger = Ledger(cfg, on_errand=self.errands.start, on_schedule=self.schedule_errand)
        self.moves = MoveLog(cfg.state_dir, cfg.timezone, cfg.fill)
        self.layout = World(cfg.state_dir)
        self.ticker = Ticker(cfg, self.brain, self.errands, queue_note=self.tick_queue_note, layout=self.layout)
        self.cat = Cat(cfg.state_dir)
        self.art = ArtChoice(cfg.state_dir)  # which version of each piece's art shows (art.py)
        self.atelier = Atelier(cfg.state_dir, cfg.atelier_per_day, claude_painter(cfg))  # Tally's paintings
        self.vellum = VellumParser(self.cat, companion=cfg.companion)
        self.brass = Brass(cfg.state_dir)
        self.brass_talk = BrassTalk(cfg, self.brain)
        self.auth = Auth(cfg.state_dir)
        self.guest_brain: Brain = make_guest_brain(cfg, load_guest_persona(cfg))
        self.brain.on_rate_limit = self.guest_brain.on_rate_limit = self.plan_usage.record  # the plan's real usage
        self.rotation = Rotation(cfg, self.brain)  # when OWNER's conversation closes, and the handoff
        self.server = None  # the HTTP server, so Quit can stop it (set in main)
        # "Quit when done" (client mode): the client has gone, the server stays only until the errands
        # running now finish, starts no new ones, then stops by itself (see quit_when_done).
        self.draining = False
        self.drain_poll = 5.0  # seconds between looks at the running errands
        self._drain_thread: threading.Thread | None = None
        self._closing: threading.Thread | None = None  # Tally's last turn, while the client already left
        self.stopped = threading.Event()  # set once shutdown() has been asked for

    def shutdown(self) -> None:
        """Stop serving, from a thread of its own: shutdown() waits for serve_forever to return."""
        self.stopped.set()
        self.rotation.stop()
        if self.server is not None:
            threading.Thread(target=self.server.shutdown, name="quit", daemon=True).start()

    # ---------- "Quit when done": the client leaves, running errands finish first ----------

    def running_errands(self) -> list[dict]:
        return [{"id": r.get("id"), "title": r.get("title", r.get("id"))} for r in self.errands.running()]

    def quit_when_done(self, cue: str | None = None) -> list[dict]:
        """OWNER quit with errands running and chose to let them finish: start no new errands, close the
        conversation in the background (cue "quit": Tally's last turn and handoff), and stop once the
        client is gone (client_gone) and nothing runs any more. Returns the errands it waits for."""
        self.draining = True
        self.scheduler.paused = True
        if cue and self._closing is None:
            self._closing = threading.Thread(target=self._close_quietly, args=(cue,), name="close", daemon=True)
            self._closing.start()
        return self.running_errands()

    def _close_quietly(self, cue: str) -> None:
        try:
            self.rotation.close(cue)
        except Exception as e:  # noqa: BLE001 - a failed handoff never keeps the server up
            print(f"  closing the conversation failed: {type(e).__name__}")

    def attach(self) -> None:
        """A client came back while the server was finishing: it stays, and the queue runs again."""
        self.draining = False
        self.scheduler.paused = False

    def client_gone(self) -> None:
        """The client's end went away (stdin closed, or an attached client's relay said so). Normally the
        server stops at once; after "Quit when done" it stops once the running errands are finished."""
        if not self.draining:
            self.shutdown()
            return
        if self._drain_thread is None or not self._drain_thread.is_alive():
            self._drain_thread = threading.Thread(target=self._drain, name="drain", daemon=True)
            self._drain_thread.start()

    def drain_deadline(self) -> float:
        """The longest the server waits: the errand timeout plus five minutes, so a record stuck at
        "running" can never keep it up for good."""
        return max(60.0, float(self.cfg.errand_timeout_minutes) * 60) + 300

    def _drain(self) -> None:
        deadline = time.monotonic() + self.drain_deadline()
        waited = self.running_errands()
        while self.draining and self.errands.running() and time.monotonic() < deadline:
            time.sleep(self.drain_poll)
        if not self.draining:
            return  # OWNER came back (attach): the server stays
        if self._closing is not None:
            self._closing.join(timeout=300)
        if waited:
            titles = ", ".join(str(r["title"]) for r in waited)
            print(f"  quit when done: finished waiting for {titles}; stopping")
            notify("The Obsidian Vault", f"Errand finished: {titles}. The vault's server has stopped.")
        self.shutdown()

    def atelier_version(self) -> float:
        try:
            return self.atelier.index.stat().st_mtime
        except OSError:
            return 0.0

    def world(self, role: str = "owner") -> dict:
        world = self.layout.load()  # the repo's map plus Tally's own changes
        guest = role != "owner"
        world["shelves"] = guest_shelves(self.cfg) if guest else vault_shelves(self.cfg)
        world["role"] = role
        if not guest:  # the real vault on the shelves and in the Graph Room; read-only (vault_rooms.py)
            vault_rooms.apply(world, self.cfg.core_dir)
        world["names"] = self.names()
        # drop-in sprites (docs/tile-spec.md): art/assets/, with the chosen art versions swapped in (art.py)
        world["asset_paths"] = self.art.resolve(list_assets())
        world["assets"] = list(world["asset_paths"])
        world["paintings"] = [] if guest else self.atelier.hung(None)  # Tally's paintings on every floor's walls (atelier.py)
        cr = world.get("creatures", {})
        if "player" in cr:
            cr["player"] = {**cr["player"], "name": self.cfg.owner}
            if self.cfg.owner_portrait:
                cr["player"]["portrait"] = {**cr["player"].get("portrait", {}), "image": self.cfg.owner_portrait}
        if "tally" in cr:
            cr["tally"] = {**cr["tally"], "name": self.cfg.companion, "desc": self.cfg.fill(cr["tally"].get("desc", ""))}
        world["cat_saved"] = self.cat.get()  # where the cat was, its mood, and how long since it ate
        world["tally_saved"] = self.layout.tally()  # where Tally was when the game last closed
        world["brass_saved"] = {"present": False} if guest else self.brass_state()  # errands are the owner's
        world["status"] = {
            "brain": self.brain.name,
            "core_loaded": self.persona.loaded,
            "core_missing": self.persona.missing,
            "writes": "off" if guest else self.cfg.writes_mode,
            "tick_minutes": 0 if guest else self.cfg.tick_minutes,
            "errands": not guest and self.cfg.errands and self.cfg.writes_mode != "off",
        }
        if guest:
            world["status"]["brain"] = self.guest_brain.name
            saved = world.get("tally_saved")
            if saved:  # where Tally is, but not why: those reasons can be the owner's business
                saved["doing"] = {**saved.get("doing", {}), "why": ""}
                saved["plan"] = [{**p, "why": ""} for p in saved.get("plan", [])]
        return world


    def apply_character(self) -> None:
        """New names or time zone from the Character window: rebuild what was made with the old ones."""
        self.persona = load_persona(self.cfg)
        self.brain.persona = self.persona
        self.guest_brain.persona = load_guest_persona(self.cfg)
        ledger_mod._TZ = self.cfg.timezone
        self.moves.timezone = self.cfg.timezone

    def apply_settings(self, changed: list[str]) -> None:
        """New vault folders from the Settings window: point everything at them now."""
        if not ({"core_dir", "work_dir"} & set(changed)):
            return
        self.apply_character()  # the system prompt (core files, Work vault line) is rebuilt
        self.ledger.root = self.cfg.core_dir.resolve() if self.cfg.core_dir else None
        if hasattr(self.brain, "mcp_config"):  # the Claude Code brain
            self.brain.mcp_config = write_mcp_config(self.cfg)  # the vault tools get the new folder
        if "core_dir" in changed:
            self.brain.reset()  # a conversation belongs to the folder it ran in; start a fresh one

    def schedule_errand(self, op: dict) -> str:
        """Approved "when there's room": into the queue, and a check soon (the scheduler starts it if it fits)."""
        msg = self.errands.schedule(op)
        self.scheduler.poke()
        return msg

    def run_queued_now(self, eid: str) -> str:
        """EXECUTE NOW on a queued errand: start it at once through the run-now rules, and journal it."""
        msg = self.errands.start_queued_now(eid)
        rec = self.errands.get(eid) or {"id": eid}
        self.ledger.note_started_now(rec)
        return msg

    def queue_text(self) -> str:
        return self.cfg.fill(queue_status(self.cfg, self.errands, self.meter))

    def tick_queue_note(self) -> str:
        """For a tick: the meter, and the queue when anything is in it. Read-only, like queue_status."""
        if self.errands.running() or self.errands.scheduled():
            return queue_status(self.cfg, self.errands, self.meter)
        return self.meter.line()

    def pending_with_estimates(self) -> list[dict]:
        """The ledger's pending changes, with the projected cost on each errand."""
        ops = self.ledger.pending()
        for op in ops:
            if op.get("kind") == "errand":
                est, runs = self.errands.projection(op.get("errand_kind", ""))
                op["estimate"], op["estimate_runs"] = round(est, 2), runs
        return ops

    def brass_state(self) -> dict:
        """Where Brass should be, from the errand records (see Brass.update)."""
        return self.brass.update(self.errands.all())

    def names(self) -> dict:
        return {"owner": self.cfg.owner, "companion": self.cfg.companion, "owner_portrait": self.cfg.owner_portrait}

    def cat_parse(self, payload: dict, role: str) -> dict:
        """A '>' line for Vellum: the scripted parser (vellum.py), never a model. The gift's archive
        titles are only reachable for the owner; a guest's parser has no archive at all."""
        guest = role != "owner"
        self.vellum.companion = self.cfg.companion
        self.vellum.archive_dir = None if guest or not self.cfg.core_dir else self.cfg.core_dir / "archive"
        cat = payload.get("cat") if isinstance(payload.get("cat"), dict) else None
        where = cat or self.cat.get()
        res = self.vellum.respond(str(payload.get("text", "")), "guest" if guest else "owner", payload.get("at"), cat,
                                  waiting=0 if guest else len(self.ledger.pending()),
                                  tile=tile_at(self.layout.load(), where.get("x"), where.get("y")))
        return {**res, "cat": self.cat.get()}


TOKEN_HEADER = "X-Vault-Token"


def make_handler(game: Game, token: str | None = None):
    """The request handler. With `token` (client mode, see main), every request must carry it in the
    X-Vault-Token header, and that header alone makes the caller the owner: no login, no cookie."""

    client_mode = token is not None  # (do_POST has a local `token` of its own: the login's)

    class Handler(SimpleHTTPRequestHandler):
        # the pixel font (art/fonts/); older Pythons don't know these types
        extensions_map = {**SimpleHTTPRequestHandler.extensions_map,
                          ".ttf": "font/ttf", ".woff2": "font/woff2"}

        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(ART_DIR), **kwargs)

        def log_message(self, fmt, *args):  # keep the terminal quiet
            pass

        def list_directory(self, path):  # never a folder listing
            self._json({"error": "not found"}, HTTPStatus.NOT_FOUND)
            return None

        def end_headers(self):
            self.send_header("Cache-Control", "no-cache")  # art changes when you pull or Tally picks a version
            super().end_headers()

        def _json(self, data, status=HTTPStatus.OK):
            body = json.dumps(data).encode()
            try:
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass  # the page went away (reload, closed tab) before the answer

        def _bytes(self, body: bytes, ctype: str, sandbox: bool = False):
            try:
                self.send_response(HTTPStatus.OK)
                self.send_header("Content-Type", ctype)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("X-Content-Type-Options", "nosniff")
                if sandbox:  # a board page runs its own scripts, but never as the game
                    self.send_header("Content-Security-Policy", "sandbox allow-scripts allow-popups")
                self.end_headers()
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass

        def _token(self) -> str | None:
            c = SimpleCookie()
            try:
                c.load(self.headers.get("Cookie") or "")
            except Exception:
                return None
            return c[COOKIE].value if COOKIE in c else None

        def _role(self) -> str | None:
            if token is not None:  # client mode: the token was checked in _token_ok
                return "owner"
            return game.auth.role(self._token())

        def _token_ok(self) -> bool:
            """Client mode: the request carries the session token, else 401 and False."""
            if token is None or hmac.compare_digest(self.headers.get(TOKEN_HEADER) or "", token):
                return True
            self._json({"error": "bad token"}, HTTPStatus.UNAUTHORIZED)
            return False

        def _login_json(self, data, token: str | None, status=HTTPStatus.OK):
            body = json.dumps(data).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            age = SESSION_DAYS * 86400 if token else 0
            self.send_header("Set-Cookie", f"{COOKIE}={token or ''}; Path=/; HttpOnly; SameSite=Strict; Max-Age={age}")
            self.end_headers()
            self.wfile.write(body)

        # Guests may walk around and talk to Tally; the owner's things stay theirs.
        OWNER_ONLY = ("/api/board", "/api/errands", "/api/pending", "/api/tally", "/api/character", "/api/settings",
                      "/api/brass", "/api/queue", "/api/quit", "/api/vault", "/api/client", "/api/art", "/api/paintings")

        def _gate(self) -> str | None:
            """The role for an /api/ call, or None after answering 401/403 for it."""
            role = self._role()
            if not role:
                self._json({"error": "log in first"}, HTTPStatus.UNAUTHORIZED)
                return None
            if role != "owner" and self.path.startswith(self.OWNER_ONLY):
                self._json({"error": "that is the owner's"}, HTTPStatus.FORBIDDEN)
                return None
            return role

        def do_GET(self):
            if not self._token_ok():
                return
            if self.path == "/api/health":  # before any login: is this the game's server, and which API?
                return self._json({"ok": True, "server": "the-obsidian-vault", "api_version": API_VERSION})
            if self.path == "/api/login":
                return self._json({"role": self._role(), "has_password": game.auth.has_password(), "names": game.names()})
            if self.path.split("?")[0] == "/" + character.PORTRAIT_URL:
                # the owner's uploaded portrait: on the login card too, so before a login
                p = portrait_file(game.cfg.state_dir)
                if not p:
                    return self._json({"error": "no portrait"}, HTTPStatus.NOT_FOUND)
                return self._bytes(p.read_bytes(), {"png": "image/png", "jpg": "image/jpeg", "webp": "image/webp"}[p.suffix[1:]])
            if not self.path.startswith("/api/"):  # a file under art/ (a portrait, a sprite): images and fonts only
                if Path(self.path.split("?")[0]).suffix.lower() not in ART_TYPES:
                    return self._json({"error": "not found"}, HTTPStatus.NOT_FOUND)
                return super().do_GET()
            role = self._gate()
            if not role:
                return
            if self.path == "/api/board":
                items = game.board.listing(game.errands.all())
                if game.cfg.errands:  # the queue's own paper: what runs, what waits, and the meter
                    v = queue_view(game.cfg, game.errands, game.meter)
                    items.insert(0, {"id": "queue", "title": "Errand queue", "kind": "queue",
                                     "where": f"{len(v['running'])} running · {len(v['scheduled'])} scheduled",
                                     "updated": 0})
                return self._json({"items": items})
            if self.path == "/api/queue":  # owner only (OWNER_ONLY)
                return self._json({**queue_view(game.cfg, game.errands, game.meter), "text": game.queue_text()})
            if self.path.startswith("/api/board/file/"):
                try:
                    body, ctype = game.board.open_file(self.path.rsplit("/", 1)[1])
                except (BoardError, OSError) as e:
                    return self._json({"error": str(e)}, HTTPStatus.NOT_FOUND)
                return self._bytes(body, ctype, sandbox=ctype.startswith(("text/html", "image/svg")))
            if self.path.startswith("/api/board/report/"):
                rec = game.errands.get(self.path.rsplit("/", 1)[1])
                if not rec:
                    return self._json({"error": "no such errand"}, HTTPStatus.NOT_FOUND)
                return self._json({**{k: rec.get(k) for k in ("id", "kind", "title", "brief", "status", "result",
                                                            "branch", "commits", "cost_usd", "est_usd", "tokens",
                                                            "approved", "finished")},
                                   "cost_line": game.errands.cost_line(rec)})
            if self.path == "/api/errands":
                return self._json({"errands": [{k: r.get(k) for k in ("id", "kind", "title", "status")}
                                               for r in game.errands.all()[:20]]})
            if self.path == "/api/world":
                return self._json(game.world(role))
            if self.path == "/api/vault/stamp":  # owner only (OWNER_ONLY): has the vault changed since the rooms were drawn?
                return self._json({"stamp": vault_rooms.stamp(game.cfg.core_dir)})
            if self.path == "/api/brass":  # owner only (OWNER_ONLY): Brass follows the owner's code errands
                return self._json(game.brass_state())
            if self.path == "/api/paintings":  # owner only: Tally's paintings (atelier.py)
                return self._json({"paintings": game.atelier.all(), "today": game.atelier.painted_today(),
                                   "per_day": game.atelier.per_day})
            if self.path.startswith("/api/paintings/") and self.path.endswith(".png"):
                f = game.atelier.file(self.path.rsplit("/", 1)[1][:-4])
                if not f:
                    return self._json({"error": "no such painting"}, HTTPStatus.NOT_FOUND)
                return self._bytes(f.read_bytes(), "image/png")
            if self.path == "/api/art":  # the art versions of each piece, and which one shows
                return self._json({"pieces": game.art.summary()})
            if self.path == "/api/character":
                return self._json({**game.names(), "timezone": game.cfg.timezone,
                                   "uploaded": bool(portrait_file(game.cfg.state_dir))})
            if self.path == "/api/settings":  # owner only (OWNER_ONLY): these are the owner's paths
                return self._json(settings.view(game.cfg))
            if self.path == "/api/pending":
                return self._json({"mode": game.cfg.writes_mode, "pending": game.pending_with_estimates(),
                                   "size": game.ledger.size_report(for_tally=False)})
            return self._json({"error": "not found"}, HTTPStatus.NOT_FOUND)

        def do_POST(self):
            if not self._token_ok():
                return
            length = int(self.headers.get("Content-Length") or 0)
            if length > 6 * 1024 * 1024:  # a portrait upload is the largest thing the game takes
                return self._json({"error": "too large"}, HTTPStatus.REQUEST_ENTITY_TOO_LARGE)
            try:
                payload = json.loads(self.rfile.read(length) or b"{}")
            except ValueError:
                return self._json({"error": "bad request"}, HTTPStatus.BAD_REQUEST)
            if not isinstance(payload, dict):
                return self._json({"error": "bad request"}, HTTPStatus.BAD_REQUEST)

            if self.path == "/api/login":
                try:
                    token = game.auth.login(str(payload.get("role", "")), str(payload.get("password", "")),
                                            new_password=bool(payload.get("new_password")))
                except AuthError as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.UNAUTHORIZED)
                return self._login_json({"ok": True, "role": game.auth.role(token)}, token)
            if self.path == "/api/logout":
                game.auth.logout(self._token())
                return self._login_json({"ok": True}, None)

            role = self._gate()
            if not role:
                return
            guest = role != "owner"

            if self.path == "/api/art":  # OWNER swaps a piece's art (the test room); the game fetches the world again
                try:
                    text = game.art.set(str(payload.get("piece", "")), str(payload.get("version", "")))
                except ArtError as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.BAD_REQUEST)
                return self._json({"ok": True, "text": text, "pieces": game.art.summary()})

            if self.path == "/api/character":
                try:
                    if payload.get("new_password"):
                        game.auth.change_password(str(payload.get("old_password", "")), str(payload["new_password"]))
                    character.save(game.cfg, payload)
                except (CharacterError, AuthError) as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.BAD_REQUEST)
                game.apply_character()
                return self._json({"ok": True, **game.names(), "timezone": game.cfg.timezone})

            if self.path == "/api/settings":
                try:
                    result = settings.save(game.cfg, payload)
                except settings.SettingsError as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.BAD_REQUEST)
                game.apply_settings(result["changed"])
                return self._json({"ok": True, **result, **settings.view(game.cfg)})

            if self.path == "/api/reset":
                if guest:
                    game.guest_brain.reset()
                    return self._json({"ok": True})
                game.rotation.touch()
                res = game.rotation.close("new")  # Tally's last turn: log line and handoff, then a fresh one
                return self._json({"ok": True, **res})

            if self.path == "/api/activity":  # OWNER did something in the game: the idle timer starts again
                if not guest:
                    game.rotation.touch()
                return self._json({"ok": True})

            if self.path == "/api/quit_when_done":  # owner only (OWNER_ONLY), client mode: Game.quit_when_done
                if not client_mode:
                    return self._json({"error": "only for a client"}, HTTPStatus.NOT_FOUND)
                cue = payload.get("cue")
                cue = cue if cue in ("quit", "door") else None
                return self._json({"ok": True, "running": game.quit_when_done(cue)})

            if self.path in ("/api/client/attach", "/api/client/gone"):  # client mode: a reopened client's relay
                if not client_mode:
                    return self._json({"error": "only for a client"}, HTTPStatus.NOT_FOUND)
                if self.path.endswith("/attach"):
                    game.attach()
                    return self._json({"ok": True})
                self._json({"ok": True})
                game.client_gone()
                return

            if self.path == "/api/quit":  # owner only (OWNER_ONLY): the menu's Quit, or the front door
                cue = str(payload.get("cue", "quit"))
                cue = cue if cue in ("quit", "door") else "quit"
                res = game.rotation.close(cue)
                self._json({"ok": True, **res})
                game.shutdown()
                return

            if self.path == "/api/tally":
                try:
                    game.layout.save_tally(payload)
                except (WorldError, TypeError, ValueError) as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.BAD_REQUEST)
                return self._json({"ok": True})

            if self.path == "/api/cat":  # the client says where the cat is (OWNER's game only)
                if guest:
                    return self._json({"ok": True, "skipped": "guest"})
                try:
                    return self._json({"ok": True, "cat": game.cat.save(payload)})
                except CatError as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.BAD_REQUEST)

            if self.path == "/api/cat/parse":  # a '>' line for Vellum: scripted, never a model
                return self._json(game.cat_parse(payload, role))

            # A '>' line is always for the parser, whoever the talk box was open to: it never reaches a model.
            if self.path in ("/api/talk", "/api/brass/talk") and str(payload.get("text", "")).lstrip().startswith(">"):
                res = game.cat_parse(payload, role)
                return self._json({**res, "reply": res["text"], "parser": True})

            if self.path.startswith("/api/cat/") and self.path.split("/")[-1] in CAT_ACTIONS:
                try:
                    res = game.cat.tend("guest" if guest else "owner", self.path.split("/")[-1],
                                        payload.get("at"), payload.get("cat"))
                except CatError as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.BAD_REQUEST)
                return self._json({**res, "cat": game.cat.get()})

            if self.path == "/api/brass/talk":  # owner only (OWNER_ONLY): a line to Brass, answered by a cheap model
                try:
                    reply = game.brass_talk.reply(str(payload.get("text", "")), game.brass_state(),
                                                  game.errands.all(), game.errands.summary)
                except ValueError as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.BAD_REQUEST)
                except Exception as e:  # noqa: BLE001 - the model call failed: say so in the game
                    return self._json({"ok": False, "error": f"Brass did not answer ({type(e).__name__}: {str(e)[:200]})"},
                                      HTTPStatus.BAD_GATEWAY)
                return self._json({"ok": True, "reply": reply})

            if self.path == "/api/brass/seen":  # the client played out Brass's walk to the notice board
                game.brass.seen_walk(str(payload.get("errand", "")))
                return self._json(game.brass_state())

            if self.path == "/api/brass/fetched":  # the imp reached Brass: he walks to the Outbox table
                game.brass.fetched(str(payload.get("errand", "")))
                return self._json(game.brass_state())

            if self.path == "/api/tick":
                if game.cfg.tick_minutes <= 0 or guest:
                    return self._json({"go": "stay", "at": None, "say": "", "skipped": "off"})
                result = game.ticker.tick(game.world(), payload)
                if result.get("error"):
                    print(f"  tick failed: {result['error']}")
                return self._json(result)

            if self.path.startswith("/api/queue/"):  # OWNER's priority: one place up or down
                parts = self.path.split("/")  # ["", "api", "queue", id, "up" | "down" | "now"]
                if len(parts) != 5 or parts[4] not in ("up", "down", "now"):
                    return self._json({"error": "not found"}, HTTPStatus.NOT_FOUND)
                msg = ""
                try:
                    if parts[4] == "now":  # EXECUTE NOW: owner only, like the rest of /api/queue
                        msg = game.run_queued_now(parts[3])
                    else:
                        game.errands.move(parts[3], parts[4])
                except ErrandError as e:
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.CONFLICT)
                return self._json({"ok": True, "message": msg, **queue_view(game.cfg, game.errands, game.meter)})

            if self.path.startswith("/api/pending/"):
                parts = self.path.split("/")  # ["", "api", "pending", id, action]
                if len(parts) != 5 or parts[4] not in ("approve", "reject"):
                    return self._json({"error": "not found"}, HTTPStatus.NOT_FOUND)
                try:
                    if parts[4] == "approve":
                        msg = game.ledger.approve(parts[3], "room" if payload.get("when") == "room" else "now")
                    else:
                        game.ledger.reject(parts[3])
                        msg = "Rejected. Nothing was written."
                except LedgerError as e:
                    print(f"  ledger: could not {parts[4]} {parts[3]}: {e}")
                    return self._json({"ok": False, "error": str(e)}, HTTPStatus.CONFLICT)
                return self._json({"ok": True, "message": msg})

            if self.path != "/api/talk":
                return self._json({"error": "not found"}, HTTPStatus.NOT_FOUND)

            text = said = str(payload.get("text", "")).strip()
            if not text:
                return self._json({"error": "empty message"}, HTTPStatus.BAD_REQUEST)
            where = str(payload.get("where", "")).strip()[:1000]
            if guest:
                return self._stream(game.guest_brain, f"<game_state>{where}</game_state>\n{text}" if where else text, guest=True)
            return self._talk_owner(payload, text, said, where)

        def _talk_owner(self, payload: dict, text: str, said: str, where: str):
            """OWNER's message: close the conversation first on a day or size cue, then the turn itself,
            with the handoff in front of the first message of a fresh conversation."""
            rot = game.rotation
            rot.touch()
            self._start_stream()
            with rot.lock:  # waits for an idle close in progress
                cue = rot.due_before_message()
                if cue:
                    self._event({"type": "action", "text": game.cfg.fill(
                        "Tally closes the ledger on this conversation and opens a fresh page "
                        f"({'a new day' if cue == 'day' else 'the conversation has grown long'})")})
                    res = rot.close(cue)
                    if res.get("error"):
                        print(f"  closing turn ({cue}) did not finish: {res['error'][:200]}")
            game.cat.note_talk(payload.get("cat"), payload.get("tally"))  # what Tally is told, for tend_cat
            finished = game.errands.unreported()
            if finished:
                news = game.cfg.fill("\n\n".join(game.errands.summary(r) for r in finished))
                text = f"<errands_finished>\n{news}\n</errands_finished>\n{text}"
            memory = game.moves.for_prompt(6)
            if memory:
                text = (f"<your_recent_moves>\nYour own recent choices about where to be, written down when you made "
                        f"them (oldest first). The ones made between conversations come from your short check-ins, "
                        f"with a brief sketch of you rather than this whole conversation; they are still your "
                        f"choices and your reasons.\n{memory}\n</your_recent_moves>\n{text}")
            if game.cfg.errands:  # the usage meter, one line, after the cap on what the browser sends
                try:
                    where = f"{where} {game.meter.line()}".strip()
                except Exception:  # noqa: BLE001 - a meter that cannot read never stops the talk
                    pass
            where = f"{where} {rot.size_line()}".strip()  # the conversation's approximate size, for Tally
            text = f"<game_state>{where}</game_state>\n{text}"
            text, injected = rot.first_turn_text(text)  # Tally's own handoff, once, in a fresh conversation
            rot.begin_turn()
            try:
                ok = self._stream(game.brain, text, said=said, started=True)
            finally:
                rot.end_turn()
            rot.turn_done(ok, injected)

        def _start_stream(self):
            self.send_response(HTTPStatus.OK)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.end_headers()

        def _event(self, event: dict):
            try:
                self.wfile.write(f"data: {json.dumps(event)}\n\n".encode())
                self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass

        def _stream(self, brain: Brain, text: str, guest: bool = False, said: str = "", started: bool = False) -> bool:
            """Stream one turn to the client. Returns True if it finished without an error."""
            if not started:
                self._start_stream()
            layout_before = (game.layout.version(), game.art.version(), game.atelier_version())
            if not guest:
                game.layout.take_intent()  # an old intent from a reply that never finished does not count
            reply = []
            ok, done = True, False
            try:
                for event in brain.talk(text):
                    if event.get("type") == "error":
                        ok = False
                    if event.get("type") == "done":
                        done = True
                    if event.get("type") == "delta":
                        reply.append(event.get("text", ""))
                    if event.get("type") == "done" and not guest:
                        game.ticker.last_talk.add(said, "".join(reply))  # the next tick builds on it
                        # Tally's tools said where to be, or changed the room: tell the game before closing.
                        intent = game.layout.take_intent()
                        if intent:
                            game.moves.add("talk", intent.get("kind", ""), intent.get("name", ""),
                                           intent.get("why", ""), room=intent.get("room", ""),
                                           how=intent.get("how", ""), item=intent.get("item", ""))
                            self.wfile.write(f"data: {json.dumps({'type': 'intent', **intent})}\n\n".encode())
                        cat = game.cat.take_pending()  # Tally tended the cat
                        if cat:
                            self.wfile.write(f"data: {json.dumps({'type': 'cat', 'events': cat})}\n\n".encode())
                        if (game.layout.version(), game.art.version(), game.atelier_version()) != layout_before:  # the room, its art or its paintings
                            self.wfile.write(f"data: {json.dumps({'type': 'world'})}\n\n".encode())
                    self.wfile.write(f"data: {json.dumps(event)}\n\n".encode())
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass  # the page went away; the turn itself may still have finished
            return ok and done

    return Handler


def single_instance(state_dir):
    """An open, locked file in the state folder while this server runs, or None when another server
    already holds it. The lock goes with the process, so a crash leaves nothing stale. Where file
    locks are not available (Windows for now) it always succeeds."""
    try:
        import fcntl
    except ImportError:
        return True
    state_dir.mkdir(parents=True, exist_ok=True)
    f = open(state_dir / "server.lock", "w")
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        f.close()
        return None
    return f


def notify(title: str, text: str) -> None:
    """A macOS notification (osascript), best effort: nothing elsewhere, and a failure is ignored."""
    if sys.platform != "darwin":
        return
    script = (f"display notification {json.dumps(text, ensure_ascii=False)} "
              f"with title {json.dumps(title, ensure_ascii=False)}")
    try:
        subprocess.run(["osascript", "-e", script], capture_output=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        pass


CLIENT_FILE = "client.json"  # in the state folder while a client-mode server runs: its port and token


def write_client_file(state_dir, port: int, token: str) -> None:
    """So a client opened while this server still finishes (Quit when done) can attach to it."""
    path = state_dir / CLIENT_FILE
    path.unlink(missing_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump({"port": port, "token": token, "pid": os.getpid()}, f)


def _call(port: int, token: str, method: str, path: str, timeout: float = 5.0) -> dict:
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", method=method,
                                 data=b"{}" if method == "POST" else None,
                                 headers={TOKEN_HEADER: token, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read() or b"{}")


def relay(state_dir, handshake, stdin=None) -> bool:
    """Client mode, when another server holds the state folder: if it is a client-mode server (one still
    finishing its errands after "Quit when done"), attach to it. Tell it to stay, hand the new client its
    port and token as the handshake, then wait for this client's stdin to close and tell the server that
    the client has gone. Returns False, having written nothing, when there is no such server."""
    try:
        info = json.loads((state_dir / CLIENT_FILE).read_text(encoding="utf-8"))
        port, tok = int(info["port"]), str(info["token"])
        if _call(port, tok, "GET", "/api/health").get("api_version") != API_VERSION:
            return False
        _call(port, tok, "POST", "/api/client/attach")
    except (OSError, ValueError, KeyError, TypeError):
        return False
    handshake.write(json.dumps({"ok": True, "port": port, "token": tok, "api_version": API_VERSION}) + "\n")
    handshake.flush()
    stdin = sys.stdin if stdin is None else stdin
    try:
        while stdin.readline():
            pass
    except (OSError, ValueError):
        pass
    try:
        _call(port, tok, "POST", "/api/client/gone")
    except (OSError, ValueError):
        pass
    return True


def watch_stdin(game: "Game") -> None:
    """Client mode: when the client's end of stdin closes (it quit, or crashed), stop the server; after
    "Quit when done", once the running errands have finished (Game.client_gone)."""
    def run():
        try:
            while sys.stdin.readline():
                pass
        except (OSError, ValueError):
            pass
        game.client_gone()
    threading.Thread(target=run, name="client-watch", daemon=True).start()


def main(argv: list[str] | None = None) -> None:
    """`python3 -m obsidian_vault` serves the game to the browser. With --client, it serves a client
    that started it (the Godot client, docs/godot-plan.md) instead: localhost on a free port, every
    request needing the session token, the log in <state_dir>/server.log, and exactly one line on
    stdout, {"ok", "port", "token", "api_version"} (or {"ok": false, "error"}). It stops when stdin
    closes."""
    args = sys.argv[1:] if argv is None else argv
    client = "--client" in args
    handshake = sys.stdout
    if client:
        sys.stdout = sys.stderr  # until the log file is open: stdout carries the handshake only
    cfg = load_config()
    lock = single_instance(cfg.state_dir)
    if lock is None:
        if client and relay(cfg.state_dir, handshake):  # a client-mode server still finishing errands
            sys.exit(0)
        msg = "another copy of the game's server is already running on this state folder"
        if client:
            handshake.write(json.dumps({"ok": False, "error": msg}) + "\n")
            handshake.flush()
        else:
            print(f"The Obsidian Vault: {msg}.")
        sys.exit(1)
    if client:
        log = open(cfg.state_dir / "server.log", "a", encoding="utf-8", buffering=1)
        sys.stdout = sys.stderr = log
    game = Game(cfg)
    p = game.persona
    print("The Obsidian Vault")
    print(f"  brain: {game.brain.name}")
    print(f"  settings: {short_path(cfg.config_path)} (outside the game folder; Esc → Settings in the game)")
    print(f"  names: {cfg.owner} (owner), {cfg.companion} (companion)")
    if cfg.owner == "Owner":
        print("  note: set your name in the game (Esc → Character)")
    if game.brain.name == "claude-code":
        if cfg.claude_path:
            print(f"  claude: {cfg.claude_path}")
        else:
            from .brains import CLAUDE_MISSING
            print(f"  WARNING: {CLAUDE_MISSING}")
    if p.ok:
        print(f"  {cfg.companion}'s core: {', '.join(p.loaded)} from {short_path(cfg.core_dir)}")
    else:
        print(f"  WARNING: Tally's core is incomplete. Missing: {', '.join(p.missing)}")
        print("  Set the Private vault folder in the game (Esc → Settings), or tally.core_dir in your settings file.")
    modes = {"off": "off (read-only)", "review": ("review (note changes wait for you in the game; soul.md is Tally's own)" if cfg.soul_direct
                       else "review (every change waits for you in the game)"),
             "direct": "direct (soul.md at once; note changes wait for you)"}
    print(f"  writing: {modes.get(cfg.writes_mode, cfg.writes_mode)}")
    if cfg.tick_minutes > 0:
        print(f"  tick: Tally decides where to go every {cfg.tick_minutes:g} min ({cfg.tick_model or 'default model'})")
    else:
        print("  tick: off")
    if cfg.errands:
        game.scheduler.start()  # plain code on a timer: starts scheduled errands when there is room
        print(f"  errand queue: checks every {game.scheduler.interval / 60:g} min; block budget "
              f"${cfg.usage_block_budget:g}, daily cap ${cfg.usage_daily_cap:g} (estimates at API prices)")
    idle = f"after {cfg.idle_minutes:g} min without input" if cfg.idle_minutes > 0 else "never when idle"
    limit = f", past {cfg.context_limit_tokens // 1000}K tokens" if cfg.context_limit_tokens else ""
    print(f"  conversation: closes on Quit, at the front door, at 04:00, {idle}{limit} (with a handoff)")
    token = secrets.token_urlsafe(32) if client else None
    host, port = ("127.0.0.1", 0) if client else (cfg.host, cfg.port)
    server = ThreadingHTTPServer((host, port), make_handler(game, token))
    game.server = server
    game.rotation.watch()
    if client:
        print(f"  serving a client on 127.0.0.1:{server.server_port}")
        try:  # before the handshake, so it is there as soon as the client is
            write_client_file(cfg.state_dir, server.server_port, token)
        except OSError as e:
            print(f"  could not write {CLIENT_FILE} ({e}); a reopened client cannot attach")
        handshake.write(json.dumps({"ok": True, "port": server.server_port, "token": token,
                                    "api_version": API_VERSION}) + "\n")
        handshake.flush()
        watch_stdin(game)
    else:
        url = f"http://{cfg.host}:{cfg.port}/"
        print(f"  open {url}  (Quit in the menu, or Ctrl+C, to leave)")
        try:
            webbrowser.open(url)
        except Exception:
            pass
    try:
        server.serve_forever()
        print("You leave the vault by the front door. Tally keeps the ledger.")
    except KeyboardInterrupt:
        print("\nYou leave the vault. Tally keeps the ledger.")
    finally:
        game.rotation.stop()
        game.scheduler.stop()
        server.server_close()
        if client:
            (cfg.state_dir / CLIENT_FILE).unlink(missing_ok=True)


if __name__ == "__main__":
    main()
