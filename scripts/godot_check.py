#!/usr/bin/env python3
"""Check the Godot client (godot/, docs/godot-plan.md): the one command a code errand may run for it.

Usage: python3 scripts/godot_check.py [--update] [--no-window] [--only unit|smoke|scenarios|bench]

1. unit       Godot's own tests, headless: godot/tests/test_*.gd (godot/tests/run_tests.gd).
2. smoke      The client starts the real server (client mode) on a temporary vault and state folder,
              checks it and quits. Your own game state is never touched.
3. scenarios  Each scenario is drawn in a real window, offline (answers from tests/api_examples/),
              at 960x540, all in one launch (Godot takes the screen's focus when it starts: once, not
              once a picture), and saved to godot/.check/<name>.png; one that does not match is taken
              again in a launch of its own, which is the one judged (up to 3: more than that differing at once is
              a change in the look, reported from the shared launch). It must match the known-good image
              godot/tests/scenarios/<name>.png pixel for pixel. --update makes the new pictures the
              known-good ones (after you have looked at them). --no-window skips this part (a machine
              without a screen).

4. bench      The frame budget: godot/bench.gd times a crowded Hearth (the frame cap and V-Sync off) and
              prints its numbers; past godot/bench_budget.json (our drawing time a frame, draw calls, a loose
              ceiling on the whole frame) it fails.
              Needs the window too.

Prints one line per check and the screenshot paths, then "GODOT CHECK ok" or "GODOT CHECK failed"
(exit 0 or 1; 2 when Godot is not found). Standard library only.
"""

from __future__ import annotations

import argparse
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "godot"
KNOWN_GOOD = PROJECT / "tests" / "scenarios"
OUT = PROJECT / ".check"
EXAMPLES = ROOT / "tests" / "api_examples"
SCENARIOS = ["world", "talk", "menu", "ledger", "ledger_entry", "settle", "board", "board_image", "game_menu", "owner_sit", "character", "settings", "testroom", "atelier", "testroom_art", "imp", "lap", "cellar", "atelier_room", "atelier_night", "painting_open", "interact", "doorway", "cutaway", "scale", "scale_now", "ghost", "console", "ghost_panel", "ghost_parse"]  # the main scene, offline ("world"); add a name here and a known-good picture (--update) for each new scenario
SIZE = "960x540"
TIMEOUT = 120
RETAKE_AT_MOST = 3  # scenario pictures retaken in launches of their own after the shared one; more: reported as they are


def find_godot() -> str | None:
    for cand in (os.environ.get("GODOT"), shutil.which("godot"), "/opt/homebrew/bin/godot",
                 "/Applications/Godot.app/Contents/MacOS/Godot"):
        if cand and Path(cand).is_file():
            return cand
    return None


def script_errors(out: str) -> list[str]:
    """Godot's script errors in a run's output, each with the line saying where."""
    lines = out.splitlines()
    return [f"{l.strip()} {lines[i + 1].strip() if i + 1 < len(lines) and 'at:' in lines[i + 1] else ''}".strip()
            for i, l in enumerate(lines) if l.startswith("SCRIPT ERROR")]


def run(cmd: list[str], env: dict | None = None, timeout: int = TIMEOUT) -> tuple[int, str]:
    try:
        done = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env, cwd=ROOT,
                              stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return -1, f"timed out after {timeout}s"
    return done.returncode, (done.stdout or "") + (done.stderr or "")


# ---------- the checks ----------

def unit(godot: str) -> tuple[bool, list[str]]:
    code, out = run([godot, "--headless", "--path", str(PROJECT), "-s", "res://tests/run_tests.gd", "--", "--no-server"])
    lines = [l for l in out.splitlines() if l.startswith(("PASS ", "FAIL ", "TESTS ", "SCRIPT ERROR", "ERROR"))]
    # a script error anywhere fails the run, even one the runner could not count as a test
    ok = (code == 0 and any(l.startswith("TESTS ") for l in lines)
          and not any(l.startswith(("FAIL ", "SCRIPT ERROR", "ERROR")) for l in lines))
    shown = list(dict.fromkeys(l for l in lines if not l.startswith("PASS ")))  # each distinct line once
    if len(shown) > 25:
        shown = shown[:25] + [f"… and {len(shown) - 25} more lines"]
    return ok, shown or [out.strip()[-800:]]


