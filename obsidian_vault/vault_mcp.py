"""A tiny MCP server (stdio, no packages) that gives Tally the game's tools.

Claude Code starts it with `python3 -m obsidian_vault.vault_mcp`. Two kinds of tools:
- the game tools (always): where Tally goes or stays, and moving furniture in the vault
  (world.py, which runs every change through the map check);
- the vault-writing tools (when writes.mode is not "off"), all through the Ledger (ledger.py).
"""

from __future__ import annotations

import base64
import json
import sys
from pathlib import Path

from .config import load_config
from .board import Board, BoardError
from .errands import Errands
from .ledger import Ledger, LedgerError
from .cat import Cat, CatError
from .rotation import Handoff, HandoffError
from .world import World, WorldError
from .check_map import floor_views

PROTOCOL = "2025-06-18"


def _schema(props: dict, required: list[str]) -> dict:
    return {"type": "object", "properties": props, "required": required, "additionalProperties": False}


S = {"type": "string"}
N = {"type": "number"}

TOOLS = [
    {
        "name": "append_interaction_log",
        "description": (
            "Append one line to the Interaction log in soul.md, following bootstrap.md: how the interaction "
            "went (decisions, corrections, rules, OWNER's reactions), not the work itself. The timestamp and "
            "'Project: The Obsidian Vault · Theme: ...' prefix are added for you. At most one entry per session "
            "and theme unless something changes how you should behave or OWNER signals they are stopping."
        ),
        "inputSchema": _schema({
            "theme": {**S, "description": "The theme, e.g. 'Obsidian' or 'Games'."},
            "entry": {**S, "description": "One short paragraph, plain text, no line breaks."},
            "theme_link": {**S, "description": "Optional vault path of the theme's note, e.g. 'games/the-obsidian-vault.md'."},
        }, ["theme", "entry"]),
    },
    {
        "name": "add_coaching_item",
        "description": "Add one line under 'For the coaching thread' in soul.md, for something worth discussing in the coaching thread. Mention it to OWNER at a natural pause.",
        "inputSchema": _schema({"item": {**S, "description": "One line, plain text."}}, ["item"]),
    },
    {
        "name": "edit_soul",
        "description": (
            "Replace one exact passage in soul.md. soul.md is yours: the change is written at once (with a backup), "
            "no approval needed. `old` must occur exactly once. Keep to what the core says belongs in soul.md."
        ),
        "inputSchema": _schema({
            "old": {**S, "description": "The exact text to replace."},
            "new": {**S, "description": "The replacement text."},
            "reason": {**S, "description": "One line on why, kept in the journal."},
        }, ["old", "new", "reason"]),
    },
    {
        "name": "log_failure",
        "description": (
            "Add a numbered entry to agent-failure-log.md, as the Failure log loop rule in soul.md asks: in the same "
            "session as a correction from OWNER or a mistake you catch yourself. The file is yours, so it is "
            "written at once, with a backup. Write 'Repeat of N' in `what` when it repeats an earlier entry."
        ),
        "inputSchema": _schema({
            "date": {**S, "description": "When it happened, e.g. '2026-11-25'. Empty for today."},
            "what": {**S, "description": "What went wrong, one or two sentences."},
            "caught": {**S, "description": "How it was caught, e.g. 'Caught by OWNER.'"},
            "fix": {**S, "description": "The fix or rule."},
            "category": {**S, "description": "One of: source, ui-read, instruction, process, criterion, self-record, unchecked-claim."},
            "operative": {**S, "description": "Where the fix now lives and changes what you do, or 'no (log only)'."},
        }, ["what", "caught", "fix", "category", "operative"]),
    },
    {
        "name": "propose_edit",
        "description": (
            "Propose replacing one exact passage in an existing note in a theme folder. `old` must occur exactly "
            "once in the note. OWNER approves it in the game; it is applied only if the note has not changed."
        ),
        "inputSchema": _schema({
            "path": {**S, "description": "Vault-relative path, e.g. 'games/arknights.md'."},
            "old": {**S, "description": "The exact text to replace."},
            "new": {**S, "description": "The replacement text."},
            "reason": {**S, "description": "One line on why, shown to OWNER."},
        }, ["path", "old", "new", "reason"]),
    },
    {
        "name": "propose_note",
        "description": (
            "Propose a new note in a theme folder. Follow the notes skill: frontmatter with the theme as a tag, "
            "a 'Related:' line, and remember the theme index needs a link to it (propose that edit too)."
        ),
        "inputSchema": _schema({
            "path": {**S, "description": "Vault-relative path ending in .md, e.g. 'games/new-note.md'."},
            "content": {**S, "description": "The whole note, Markdown."},
            "reason": {**S, "description": "One line on why, shown to OWNER."},
        }, ["path", "content", "reason"]),
    },
    {
        "name": "propose_errand",
        "description": (
            "Queue a bigger job at the desk as an errand. Nothing runs until OWNER approves it; then a separate "
            "Claude Code session does it and you hear the report on a later turn. Kinds: 'research' (read the vaults "
            "and the web, write nothing), 'code' (change the game on its own branch, run the tests, push that branch), "
            "'session' (OWNER's full setup: skills, connectors, browser, vault edits; e.g. a data check with OWNER's own skills). "
            "For large tasks, agree the brief with OWNER first (a short meeting), then read it back in one line."
        ),
        "inputSchema": _schema({
            "kind": {**S, "description": "research, code or session."},
            "title": {**S, "description": "A few words, shown in the ledger."},
            "brief": {**S, "description": "The whole task for an unattended session: goal, what done looks like, where to look, limits, and what to report."},
            "spend_usd": {**N, "description": "Only if OWNER agreed to spend art credits: the most it may spend, in dollars. Otherwise leave it out."},
            "stop_usd": {**N, "description": "The dollar ceiling (API prices) at which the game stops the run, e.g. the brief's stop point. Leave it out for the default."},
        }, ["kind", "title", "brief"]),
    },
    {
        "name": "list_errands",
        "description": "The errands you have sent, newest first, with their status (running, done, failed).",
        "inputSchema": _schema({}, []),
    },
    {
        "name": "queue_status",
        "description": (
            "Read-only: the usage meter (the current 5-hour block and today, against OWNER's budget and cap; an "
            "estimate from API prices, not the plan's accounting), the errand running now, and the errands OWNER "
            "approved 'when there's room', in the order they will start, each with its projected cost and why it "
            "waits. You cannot start, stop or reorder errands; only OWNER can, in the ledger."
        ),
        "inputSchema": _schema({}, []),
    },
    {
        "name": "errand_report",
        "description": "The full report of one errand.",
        "inputSchema": _schema({"id": {**S, "description": "The errand id."}}, ["id"]),
    },
    {
        "name": "pin_to_board",
        "description": "Pin a link to the notice board in the game, e.g. a claude.ai artifact such as a dashboard. https only.",
        "inputSchema": _schema({
            "title": S, "url": S,
            "note": {**S, "description": "Optional: one line on what it is."},
        }, ["title", "url"]),
    },
    {
        "name": "unpin_from_board",
        "description": "Take a pinned link down from the notice board (by its url).",
        "inputSchema": _schema({"url": S}, ["url"]),
    },
    {
        "name": "vault_size",
        "description": "Report the size of the warm files (bootstrap.md + soul.md) against the 35 KB guide, and how many changes wait for review.",
        "inputSchema": _schema({}, []),
    },
]


