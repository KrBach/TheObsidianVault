"""The Atelier: Tally's paintings (Tally's requests, 1 Dec late; Kristian's idea).

A painting marks something that happened in the vault (the day the fireplace went in, a finished
errand), not random art. Tally paints with one PixelLab image: the game runs Claude Code with only
PixelLab's image tools (the PixelLab connection Kristian already has; no new service, no new key),
downloads the picture and keeps it in <state_dir>/paintings/ with paintings.json, outside the public
repository. At most `atelier_per_day` a day (5). A painting can hang on a wall face that has floor in
front of it (south or east, the faces the camera sees), be taken down, or be moved, like furniture.

Tally paints only standing at an easel (on it or one step away, diagonals too): `easel_refusal`.
Painting on Tally's own schedule (a check-in choosing to paint) ships switched off: `atelier_ticks`.
"""

from __future__ import annotations

import json
import re
import subprocess
import time
import urllib.request
import uuid
from datetime import datetime
from pathlib import Path

from .atomic import write_text

PNG = b"\x89PNG\r\n\x1a\n"
MAX_BYTES = 2 * 1024 * 1024
URL = re.compile(r"https://api\.pixellab\.ai/[\w./?=&-]+")
PAINTER_TOOLS = "mcp__pixellab__create_image_pixflux,mcp__pixellab__wait_for_jobs,mcp__pixellab__get_image"
PAINTER_BRIEF = (
    "You are a painter's assistant with one job. Call mcp__pixellab__create_image_pixflux exactly once with: "
    "description \"a small framed painting in pixel art: {prompt}; dark fantasy vault, muted colours, painted "
    "look, not neon\", width 96, height 64, no_background false, detail \"highly detailed\". Then call "
    "mcp__pixellab__wait_for_jobs, then mcp__pixellab__get_image with the job id. Reply with ONLY the first "
    "https download URL, nothing else.")


class AtelierError(Exception):
    pass


def claude_painter(cfg):
    """A painter that runs Claude Code with only PixelLab's image tools and returns the PNG's bytes."""
    def paint(prompt: str) -> bytes:
        exe = getattr(cfg, "claude_path", "") or "claude"
        brief = PAINTER_BRIEF.format(prompt=" ".join(prompt.split())[:400].replace('"', "'"))
        try:
            done = subprocess.run([exe, "-p", brief, "--model", "haiku", "--allowedTools", PAINTER_TOOLS,
                                   "--output-format", "json"], capture_output=True, text=True, timeout=300)
            url = URL.search(str(json.loads(done.stdout or "{}").get("result") or ""))
        except (OSError, subprocess.SubprocessError, ValueError) as e:
            raise AtelierError(f"the painter could not run: {type(e).__name__}") from e
        if not url:
            raise AtelierError("the painter came back without a picture")
        try:
            with urllib.request.urlopen(url.group(0), timeout=60) as r:
                data = r.read(MAX_BYTES + 1)
        except OSError as e:
            raise AtelierError("the picture could not be fetched") from e
        return data
    return paint


