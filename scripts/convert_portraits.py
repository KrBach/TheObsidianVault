#!/usr/bin/env python3
"""Turn the portrait clips in web/portraits/ into sprite sheets the Godot client can play.

The browser plays the MP4 clips (creatures.*.portrait.videos in world/tiles.json). Godot plays no
MP4, and Homebrew's ffmpeg cannot write Ogg Theora, so each clip becomes one JPEG sprite sheet at the
portrait's size: godot/portraits/<clip>.jpg, with <clip>.json saying how to play it ({"fps",
"frame": [w, h], "cols", "count"}). The clips play muted, so nothing is lost. Needs ffmpeg
(brew install ffmpeg).

Usage: python3 scripts/convert_portraits.py [--force]   (skips clips whose sheet is newer, unless --force)
"""

from __future__ import annotations

import json
import math
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLIPS = ROOT / "web" / "portraits"
OUT = ROOT / "godot" / "portraits"
FPS = 15
FRAME = (192, 240)  # twice the 96x120 the portrait is drawn at, for sharp screens
COLS = 10


def tool(name: str) -> str | None:
    found = shutil.which(name)
    return found or (f"/opt/homebrew/bin/{name}" if Path(f"/opt/homebrew/bin/{name}").exists() else None)


def main(argv: list[str]) -> int:
    ffmpeg, ffprobe = tool("ffmpeg"), tool("ffprobe")
    if not (ffmpeg and ffprobe):
        print("ffmpeg not found: brew install ffmpeg")
        return 2
    OUT.mkdir(parents=True, exist_ok=True)
    force, failed = "--force" in argv, 0
    for clip in sorted(CLIPS.glob("*.mp4")):
        sheet, meta = OUT / f"{clip.stem}.jpg", OUT / f"{clip.stem}.json"
        if sheet.exists() and meta.exists() and sheet.stat().st_mtime >= clip.stat().st_mtime and not force:
            print(f"up to date: {sheet.name}")
            continue
        probe = subprocess.run([ffprobe, "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(clip)],
                               capture_output=True, text=True)
        count = max(1, math.floor(float(probe.stdout.strip() or 0) * FPS))
        rows = math.ceil(count / COLS)
        w, h = FRAME
        done = subprocess.run([ffmpeg, "-y", "-loglevel", "error", "-i", str(clip), "-an", "-frames:v", "1",
                               "-vf", f"fps={FPS},scale={w}:{h}:flags=lanczos,tile={COLS}x{rows}", "-q:v", "4", str(sheet)],
                              capture_output=True, text=True)
        if done.returncode:
            failed += 1
            print(f"FAILED {clip.name}: {done.stderr.strip()[-300:]}")
            continue
        meta.write_text(json.dumps({"fps": FPS, "frame": [w, h], "cols": COLS, "count": count}) + "\n", encoding="utf-8")
        print(f"made {sheet.name}: {count} frames, {sheet.stat().st_size // 1024} KB (from {clip.stat().st_size // 1024} KB)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