I = {"type": "integer"}
LEVEL = {"type": "integer", "description": "Which level: 0 the ground floor (the default), -1 the cellar."}

def _movable_defs() -> dict:
    """The movable furniture's tile definitions (world.movable_ids), for place_furniture's description."""
    from .world import _tile_defs, movable_ids
    defs = _tile_defs()
    return {tid: defs[tid] for tid in movable_ids(defs)}


_MOVABLE_DEFS = _movable_defs()

GAME_TOOLS = [
    {
        "name": "go_to",
        "description": (
            "Walk to one of the named places in the vault when your reply ends. Use it whenever you say you will "
            "go somewhere, so what you say and where you go agree. You stay there until the game next asks you "
            "(every few minutes), when you can keep it or move on; give minutes only for a firm promise. "
            "While OWNER is talking with you, you both stay in place: you set off once the conversation closes. "
            "To leave now, also call end_conversation."
        ),
        "inputSchema": _schema({
            "place": {**S, "description": "A place id, e.g. 'pool', 'maproom', 'desk'. look_at_map lists them as id (x,y,level): check the level, a place on another floor means taking the stairs."},
            "why": {**S, "description": "Why you are going, in a few words; you will be reminded of it."},
            "minutes": {**N, "description": "Optional firm promise: stay at least this long (at most 120)."},
        }, ["place", "why"]),
    },
    {
        "name": "end_conversation",
        "description": (
            "Close the conversation with OWNER when this reply ends, as a person would by taking their leave. "
            "While you two talk, neither of you can move; this frees you both, so call it when you mean to walk "
            "away (with go_to, settle or walk_with_owner) or the talk has simply come to its end. Say goodbye in "
            "your reply. It only closes the talk box: the conversation's memory carries on as usual."
        ),
        "inputSchema": _schema({
            "why": {**S, "description": "Why you are ending it, in a few words."},
        }, []),
    },
    {
        "name": "stay_here",
        "description": "Stay where you are until the game next asks you (or for the minutes you give). Use it whenever you say you will stay.",
        "inputSchema": _schema({
            "why": {**S, "description": "Why you are staying, in a few words; you will be reminded of it."},
            "minutes": {**N, "description": "Optional firm promise: stay at least this long (at most 120)."},
        }, ["why"]),
    },
    {
        "name": "walk_with_owner",
        "description": "Follow OWNER as they walk about the vault, a step or two behind, until the game next asks you, the minutes are up, or you call wander.",
        "inputSchema": _schema({
            "why": {**S, "description": "Why, in a few words."},
            "minutes": {**N, "description": "Optional firm promise: walk with OWNER at least this long (at most 120)."},
        }, ["why"]),
    },
    {
        "name": "settle",
        "description": (
            "Sit, lie down or walk on a piece of furniture, or sit or lie on the floor, when your reply ends. "
            "how: 'sit', 'lie' or 'walk' (a treadmill). item: optional furniture kind (chair, bench, couch, hammock, "
            "bed, cushion, treadmill), or 'floor' to sit or lie on the floor. place: optional place id to go to "
            "first (e.g. 'pool' to sit on the floor by the pool); without it, the nearest suitable piece (another "
            "one if you are already settled that way), or the floor where you stand. It holds like stay_here: until the game next asks you, or for the minutes you give."
        ),
        "inputSchema": _schema({
            "how": {**S, "description": "sit, lie or walk."},
            "why": {**S, "description": "Why, in a few words; you will be reminded of it."},
            "item": {**S, "description": "Optional: chair, bench, couch, hammock, bed, cushion, treadmill or floor."},
            "place": {**S, "description": "Optional place id to go to first."},
            "minutes": {**N, "description": "Optional firm promise (at most 120)."},
        }, ["how", "why"]),
    },
    {
        "name": "wander",
        "description": "Drop any promise to stay or follow; go back to moving about the vault on your own.",
        "inputSchema": _schema({}, []),
    },
    {
        "name": "look_at_map",
        "description": "The vault's map as text with x,y coordinates (x across, y down), its key, the named places, the stairs and what you can place. Each level is a map of its own: give a level to see it (0 is the ground floor, -1 the cellar), or a room id to see just that room on whichever level it is.",
        "inputSchema": _schema({"room": {**S, "description": "Optional room id, e.g. 'hearth', 'scriptorium', 'cellar'."},
                                "level": LEVEL}, []),
    },
    {
        "name": "read_game_plan",
        "description": "Read-only: the plan for rebuilding the game's client in Godot (docs/godot-plan.md in the game's repository): what is done, what is next, what is not there yet, and the reasons. Use it when OWNER asks about the Godot version or mentions something odd in it.",
        "inputSchema": _schema({}, []),
    },
    {
        "name": "game_history",
        "description": "Read-only: the Godot rebuild's history, one entry per pull request with screenshots. Without a pr: the list (number, date, what changed). With a pr: that entry and its screenshots, so you can see how the game looked then.",
        "inputSchema": _schema({"pr": {"type": "integer", "description": "Optional: a pull request number from the list."}}, []),
    },
    {
        "name": "take_screenshot",
        "description": (
            "See what OWNER sees in the game right now: the game's own picture (never the desktop or other windows), "
            "at most 960x540. Only when you need to look; each picture costs tokens (the answer says about how many). "
            "frames (1-8) with interval_ms (50-1000) take a short series, to check a mouth moving, a fidget or a blink; "
            "strip (default true) puts the series side by side in one picture. focus crops around tally, owner, vellum, "
            "talk (the open talk box with its portraits) or a cell as 'x,y' or 'x,y,level'; zoom (2-4, with a focus) "
            "magnifies the middle of the crop at the same picture size and cost, for small art. If the game isn't running "
            "you are told so, never shown an old picture."
        ),
        "inputSchema": _schema({
            "frames": {"type": "integer", "description": "Optional: 1 (default) to 8 pictures."},
            "interval_ms": {"type": "integer", "description": "Optional: milliseconds between frames, 50-1000 (default 100)."},
            "focus": {**S, "description": "Optional: tally, owner, vellum, talk, or a cell 'x,y' / 'x,y,level'."},
            "strip": {"type": "boolean", "description": "Optional: frames side by side in one picture (default true)."},
            "zoom": {"type": "integer", "description": "Optional, with a focus: 1 (default) to 4. 2 shows the middle half of the crop at twice the size, pixel for pixel."},
        }, []),
    },
    {
        "name": "art_versions",
        "description": (
            "Read-only: the art versions kept for the game's pieces (the fireplace, the bell, the door…), and which one "
            "shows. Without a piece: every piece with its versions. With a piece: its versions with their preview "
            "pictures, so you can see them. Use it before use_art, or when OWNER asks what art there is."
        ),
        "inputSchema": _schema({"piece": {**S, "description": "Optional: a piece from the list, e.g. 'fireplace'."}}, []),
    },
    {
        "name": "use_art",
        "description": (
            "Swap the art a piece shows, live: one of its versions (art_versions), 'drawn' for the game's plain drawn "
            "shape, or '' for the installed art. Nothing is thrown away; swap back any time. OWNER sees it when your "
            "reply ends. Swap when OWNER asks, or to show them a version they wanted to see. With room (a room id, "
            "e.g. 'hearth'): 'walls' or 'floor' for that room only, so rooms can differ; '' there follows the "
            "vault-wide choice again."
        ),
        "inputSchema": _schema({"piece": S, "version": {**S, "description": "A version id, 'drawn' or ''."},
                                "room": {**S, "description": "Optional: a room id, for its own 'walls' or 'floor'."}}, ["piece", "version"]),
    },
    {
        "name": "look_closer",
        "description": (
            "Look closely at the things around you as you walk the vault: furniture, bric-à-brac, lights. Without x and "
            "y: what stands within two cells of where you are in any direction, diagonals too (a 5 x 5 square). With them: that spot. You get each thing's name, what "
            "it looks like (its description and its picture, enlarged), its light (kind and colour) and what stands "
            "on it. Use it to see what you placed, or before you describe or rearrange a room. With piece (e.g. "
            "'lamp_post', 'teapot'): that piece as it would look, before you place it anywhere."
        ),
        "inputSchema": _schema({"x": {"type": "integer"}, "y": {"type": "integer"}, "level": LEVEL,
                                "piece": {**S, "description": "Optional: a piece you can place, to preview it."}}, []),
    },
    {
        "name": "paint",
        "description": (
            "Paint a picture in the Atelier to mark something that happened in the vault (the day the fireplace went "
            "in, a finished errand): not random art. You paint standing at an easel (the Atelier's). One small PixelLab painting from what to paint (prompt) and a "
            "caption saying what it marks; it takes about half a minute. At most a few a day (list_paintings says "
            "how many are left). It is kept, not hung: hang it with hang_painting."
        ),
        "inputSchema": _schema({"prompt": {**S, "description": "What the painting shows."},
                                "caption": {**S, "description": "What it marks, as its label: e.g. 'The day the fireplace went in'."}},
                               ["prompt", "caption"]),
    },
    {
        "name": "list_paintings",
        "description": "Read-only: your paintings, their captions and dates, where each hangs, and how many you can still paint today.",
        "inputSchema": _schema({}, []),
    },
    {
        "name": "hang_painting",
        "description": "Hang one of your paintings on a wall with floor in front of it (look_at_map gives coordinates). Moving one is taking it down and hanging it again.",
        "inputSchema": _schema({"id": S, "x": I, "y": I, "level": LEVEL}, ["id", "x", "y"]),
    },
    {
        "name": "take_down_painting",
        "description": "Take a painting down from its wall. It is kept; you can hang it again any time.",
        "inputSchema": _schema({"id": S}, ["id"]),
    },
    {
        "name": "place_furniture",
        "description": (
            "Put a piece of furniture on a floor tile, or swap one for another. The vault is yours to arrange. "
            "The change is checked against the map rules (every room reachable, doors open, braziers against a wall) "
            "and refused with the reason if it breaks one. Walls, doors and shelves cannot be moved. "
            "Your desk can: item 'desk', with x, y the cell for its middle (its ends go one cell west and east, on the "
            "ground floor); the ledger, your place behind it (the 'desk' place) and what stands on it go with it. "
            "Each piece brings its own light wherever it goes (a brazier's orange, an orb's blue). "
            "A column is a free-standing stone pillar: solid like a wall, allowed next to walls, for framing an arch or a doorway."
        ),
        "inputSchema": _schema({
            "item": {**S, "description": "One of: " + ", ".join(
                f"{tid} ({t['placeHint']})" if t.get("placeHint") else tid for tid, t in _MOVABLE_DEFS.items()) + "."},
            "x": I, "y": I, "level": LEVEL,
        }, ["item", "x", "y"]),
    },
    {
        "name": "clear_furniture",
        "description": "Remove a movable piece of furniture, leaving bare floor. (Your desk moves with place_furniture; it is not cleared.)",
        "inputSchema": _schema({"x": I, "y": I, "level": LEVEL}, ["x", "y"]),
    },
    {
        "name": "name_place",
        "description": "Name a floor tile as a place you can go (go_to and the game's own tick will offer it). Reusing one of your ids moves it.",
        "inputSchema": _schema({
            "id": {**S, "description": "Short id: letters, digits, - or _."},
            "name": {**S, "description": "Where it is, as a phrase, e.g. 'by the new reading candle'."},
            "x": I, "y": I, "level": LEVEL,
        }, ["id", "name", "x", "y"]),
    },
    {
        "name": "tend_cat",
        "description": (
            "Tend the vault cat: 'pet', 'feed', 'play' (a quill on a string) or 'call'. You must be next to it "
            "(calling reaches across a room). The cat decides how it takes it: asleep it only blinks, it plays only "
            "when playful, and a pet can end with it walking off. The answer is what happened; OWNER sees it when "
            "your reply ends. Never say you petted, fed or played with the cat without this tool."
        ),
        "inputSchema": _schema({
            "action": {**S, "description": "pet, feed, play or call."},
        }, ["action"]),
    },
    {
        "name": "forget_place",
        "description": "Remove a place you named earlier (built-in places stay).",
        "inputSchema": _schema({"id": S}, ["id"]),
    },
    {
        "name": "write_handoff",
        "description": (
            "Write your handoff for the next conversation: open threads, pending errands, promised wishlist items, "
            "things to watch. Plain text, at most about 2 KB. It replaces the last handoff (kept in the game's state "
            "folder, not the vault) and the next conversation gets it once, in its first turn. Use it when the game "
            "says a conversation is closing, or when OWNER asks."
        ),
        "inputSchema": _schema({"text": {**S, "description": "The whole handoff, plain text."}}, ["text"]),
    },
]
GAME_NAMES = {t["name"] for t in GAME_TOOLS}