def smoke(godot: str) -> tuple[bool, list[str]]:
    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp)
        vault = base / "vault"
        vault.mkdir()
        (vault / "soul.md").write_text("# Soul\n", encoding="utf-8")
        (vault / "bootstrap.md").write_text("# Bootstrap\n", encoding="utf-8")
        (base / "config.toml").write_text("", encoding="utf-8")
        env = {**os.environ, "VAULT_CONFIG": str(base / "config.toml"), "VAULT_STATE_DIR": str(base / "state"),
               "TALLY_CORE_DIR": str(vault), "TALLY_BRAIN": "claude-code",
               # a claude that does not exist: Tally answers with an error, never a model call
               # (an empty CLAUDE_PATH would make the server look for the real one)
               "CLAUDE_PATH": "/nonexistent/claude"}
        code, out = run([godot, "--headless", "--path", str(PROJECT), "--", "--smoke"], env)
    line = next((l for l in out.splitlines() if l.startswith("SMOKE ")), out.strip()[-800:])
    # a line to Tally streams back through the real server; with no Claude here it is an error, then done
    talk = next((l for l in out.splitlines() if l.startswith("SMOKE talk")), "SMOKE talk: no line")
    errors = script_errors(out)
    ok = code == 0 and line.startswith("SMOKE ready") and talk.split()[2:] == ["error", "done"] and not errors
    return ok, [line, talk] + errors[:5]


def scenarios(godot: str, update: bool) -> tuple[bool, list[str]]:
    """All the pictures in one Godot launch (the window takes the screen's focus once, not once a picture:
    OWNER, 9 Dec); a picture missing or not matching from it is taken again in a launch of its own, which
    is the one judged (an autoload may remember something from an earlier scenario)."""
    OUT.mkdir(exist_ok=True)
    for name in SCENARIOS:
        (OUT / f"{name}.png").unlink(missing_ok=True)
    _, out = run([godot, "--path", str(PROJECT), "--resolution", SIZE, "--", "--offline", str(EXAMPLES),
                  "--scenarios", ",".join(SCENARIOS), "--shots", str(OUT)], timeout=TIMEOUT * 4)
    broken, part = set(), []  # a script error belongs to the scenario whose SHOT line comes after it
    for line in out.splitlines() + ["SHOT -"]:
        if line.startswith("SHOT "):
            if script_errors("\n".join(part)):
                broken.add(line.split()[1])
            part = []
        else:
            part.append(line)
    ok, lines, alone, differs = True, [], [], []
    for name in SCENARIOS:
        shot = OUT / f"{name}.png"
        good = KNOWN_GOOD / f"{name}.png"
        if name in broken or not shot.exists():
            alone.append(name)
        elif update:
            KNOWN_GOOD.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(shot, good)
            lines.append(f"{name}: known-good picture updated: {good.relative_to(ROOT)}")
        elif not good.exists() or differing_pixels(read_png(shot), read_png(good)):
            differs.append(name)
        else:
            lines.append(f"{name}: matches ({shot.relative_to(ROOT)})")
    if len(differs) > RETAKE_AT_MOST:  # many at once is a change in the look, not one scenario's leftovers:
        ok = False                     # retaking each would pop a window up per picture
        lines.append(f"{len(differs)} pictures differ, so not retaken one by one (the look changed?); "
                     "look at them, then run with --update")
        for name in differs:
            shot = OUT / f"{name}.png"
            good = KNOWN_GOOD / f"{name}.png"
            what = differing_pixels(read_png(shot), read_png(good)) if good.exists() else "no known-good picture"
            lines.append(f"{name}: differs ({what}); look at {shot.relative_to(ROOT)}")
    else:
        alone += differs  # judged from a launch of its own
    if alone:
        lines.append(f"taken again on their own: {', '.join(alone)}")
    for name in alone:
        shot = OUT / f"{name}.png"
        shot.unlink(missing_ok=True)
        code, out = run([godot, "--path", str(PROJECT), "--resolution", SIZE, "--", "--offline", str(EXAMPLES),
                         "--scenario", name, "--shot", str(shot)])
        if code != 0 or not shot.exists():
            ok = False
            lines.append(f"{name}: no picture (exit {code}): {out.strip()[-600:]}")
            continue
        errors = script_errors(out)
        if errors:  # a picture of a broken scene says nothing: the errors are the result
            ok = False
            lines.append(f"{name}: script errors while drawing; look at {shot.relative_to(ROOT)}")
            lines.extend(f"  {e}" for e in errors[:5])
            continue
        good = KNOWN_GOOD / f"{name}.png"
        if update:
            KNOWN_GOOD.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(shot, good)
            lines.append(f"{name}: known-good picture updated: {good.relative_to(ROOT)}")
            continue
        if not good.exists():
            ok = False
            lines.append(f"{name}: no known-good picture yet; look at {shot.relative_to(ROOT)}, then run with --update")
            continue
        diff = differing_pixels(read_png(shot), read_png(good))
        if diff:
            ok = False
            lines.append(f"{name}: differs from the known-good picture ({diff}); look at {shot.relative_to(ROOT)}")
        else:
            lines.append(f"{name}: matches ({shot.relative_to(ROOT)})")
    return ok, lines


