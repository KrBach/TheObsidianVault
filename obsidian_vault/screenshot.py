"""Screenshots on demand for Tally (Tally's request, 9 Dec; OWNER's idea): what OWNER sees in the game now.

Tally's take_screenshot tool (vault_mcp.py) leaves a request in <state>/screenshot/request.json and waits.
The Godot client asks the server for it about once a second (GET /api/screenshot, which also notes that
a client is there), draws the frames from its own viewport (never the desktop, so no other window can
ever reach Tally), and posts them back (POST /api/screenshot); the server writes them under
<state>/screenshot/<id>/. Only on call, never automatic; at most MAX_FRAMES frames at the 960x540 base
picture or smaller.
"""

from __future__ import annotations

import base64
import json
import re
import time
import uuid
from pathlib import Path

from .atomic import write_text

MAX_FRAMES = 8
MAX_ZOOM = 4  # a focus crop magnified: the middle 1/zoom of it, nearest-neighbour, the same size out (Tally, 9 Dec)
INTERVAL_MS = (50, 1000)
FOCUS = ("tally", "owner", "vellum", "talk")
ALIVE_S = 5.0  # a client that asked within this many seconds is running
KEEP = 5  # answered requests kept on disk (the newest)


class ScreenshotError(ValueError):
    pass


def folder(state: Path) -> Path:
    return Path(state) / "screenshot"


def check_args(frames=1, interval_ms=100, focus="", strip=True, zoom=1) -> dict:
    """The request as the client wants it, or ScreenshotError saying what is wrong."""
    try:
        frames = 1 if frames in (None, "") else int(frames)
        interval_ms = 100 if interval_ms in (None, "") else int(interval_ms)
        zoom = 1 if zoom in (None, "") else int(zoom)
    except (TypeError, ValueError):
        raise ScreenshotError("frames, interval_ms and zoom are whole numbers")
    if not 1 <= zoom <= MAX_ZOOM:
        raise ScreenshotError(f"zoom is 1 to {MAX_ZOOM}")
    if not 1 <= frames <= MAX_FRAMES:
        raise ScreenshotError(f"frames is 1 to {MAX_FRAMES}")
    if not INTERVAL_MS[0] <= interval_ms <= INTERVAL_MS[1]:
        raise ScreenshotError(f"interval_ms is {INTERVAL_MS[0]} to {INTERVAL_MS[1]}")
    focus = str(focus or "").strip().lower()
    if focus and focus not in FOCUS and not re.fullmatch(r"-?\d+,-?\d+(,-?\d+)?", focus.replace(" ", "")):
        raise ScreenshotError("focus is tally, owner, vellum, talk, or a cell as x,y or x,y,level")
    if zoom > 1 and not focus:
        raise ScreenshotError("zoom needs a focus: it magnifies the middle of the crop")
    return {"frames": frames, "interval_ms": interval_ms, "focus": focus.replace(" ", ""), "strip": bool(strip),
            "zoom": zoom}


def client_seen(state: Path) -> None:
    """The client asked for a request just now (it is running)."""
    d = folder(state)
    d.mkdir(parents=True, exist_ok=True)
    write_text(d / "seen", str(time.time()))  # whole or not at all: the tool may read it at the same moment


def client_alive(state: Path, within: float = ALIVE_S) -> bool:
    try:
        return time.time() - float((folder(state) / "seen").read_text(encoding="utf-8")) <= within
    except (OSError, ValueError):
        return False


def ask(state: Path, request: dict) -> str:
    """Leave a request for the client; its id."""
    rid = uuid.uuid4().hex[:12]
    d = folder(state)
    d.mkdir(parents=True, exist_ok=True)
    write_text(d / "request.json", json.dumps({"id": rid, "at": time.time(), **request}))
    return rid