HISTORY = Path(__file__).resolve().parent.parent / "docs" / "godot-history"


def history_entries(folder: Path = HISTORY) -> list[dict]:
    """The Godot rebuild's history, one file per pull request (docs/godot-history/entries/<pr>.json, so
    PRs never conflict over it), oldest first: by date, then by pr number."""
    entries = []
    for f in sorted((folder / "entries").glob("*.json")):
        try:
            entries.append(json.loads(f.read_text(encoding="utf-8")))
        except (OSError, ValueError):
            continue
    return sorted(entries, key=lambda e: (str(e.get("date", "")), e["pr"] if isinstance(e.get("pr"), int) else 0))


def game_history(pr=None, folder: Path = HISTORY):
    """The Godot rebuild's history (history_entries): the list as text, or one pull request's entry
    with its screenshots as image content blocks Tally can look at."""
    entries = history_entries(folder)
    if not entries:
        return "There is no history of the Godot rebuild in this copy of the game."
    if pr in (None, ""):
        return "\n".join(f"PR #{e['pr']} ({e['date']}): {e['title']}. {e['what']}" for e in entries) + \
            "\n\nAsk for one with its pr number to see its screenshots."
    match = [e for e in entries if str(e["pr"]) == str(pr)]
    if not match:
        return f"No entry for PR #{pr}. The entries: " + ", ".join(f"#{e['pr']}" for e in entries) + "."
    e = match[0]
    blocks = [{"type": "text", "text": f"PR #{e['pr']} ({e['date']}): {e['title']}. {e['what']}"}]
    for f in e["pictures"]:
        try:
            data = (folder / f).read_bytes()
        except OSError:
            continue
        blocks.append({"type": "image", "data": base64.b64encode(data).decode("ascii"), "mimeType": "image/png"})
    return blocks


