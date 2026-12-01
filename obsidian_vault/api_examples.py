"""Example responses from the /api/ endpoints, for clients built against them (docs/api.md).

`python3 -m obsidian_vault.api_examples` starts the real server on a small temporary vault, calls every
endpoint that needs no model and does not close the game, and writes each answer to
tests/api_examples/<name>.json. tests/test_api_contract.py checks that the server still answers in the
same shape, and a client's own tests (the Godot client) can read the same files offline.

Run it again after changing an endpoint, and raise API_VERSION in server.py when the shape changes.
"""

from __future__ import annotations

import json
import os
import tempfile
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

from .config import REPO_ROOT, Config

OUT_DIR = REPO_ROOT / "tests" / "api_examples"

# (name, role to call as, method, path, body). Left out on purpose: /api/talk, /api/tick and
# /api/brass/talk (a model answers), /api/quit and /api/reset (they close the conversation),
# /api/settings (it shows the owner's own paths), and the calls that change saved state for real.
CALLS = [
    ("health", None, "GET", "/api/health", None),
    ("login_status", None, "GET", "/api/login", None),
    ("world_owner", "owner", "GET", "/api/world", None),
    ("world_guest", "guest", "GET", "/api/world", None),
    ("art", "owner", "GET", "/api/art", None),
    ("character", "owner", "GET", "/api/character", None),
    ("pending", "owner", "GET", "/api/pending", None),
    ("board", "owner", "GET", "/api/board", None),
    ("queue", "owner", "GET", "/api/queue", None),
    ("errands", "owner", "GET", "/api/errands", None),
    ("brass", "owner", "GET", "/api/brass", None),
    ("vault_stamp", "owner", "GET", "/api/vault/stamp", None),
    ("activity", "owner", "POST", "/api/activity", {}),
    ("cat_parse", "owner", "POST", "/api/cat/parse", {"text": "> look", "at": [20, 5]}),
    ("forbidden_for_guest", "guest", "GET", "/api/pending", None),
    ("not_logged_in", None, "GET", "/api/world", None),
]