def bench(godot: str) -> tuple[bool, list[str]]:
    import json
    budget = json.loads((PROJECT / "bench_budget.json").read_text(encoding="utf-8"))
    code, out = run([godot, "--path", str(PROJECT), "--resolution", SIZE, "--", "--offline", str(EXAMPLES),
                     "--scenario", "bench", "--bench"])
    line = next((l for l in out.splitlines() if l.startswith("BENCH ")), "")
    if code != 0 or not line:
        return False, [f"no bench line (exit {code}): {out.strip()[-400:]}"]
    r = json.loads(line[6:])
    r["draw_ms"] = round(r.get("map_ms", 0) + r.get("things_ms", 0), 2)
    over = [f"{k} {r[k]} over {budget[k]}" for k in ("draw_ms", "draw_calls", "frame_ms", "reload_ms")
            if k in budget and r.get(k, 0) > budget[k]]
    lines = [f"draw {r['draw_ms']} ms a frame, {r['draw_calls']} draw calls; frame {r['frame_ms']} ms (p95 {r['p95_ms']}, "
             f"worst {r['worst_ms']}); reload {r.get('reload_ms', '?')} ms; budget {budget['draw_ms']} ms, {budget['draw_calls']} calls, "
             f"frame under {budget['frame_ms']}, reload under {budget.get('reload_ms', '-')}",
             "parts: " + ", ".join(f"{k[:-3]} {v}" for k, v in sorted(r.items()) if k.endswith("_ms") and k not in ("frame_ms", "p95_ms", "worst_ms", "reload_ms"))]
    return not over and not script_errors(out), lines + over + script_errors(out)[:5]


# ---------- pictures ----------

def read_png(path: Path) -> tuple[int, int, list[bytes]]:
    """(width, height, rows of RGBA bytes) for an 8-bit RGB or RGBA PNG without interlacing."""
    data = path.read_bytes()
    pos, idat, header = 8, b"", None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
    width, height, depth, ctype, _, _, interlace = header
    if depth != 8 or ctype not in (2, 6) or interlace:
        raise ValueError(f"{path.name}: only 8-bit RGB/RGBA PNGs without interlacing")
    bpp = 4 if ctype == 6 else 3
    raw, stride = zlib.decompress(idat), width * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(height):
        kind, line = raw[i], bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b, c = prev[x], (prev[x - bpp] if x >= bpp else 0)
            if kind == 1:
                line[x] = (line[x] + a) & 255
            elif kind == 2:
                line[x] = (line[x] + b) & 255
            elif kind == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        rows.append(bytes(line) if bpp == 4 else b"".join(bytes(line[x:x + 3]) + b"\xff" for x in range(0, stride, 3)))
    return width, height, rows


def differing_pixels(a, b) -> str:
    """"" when the two pictures are the same, else what differs."""
    if a[:2] != b[:2]:
        return f"size {a[0]}x{a[1]}, known-good {b[0]}x{b[1]}"
    n = sum(1 for ra, rb in zip(a[2], b[2]) if ra != rb for x in range(0, len(ra), 4) if ra[x:x + 4] != rb[x:x + 4])
    return f"{n} pixels differ" if n else ""


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Check the Godot client.")
    ap.add_argument("--update", action="store_true", help="make the new scenario pictures the known-good ones")
    ap.add_argument("--no-window", action="store_true", help="skip the scenarios (no screen)")
    ap.add_argument("--only", choices=["unit", "smoke", "scenarios", "bench"])
    args = ap.parse_args(argv)
    godot = find_godot()
    if not godot:
        print("Godot not found: install it (brew install --cask godot) or set GODOT to its path.")
        print("GODOT CHECK failed")
        return 2
    parts = [("unit", lambda: unit(godot)), ("smoke", lambda: smoke(godot))]
    if not args.no_window:
        parts.append(("scenarios", lambda: scenarios(godot, args.update)))
        parts.append(("bench", lambda: bench(godot)))
    all_ok = True
    for name, check in parts:
        if args.only and name != args.only:
            continue
        ok, lines = check()
        all_ok &= ok
        print(f"{name}: {'ok' if ok else 'FAILED'}")
        for line in lines:
            print(f"  {line}")
    print("GODOT CHECK ok" if all_ok else "GODOT CHECK failed")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