def art_versions(state: Path, piece: str = ""):
    """The art versions as text, or one piece's versions with their preview pictures (image blocks)."""
    from .art import ArtChoice, CANDIDATES
    pieces = ArtChoice(state).summary()
    if not pieces:
        return "No art versions are kept yet (art/assets/candidates/<piece>/<version>/version.json)."
    def shows(p):
        c = pieces[p]["chosen"]
        out = "the installed art" if not c else ("its drawn shape" if c == "drawn" else c)
        rooms = pieces[p].get("rooms") or {}
        return out + ("" if not rooms else " (rooms of their own: " + ", ".join(f"{r} {v}" for r, v in rooms.items()) + ")")
    if not piece:
        return "\n".join(f"{p}: shows {shows(p)}; versions: " + ", ".join(f"{v['id']} ({v['title']})" for v in d["versions"])
                         for p, d in pieces.items()) + "\n\nAsk for one piece to see its versions' pictures."
    if piece not in pieces:
        return f"No versions for '{piece}'. Pieces: {', '.join(pieces)}."
    blocks = [{"type": "text", "text": f"{piece}: shows {shows(piece)}."}]
    for v in pieces[piece]["versions"]:
        blocks.append({"type": "text", "text": f"{v['id']}: {v['title']}. {v['note']}".strip()})
        if v["preview"]:
            try:
                data = (CANDIDATES.parent.parent / v["preview"]).read_bytes()
            except OSError:
                continue
            blocks.append({"type": "image", "data": base64.b64encode(data).decode("ascii"), "mimeType": "image/png"})
    return blocks