class Atelier:
    def __init__(self, state_dir: Path, per_day: int = 5, painter=None, clock=time.time):
        self.dir = Path(state_dir) / "paintings"
        self.index = self.dir / "paintings.json"
        self.per_day, self.painter, self.clock = per_day, painter, clock

    def all(self) -> list[dict]:
        try:
            data = json.loads(self.index.read_text(encoding="utf-8"))
            return data if isinstance(data, list) else []
        except (OSError, ValueError):
            return []

    def _save(self, items: list[dict]) -> None:
        self.dir.mkdir(parents=True, exist_ok=True)
        write_text(self.index, json.dumps(items, indent=1, ensure_ascii=False) + "\n")

    def get(self, pid: str) -> dict | None:
        return next((p for p in self.all() if p["id"] == pid), None)

    def file(self, pid: str) -> Path | None:
        p = self.get(pid)
        f = self.dir / f"{p['id']}.png" if p else None
        return f if f and f.is_file() else None

    def painted_today(self) -> int:
        today = datetime.fromtimestamp(self.clock()).strftime("%Y-%m-%d")
        return sum(1 for p in self.all() if p.get("date") == today)

    def paint(self, prompt: str, caption: str) -> dict:
        prompt, caption = " ".join(str(prompt).split())[:400], " ".join(str(caption).split())[:200]
        if not prompt or not caption:
            raise AtelierError("a painting needs what to paint (prompt) and a caption saying what it marks")
        if self.painted_today() >= self.per_day:
            raise AtelierError(f"that is {self.per_day} paintings today already; the easel rests until tomorrow")
        if self.painter is None:
            raise AtelierError("there is no painter in this game")
        data = self.painter(prompt)
        if not data.startswith(PNG) or len(data) > MAX_BYTES:
            raise AtelierError("the painter's picture was not a PNG")
        pid = uuid.uuid4().hex[:10]
        self.dir.mkdir(parents=True, exist_ok=True)
        (self.dir / f"{pid}.png").write_bytes(data)
        rec = {"id": pid, "caption": caption, "prompt": prompt, "made": self.clock(),
               "date": datetime.fromtimestamp(self.clock()).strftime("%Y-%m-%d"), "hung": None}
        self._save(self.all() + [rec])
        return rec

    def hang(self, pid: str, world: dict, x: int, y: int, level: int = 0) -> str:
        """Hang a painting on the wall at (x, y), on its face toward the floor in front (south, else east)."""
        items = self.all()
        p = next((q for q in items if q["id"] == pid), None)
        if not p:
            raise AtelierError(f"no painting '{pid}'; yours: {', '.join(q['id'] for q in items) or 'none yet'}")
        face = wall_face(world, x, y, level)
        if not face:
            raise AtelierError(f"({x},{y}) is not a wall with floor in front of it (to the south or east)")
        for q in items:
            h = q.get("hung")
            if h and q["id"] != pid and h["at"] == [x, y] and h.get("level", 0) == level:
                raise AtelierError(f"'{q['caption']}' already hangs there; take it down first")
        p["hung"] = {"at": [x, y], "level": level, "face": face}
        self._save(items)
        return f"Hung '{p['caption']}' on the wall at ({x},{y})."

    def take_down(self, pid: str) -> str:
        items = self.all()
        p = next((q for q in items if q["id"] == pid), None)
        if not p or not p.get("hung"):
            raise AtelierError(f"'{pid}' is not hanging anywhere")
        p["hung"] = None
        self._save(items)
        return f"Took down '{p['caption']}'. It is kept; hang it again any time."

    def hung(self, level: int | None = 0) -> list[dict]:
        """The paintings on walls, with where, which floor and which face. level=None gives every
        floor (for /api/world: the client draws each floor's own, by their "level")."""
        return [{"id": p["id"], "caption": p["caption"], "date": p["date"], "level": 0, **p["hung"]}
                for p in self.all() if p.get("hung") and (level is None or p["hung"].get("level", 0) == level)]

    def text(self) -> str:
        items = self.all()
        if not items:
            return f"No paintings yet. You can paint {self.per_day} a day."
        lines = [f"{p['id']}: '{p['caption']}' ({p['date']}), " +
                 (f"hangs at ({p['hung']['at'][0]},{p['hung']['at'][1]}) on level {p['hung'].get('level', 0)}"
                  if p.get("hung") else "not hung")
                 for p in items]
        return "\n".join(lines) + f"\nPainted today: {self.painted_today()} of {self.per_day}."


def easel_refusal(world: dict, tally: dict | None) -> str:
    """'' when Tally stands at an easel (on its cell or one step away, diagonals too), else why not."""
    from .world import floor_of, level_of
    if not isinstance(tally, dict) or "x" not in tally or "y" not in tally:
        return "you have no place in the game yet; paint standing at the easel in the Atelier"
    x, y, level = int(tally["x"]), int(tally["y"]), level_of(tally.get("level"))
    f = floor_of(world, level)
    grid, legend = (f["map"], world["legend"]) if f else ([], {})
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx, cy = x + dx, y + dy
            if 0 <= cy < len(grid) and 0 <= cx < len(grid[cy]) and legend.get(grid[cy][cx]) == "easel":
                return ""
    return "you paint only at an easel; go and stand beside the one in the Atelier (up the stairs in the Hearth) first"


def wall_face(world: dict, x: int, y: int, level: int = 0) -> str:
    """'south' or 'east': the face of the wall at (x, y) that has open floor in front of it, or ''."""
    from .world import floor_of
    f = floor_of(world, level)
    if f is None:
        return ""
    grid, legend, tiles = f["map"], world["legend"], world["tiles"]
    def tid(cx, cy):
        return legend.get(grid[cy][cx], "") if 0 <= cy < len(grid) and 0 <= cx < len(grid[cy]) else ""
    if tid(x, y) != "wall":
        return ""
    for face, (dx, dy) in (("south", (0, 1)), ("east", (1, 0))):
        n = tid(x + dx, y + dy)
        if n and not tiles.get(n, {}).get("solid"):
            return face
    return ""