class ExampleServer:
    """The game's server on a temporary vault and state folder, on a free local port."""

    PASSWORD = "example-password"

    def __init__(self):
        from .server import Game, make_handler  # late: the server imports a lot

        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        vault = base / "vault"
        (vault / "health").mkdir(parents=True)
        (vault / "soul.md").write_text("# Soul\n", encoding="utf-8")
        (vault / "bootstrap.md").write_text("# Bootstrap\n", encoding="utf-8")
        (vault / "health" / "note.md").write_text("A note.\n", encoding="utf-8")
        # something on the notice board: a page in "Claude outputs" and a pinned link
        (vault / "Claude outputs").mkdir()
        (vault / "Claude outputs" / "reading-lamps.md").write_text(
            "# Reading lamps\n\nTwo **warm** lamps under 80 euros:\n\n- The brass one, *dimmable*\n- The green one, "
            "with a `2700 K` bulb\n", encoding="utf-8")
        (base / "logs").mkdir()
        # usage_logs_dir: an empty folder, so the usage meter never reads this computer's own Claude
        # Code logs into the examples (they are committed)
        cfg = Config(core_dir=vault, state_dir=base / "state", claude_path="", writes_folders=["health"],
                     config_path=base / "config.toml", usage_logs_dir=base / "logs")
        self.base = base
        self.game = Game(cfg)
        self.game.auth.set_password(self.PASSWORD)
        # something waiting in the ledger, so clients can show it: a new note and an errand
        self.game.ledger.propose_note("health/sleep.md", "# Sleep\n\nIn bed by eleven on weeknights.\n",
                                      "A note for the sleep habit OWNER mentioned.")
        self.game.ledger.propose_errand("research", "Compare two reading lamps",
                                        "Find two warm reading lamps under 80 euros and compare them.")
        self.game.board.pin("The vault's map", "https://example.com/vault-map", "A link Tally pinned.")
        # fixed times on the board, so the examples (and the pictures drawn from them) stay the same
        fixed = 1796000000.0
        os.utime(vault / "Claude outputs" / "reading-lamps.md", (fixed, fixed))
        pins = self.game.board.pins()
        for p in pins:
            p["pinned"] = fixed
        self.game.board.pins_file.write_text(json.dumps(pins), encoding="utf-8")
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(self.game))
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        self.cookies = {}

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        self.tmp.cleanup()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()

    def call(self, method: str, path: str, body=None, role: str | None = None) -> tuple[int, object]:
        if role and role not in self.cookies:
            self.cookies[role] = self._login(role)
        data = None if method == "GET" else json.dumps(body or {}).encode()
        req = urllib.request.Request(self.url + path, data=data, method=method,
                                     headers={"Content-Type": "application/json",
                                              "Cookie": self.cookies.get(role, "") if role else ""})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, json.loads(r.read() or b"{}")
        except urllib.error.HTTPError as e:
            with e:
                return e.code, json.loads(e.read() or b"{}")

    def _login(self, role: str) -> str:
        body = {"role": role, "password": self.PASSWORD if role == "owner" else ""}
        req = urllib.request.Request(self.url + "/api/login", data=json.dumps(body).encode(), method="POST",
                                     headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.headers.get("Set-Cookie", "").split(";")[0]

    def scrub(self, value):
        """The temporary folder and the home folder out of every string."""
        text = json.dumps(value)
        text = text.replace(str(self.base), "<tmp>").replace(str(Path.home()), "~")
        return json.loads(text)


def collect() -> dict[str, dict]:
    """name -> {"method", "path", "role", "status", "body"} for every call in CALLS."""
    out = {}
    with ExampleServer() as srv:
        for name, role, method, path, body in CALLS:
            status, data = srv.call(method, path, body, role)
            out[name] = {"method": method, "path": path, "role": role, "status": status,
                         "request": body, "body": srv.scrub(data)}
    return out


def write(out_dir: Path = OUT_DIR) -> list[Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    written = []
    for name, example in collect().items():
        path = out_dir / f"{name}.json"
        path.write_text(json.dumps(example, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        written.append(path)
    return written


# ---------- shape ----------
#
# What a client relies on is the shape of an answer: which keys, and what kind of value under each.
# Numbers are one kind (an int in one run can be a float in the next). Lists are the union of their
# items' shapes. Some objects are maps keyed by data (tile ids, glyphs, room ids): their keys change
# whenever the map does, so only the shape of their values counts.

MAP_LIKE = {"tiles", "creatures", "legend", "places", "rooms", "presets"}  # by the key's own name, at any depth


def shape(value, path: str = ""):
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "bool"
    if isinstance(value, (int, float)):
        return "number"
    if isinstance(value, str):
        return "string"
    if isinstance(value, list):
        merged = None
        for item in value:
            merged = merge(merged, shape(item, path + "[]"))
        return [merged] if merged is not None else []
    if isinstance(value, dict):
        if path.rsplit(".", 1)[-1] in MAP_LIKE:
            merged = None
            for v in value.values():
                merged = merge(merged, shape(v, path + ".*"))
            return {"*": merged} if merged is not None else {"*": None}
        return {k: shape(v, f"{path}.{k}" if path else k) for k, v in sorted(value.items())}
    return type(value).__name__


def merge(a, b):
    """The union of two shapes."""
    if a is None:
        return b
    if b is None or a == b:
        return a
    if isinstance(a, dict) and isinstance(b, dict):
        return {k: merge(a.get(k), b.get(k)) for k in sorted(set(a) | set(b))}
    if isinstance(a, list) and isinstance(b, list):
        return [merge(a[0] if a else None, b[0] if b else None)] if (a or b) else []
    kinds = set()
    for s in (a, b):
        kinds |= set(s.split("|")) if isinstance(s, str) else {json.dumps(s, sort_keys=True)}
    return "|".join(sorted(kinds))


def main() -> None:
    for path in write():
        print(f"wrote {path.relative_to(REPO_ROOT)}")


if __name__ == "__main__":
    main()