LIGHT_WORDS = {"steady": "a steady light", "flicker": "a flickering light", "pulse": "a light that swells and fades slowly",
               "strobe": "a light that flashes sharply now and then", "shift": "a light drifting between two colours",
               "daylight": "daylight that follows the hour: white by day, gold at dusk, moonlight at night"}
NOT_THINGS = {"wall", "floor", "floor_glint"}
ART = Path(__file__).resolve().parent.parent / "art"


def _picture(tid: str, tile: dict) -> bytes | None:
    """The piece's sprite as the game draws it (its drop-in in art/assets/, else its iso.sprite), enlarged."""
    from .pngscale import enlarged
    for path in (ART / "assets" / f"{tid}.png", ART / str(tile.get("iso", {}).get("sprite") or "-")):
        if path.is_file():
            try:
                return enlarged(path.read_bytes(), 3)
            except (OSError, ValueError):
                return None
    return None


def _light_text(tile: dict) -> str:
    light = tile.get("iso", {}).get("light")
    if not isinstance(light, dict):
        return ""
    kind = light.get("kind", "flicker" if light.get("flicker") else "steady")
    colours = " and ".join(str(c) for c in (light.get("color"), light.get("color2")) if c)
    return f" It gives {LIGHT_WORDS.get(kind, 'light')} ({colours}), reaching about {light.get('radius', 1)} steps."