def pending(state: Path) -> dict:
    """The request waiting for the client ({} for none). Notes that the client is there."""
    client_seen(state)
    try:
        req = json.loads((folder(state) / "request.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if time.time() - float(req.get("at", 0)) > 60:  # nobody is waiting for it any more
        (folder(state) / "request.json").unlink(missing_ok=True)
        return {}
    return req


def deliver(state: Path, body: dict) -> dict:
    """The client's answer: {id, frames: [base64 PNG], width, height, note}. Written under <id>/."""
    rid = str(body.get("id", ""))
    if not re.fullmatch(r"[0-9a-f]{12}", rid):
        raise ScreenshotError("no such request")
    frames = body.get("frames") or []
    if not isinstance(frames, list) or len(frames) > MAX_FRAMES or (not frames and not body.get("note")):
        raise ScreenshotError("frames: 1 to %d pictures (none only with a note saying why)" % MAX_FRAMES)
    d = folder(state) / rid
    d.mkdir(parents=True, exist_ok=True)
    for i, f in enumerate(frames):
        data = base64.b64decode(str(f), validate=True)
        if not data.startswith(b"\x89PNG"):
            raise ScreenshotError("frames are PNG pictures")
        (d / f"frame_{i + 1}.png").write_bytes(data)
    info = {k: body.get(k) for k in ("width", "height", "note", "focus", "zoomed") if body.get(k) not in (None, "", False)}
    info["count"] = len(frames)
    write_text(d / "done.json", json.dumps(info))
    req = folder(state) / "request.json"
    try:
        if json.loads(req.read_text(encoding="utf-8")).get("id") == rid:
            req.unlink()
    except (OSError, ValueError):
        pass
    _tidy(state)
    return {"ok": True}


def _tidy(state: Path) -> None:
    done = sorted((p for p in folder(state).iterdir() if p.is_dir()), key=lambda p: p.stat().st_mtime)
    for old in done[:-KEEP]:
        for f in old.iterdir():
            f.unlink()
        old.rmdir()


def wait(state: Path, rid: str, timeout: float, step: float = 0.1):
    """The answer once the client has sent it: (info, [png bytes]), or None after `timeout` seconds."""
    d = folder(state) / rid
    end = time.time() + timeout
    while time.time() < end:
        if (d / "done.json").exists():
            info = json.loads((d / "done.json").read_text(encoding="utf-8"))
            return info, [(d / f"frame_{i + 1}.png").read_bytes() for i in range(int(info.get("count", 0)))]
        time.sleep(step)
    return None


def take(state: Path, args: dict, timeout: float | None = None):
    """Tally's tool: text when there is no picture to give, else image blocks with a line on their size."""
    req = check_args(args.get("frames", 1), args.get("interval_ms", 100), args.get("focus", ""), args.get("strip", True),
                     args.get("zoom", 1))
    if not client_alive(state):
        return "The game isn't running (no client has checked in for a few seconds), so there is nothing to see now."
    rid = ask(state, req)
    got = wait(state, rid, timeout if timeout is not None else 4.0 + req["frames"] * req["interval_ms"] / 1000.0)
    if got is None:
        (folder(state) / "request.json").unlink(missing_ok=True)
        return "The game didn't send a picture in time (it may be busy, minimised or closing). Try again in a moment."
    info, pngs = got
    if not pngs:  # the focus is on a floor the screen isn't showing: no picture of the wrong level
        return f"No picture: {info.get('note', 'nothing to show for that focus now')}."
    w, h = int(info.get("width", 0)), int(info.get("height", 0))
    tokens = max(1, round(w * h / 750)) * len(pngs)
    line = (f"{req['frames']} frame{'s' if req['frames'] > 1 else ''}"
            + (f", {req['interval_ms']} ms apart" if req["frames"] > 1 else "")
            + (" in one strip, left to right" if req["frames"] > 1 and req["strip"] else "")
            + f": {len(pngs)} picture{'s' if len(pngs) > 1 else ''} of {w}x{h}, about {tokens} tokens"
            + (f". Focus: {info['focus']}" if info.get("focus") else "")
            + (f", zoomed {req['zoom']}x (the middle 1/{req['zoom']} of the crop, each pixel {req['zoom']}x{req['zoom']})"
               if req["zoom"] > 1 and info.get("zoomed") else "")
            + (f". {info['note']}" if info.get("note") else "") + ".")
    blocks = [{"type": "text", "text": line}]
    for data in pngs:
        blocks.append({"type": "image", "data": base64.b64encode(data).decode("ascii"), "mimeType": "image/png"})
    return blocks