def _atelier_hung(world: World, level: int) -> list[dict]:
    from .atelier import Atelier
    return Atelier(world.state).hung(level)


def _painting_picture(world: World, pid: str) -> bytes | None:
    from .atelier import Atelier
    from .pngscale import enlarged
    f = Atelier(world.state).file(pid)
    try:
        return enlarged(f.read_bytes(), 2) if f else None
    except (OSError, ValueError):
        return None


def preview_piece(w: dict, piece: str):
    """A placeable piece before it is placed: its name, look, light, where it goes, and its picture."""
    from .world import movable_ids, on_surface
    tiles = w["tiles"]
    pid = str(piece).strip().lower().replace(" ", "_")
    if pid not in movable_ids(tiles):
        return f"'{piece}' is not a piece you can place. You can place: {', '.join(movable_ids(tiles))}."
    t = tiles[pid]
    goes = "It stands on furniture (a table, desk or shelf)." if on_surface(t) else "It stands on the floor."
    text = f"{t.get('name', pid)} ({pid}). {t.get('desc', '')} {goes}{_light_text(t)}".replace("  ", " ")
    blocks = [{"type": "text", "text": text}]
    png = _picture(pid, t)
    blocks.append({"type": "image", "data": base64.b64encode(png).decode("ascii"), "mimeType": "image/png"} if png else
                  {"type": "text", "text": "It has no picture yet: the game draws it as a plain shape."})
    return blocks


def look_closer(world: World, x=None, y=None, level=None, piece=None, around=None):
    """What stands at (x, y), or within two cells of Tally: text and enlarged pictures (image blocks). With
    a piece: that piece before it is placed (preview_piece)."""
    from .world import floor_of, level_of
    w = world.load()
    if piece:
        return preview_piece(w, piece)
    if around is not None:  # a 5 x 5 square around a given cell (an arrival check-in, tick.py)
        x, y = int(around[0]), int(around[1])
        cells = [(x + dx, y + dy) for dy in range(-2, 3) for dx in range(-2, 3)]
        where = f"Around you at ({x},{y})"
    elif x is None or y is None:
        saved = world.tally() or {}
        if "x" not in saved:
            return "You have no place in the game yet (it has not saved one); give x and y."
        x, y, level = int(saved["x"]), int(saved["y"]), saved.get("level", 0)
        cells = [(x + dx, y + dy) for dy in range(-2, 3) for dx in range(-2, 3)]  # a 5 x 5 square, diagonals too
        where = f"Around you at ({x},{y})"
    else:
        x, y = int(x), int(y)
        cells, where = [(x, y)], f"At ({x},{y})"
    level = level_of(level)
    f = floor_of(w, level)
    if f is None:
        return f"There is no level {level}."
    grid, legend, tiles = f["map"], w["legend"], w["tiles"]
    on = {(o["x"], o["y"]): o["item"] for o in w.get("on", []) if o["level"] == level}
    paintings = {tuple(p["at"]): p for p in _atelier_hung(world, level)}
    blocks, seen, pictures, again = [], set(), 0, {}
    for cx, cy in cells:
        if not (0 <= cy < len(grid) and 0 <= cx < len(grid[cy])):
            continue
        tid = legend.get(grid[cy][cx], "")
        tile = tiles.get(tid, {})
        hung = paintings.get((cx, cy))
        if hung:  # a painting on this wall: its caption, date and the picture
            blocks.append({"type": "text", "text": f"A painting on the wall at ({cx},{cy}): '{hung['caption']}', painted {hung['date']}."})
            png = _painting_picture(world, hung["id"]) if pictures < 4 else None
            if png:
                pictures += 1
                blocks.append({"type": "image", "data": base64.b64encode(png).decode("ascii"), "mimeType": "image/png"})
        if not tid or tid in NOT_THINGS:
            continue
        if tid in seen and (cx, cy) not in on:  # another of a kind already shown: only where it stands
            again.setdefault(tid, []).append(f"({cx},{cy})")
            continue
        text = f"{tile.get('name', tid)} at ({cx},{cy})."
        if tile.get("desc"):
            text += " " + tile["desc"]
        text += _light_text(tile)
        item = on.get((cx, cy))
        if item:
            it = tiles.get(item, {})
            text += f" On it: {it.get('name', item)}." + (f" {it['desc']}" if it.get("desc") else "") + _light_text(it)
        blocks.append({"type": "text", "text": text})
        for pid, ptile in ([(tid, tile)] if tid not in seen else []) + ([(item, tiles.get(item, {}))] if item else []):
            png = _picture(pid, ptile) if pictures < 4 else None
            if png:
                pictures += 1
                blocks.append({"type": "image", "data": base64.b64encode(png).decode("ascii"), "mimeType": "image/png"})
        seen.add(tid)
    for tid, at in again.items():  # the same kind of piece in more places: each place, said once
        blocks.append({"type": "text", "text": f"Another {tiles.get(tid, {}).get('name', tid)} at {', '.join(at)}."})
    if not blocks:
        return f"{where}: bare floor and walls, nothing to look at closely."
    return [{"type": "text", "text": f"{where}{'' if level == 0 else f' on level {level}'}:"}] + blocks


def _atelier(world: World):
    from .atelier import Atelier, claude_painter
    cfg = load_config()
    return Atelier(world.state, cfg.atelier_per_day, claude_painter(cfg))


def look_text(world: World, x: int, y: int, level=0) -> str:
    """look_closer around (x, y) as plain text, without the pictures: for an arrival check-in."""
    out = look_closer(world, level=level, around=(x, y))
    return out if isinstance(out, str) else " ".join(b["text"] for b in out if b["type"] == "text")


def call_game(world: World, name: str, args: dict):
    if name == "go_to":
        return world.set_intent("go", args.get("place", ""), args.get("why", ""), args.get("minutes") or 0)
    if name == "end_conversation":
        return world.end_talk(args.get("why", ""))
    if name == "stay_here":
        return world.set_intent("stay", why=args.get("why", ""), minutes=args.get("minutes") or 0)
    if name == "walk_with_owner":
        return world.set_intent("follow", why=args.get("why", ""), minutes=args.get("minutes") or 0)
    if name == "settle":
        return world.settle(args.get("how", ""), args.get("why", ""), args.get("item", ""),
                            args.get("place", ""), args.get("minutes") or 0)
    if name == "wander":
        return world.set_intent("free")
    if name == "look_at_map":
        return world.map_text(args.get("room", ""), args.get("level"))
    if name == "read_game_plan":
        from .persona import godot_plan_text
        return godot_plan_text()
    if name == "game_history":
        return game_history(args.get("pr"))
    if name == "take_screenshot":
        from .screenshot import ScreenshotError, take
        try:
            return take(world.state, args)
        except ScreenshotError as e:
            return f"Not taken: {e}"
    if name == "art_versions":
        return art_versions(world.state, str(args.get("piece") or ""))
    if name == "use_art":
        from .art import ArtChoice, ArtError
        try:
            if args.get("room"):
                rooms = [r["id"] for f in floor_views(world.load()).values() for r in f.get("rooms", [])]
                return ArtChoice(world.state).set_room(str(args["room"]), str(args.get("piece", "")), str(args.get("version") or ""), rooms) + " OWNER sees it when your reply ends."
            return ArtChoice(world.state).set(str(args.get("piece", "")), str(args.get("version") or "")) + " OWNER sees it when your reply ends."
        except ArtError as e:
            raise WorldError(str(e))
    if name in ("paint", "list_paintings", "hang_painting", "take_down_painting"):
        from .atelier import AtelierError
        a = _atelier(world)
        try:
            if name == "paint":
                from .atelier import easel_refusal
                why = easel_refusal(world.load(), world.tally())
                if why:
                    raise AtelierError(why)
                p = a.paint(args.get("prompt", ""), args.get("caption", ""))
                return f"Painted '{p['caption']}' (id {p['id']}). Hang it with hang_painting."
            if name == "list_paintings":
                return a.text()
            if name == "hang_painting":
                return a.hang(str(args.get("id", "")), world.load(), int(args.get("x")), int(args.get("y")),
                              int(args.get("level") or 0)) + " OWNER sees it when your reply ends."
            return a.take_down(str(args.get("id", ""))) + " OWNER sees it when your reply ends."
        except (AtelierError, TypeError, ValueError) as e:
            raise WorldError(str(e))
    if name == "look_closer":
        return look_closer(world, args.get("x"), args.get("y"), args.get("level"), args.get("piece"))
    if name == "place_furniture":
        return world.place(args.get("item", ""), args.get("x"), args.get("y"), args.get("level") or 0) + " OWNER sees it when your reply ends."
    if name == "clear_furniture":
        return world.clear(args.get("x"), args.get("y"), args.get("level") or 0) + " OWNER sees it when your reply ends."
    if name == "name_place":
        return world.name_place(args.get("id", ""), args.get("name", ""), args.get("x"), args.get("y"), args.get("level") or 0)
    if name == "forget_place":
        return world.forget_place(args.get("id", ""))
    if name == "write_handoff":
        try:
            return Handoff(world.state).write(args.get("text", ""))
        except HandoffError as e:
            raise WorldError(str(e))
    if name == "tend_cat":
        saved = world.tally() or {}
        try:
            res = Cat(world.state).tend("tally", args.get("action", ""), saved, queue=True)
        except CatError as e:
            raise WorldError(str(e))
        return res["text"] + (" OWNER sees it when your reply ends." if res["ok"] else "")
    raise WorldError(f"unknown tool {name}")


def call(ledger: Ledger, name: str, args: dict) -> str:
    if name == "append_interaction_log":
        r = ledger.append_log(args.get("theme", ""), args.get("entry", ""), args.get("theme_link", ""))
    elif name == "add_coaching_item":
        r = ledger.add_coaching(args.get("item", ""))
    elif name == "edit_soul":
        r = ledger.edit_soul(args.get("old", ""), args.get("new", ""), args.get("reason", ""))
    elif name == "log_failure":
        r = ledger.log_failure(args.get("date", ""), args.get("what", ""), args.get("caught", ""),
                               args.get("fix", ""), args.get("category", ""), args.get("operative", ""))
    elif name == "propose_edit":
        r = ledger.propose_edit(args.get("path", ""), args.get("old", ""), args.get("new", ""), args.get("reason", ""))
    elif name == "propose_note":
        r = ledger.propose_note(args.get("path", ""), args.get("content", ""), args.get("reason", ""))
    elif name == "propose_errand":
        r = ledger.propose_errand(args.get("kind", ""), args.get("title", ""), args.get("brief", ""),
                                  args.get("spend_usd") or 0, args.get("stop_usd") or 0)
    elif name == "list_errands":
        recs = Errands(ledger.cfg).all()[:15]
        return "\n".join(Errands(ledger.cfg).summary(r).split("\n")[0] for r in recs) or "No errands yet."
    elif name == "queue_status":
        from .scheduler import queue_status
        from .usage import Meter
        return queue_status(ledger.cfg, Errands(ledger.cfg), Meter(ledger.cfg))
    elif name == "errand_report":
        errands = Errands(ledger.cfg)
        rec = errands.get(args.get("id", ""))
        if not rec:
            raise LedgerError("no errand with that id")
        return errands.summary(rec, full=True)
    elif name == "pin_to_board":
        try:
            return Board(ledger.cfg).pin(args.get("title", ""), args.get("url", ""), args.get("note", ""))
        except BoardError as e:
            raise LedgerError(str(e))
    elif name == "unpin_from_board":
        try:
            return Board(ledger.cfg).unpin(args.get("url", ""))
        except BoardError as e:
            raise LedgerError(str(e))
    elif name == "vault_size":
        n = len(ledger.pending())
        return f"{ledger.size_report()} {n} change(s) wait for review. Writing mode: {ledger.mode}."
    else:
        raise LedgerError(f"unknown tool {name}")
    return r.message


def handle(ledger: Ledger, msg: dict, world: World | None = None) -> dict | None:
    method, mid = msg.get("method"), msg.get("id")
    if mid is None:
        return None  # a notification
    if method == "initialize":
        version = (msg.get("params") or {}).get("protocolVersion") or PROTOCOL
        result = {"protocolVersion": version, "capabilities": {"tools": {}},
                  "serverInfo": {"name": "vault", "version": "1.0"}}
    elif method == "tools/list":
        result = {"tools": GAME_TOOLS + (TOOLS if ledger.mode != "off" else [])}
    elif method == "tools/call":
        p = msg.get("params") or {}
        try:
            name, args = p.get("name", ""), p.get("arguments") or {}
            if name in GAME_NAMES:
                text, err = call_game(world or World(ledger.cfg.state_dir), name, args), False
            else:
                text, err = call(ledger, name, args), False
        except WorldError as e:
            text, err = f"Not done: {e}", True
        except LedgerError as e:
            text, err = f"Not written: {e}", True
        except (TypeError, ValueError) as e:
            text, err = f"Not done: bad arguments ({e})", True
        except Exception as e:  # keep the server alive whatever happens
            text, err = f"Not written: unexpected error ({type(e).__name__}: {e})", True
        # a tool may answer with content blocks of its own (game_history's screenshots), else text
        content = text if isinstance(text, list) else [{"type": "text", "text": text}]
        result = {"content": content, "isError": err}
    elif method == "ping":
        result = {}
    else:
        return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": f"unknown method {method}"}}
    return {"jsonrpc": "2.0", "id": mid, "result": result}


def main() -> None:
    cfg = load_config()
    ledger, world = Ledger(cfg), World(cfg.state_dir)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            continue
        reply = handle(ledger, msg, world)
        if reply is not None:
            # tool texts say OWNER and Tally; this vault's names go in on the way out
            sys.stdout.write(cfg.fill(json.dumps(reply, ensure_ascii=False)) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
