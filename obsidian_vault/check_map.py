"""Checks the map can be walked with the arrow keys alone.

Run: python3 -m obsidian_vault.check_map

- every walkable tile is reachable from the spawn point,
- every door has walkable tiles on two opposite sides, and each side leads into a room
  rather than a pocket (the way out of the vault is exempt),
- Tally can be reached (a walkable tile within talking range is reachable), and every
  post Tally walks between (tally_posts) and every named spot (spots) is reachable,
- Brass's places ("brass") each have a reachable cell to stand on that is clear of doorways,
  the bell, the welcome mat and the cat's cushion, and his door is the way out,
- lamps (tiles with "lamp": true) that block movement stand against a wall.

Levels are separate maps (world["levels"], each with its own map and rooms; the ground floor is the
top-level map). Every level gets the same floor checks, reached through the stairs: a level's floor
must be reachable from the landing cells of stairs that can themselves be reached on another level.
The stairs (world["stairs"]) must each stand on a stairs tile, land on clear floor of a level that
exists, and have a way back; a stairs tile with no link is a problem too. The way in, Tally's desk,
Tally's posts and Brass are ground-floor things and are only checked there.

Only straight moves count, so nothing depends on squeezing diagonally past a corner.
Exits with status 1 and lists the problems if anything fails.
"""

from __future__ import annotations

import json
import math
import sys
from collections import deque
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STEPS = [(1, 0), (-1, 0), (0, 1), (0, -1)]
MIN_ROOM = 4  # a door must open onto more than a pocket
TALK_RANGE = 2  # must match TALK_RANGE in web/js/main.js
STAIRS = ("stairs_down", "stairs_up")


def as_level(value, default=0):
    """A level number from map data: a whole number, or `default` when missing or unreadable.
    (world.level_of is this with default 0; it lives here so the check needs nothing from world.py.)"""
    if isinstance(value, bool):
        return default
    try:
        f = float(value)
    except (TypeError, ValueError):
        return default
    if not math.isfinite(f) or f != int(f):
        return default
    return int(f)


def floor_views(world: dict) -> dict:
    """Every level of the vault as a map of its own: {level: {"map", "legend", "rooms", "spots", ...}}.

    The ground floor is the top-level map, with its spawn, exit, Tally's desk and Brass; every other
    level comes from world["levels"]. Named places are split by their level; "ground" says which is which.
    """
    ground = as_level(world.get("level"))
    spots = world.get("spots", [])
    views = {ground: {**world, "level": ground, "ground": True,
                      "spots": [s for s in spots if as_level(s.get("level"), ground) == ground]}}
    for lv in world.get("levels", []):
        n = as_level(lv.get("level"), None)
        if n is None or n in views:
            continue
        views[n] = {"name": f"level {n}", "rooms": [], **lv, "level": n, "ground": False,
                    "legend": world["legend"], "tiles": world.get("tiles", {}),
                    "spots": [s for s in spots if as_level(s.get("level"), ground) == n]}
    return views


def check(world: dict, tiles: dict) -> list:
    """Every level's floor checks, then the stairs between them."""
    views = floor_views(world)
    ground = as_level(world.get("level"))
    links = [ln for ln in world.get("stairs", []) if isinstance(ln, dict)]
    problems = []
    done = {}
    starts = {ground: [tuple(world["spawn"])]}
    # Walk the levels in the order the stairs reach them.
    todo = [ground]
    while todo:
        n = todo.pop(0)
        if n in done:
            continue
        v = views[n]
        more, seen = _check_floor(v, tiles, starts.get(n, []))
        problems += more if v["ground"] else [f"{v['name']}: {p}" for p in more]
        done[n] = seen
        for ln in links:
            at, dest = ln.get("at"), ln.get("to")
            if as_level(ln.get("level"), ground) == n and isinstance(at, list) and tuple(at) in seen \
                    and isinstance(dest, list) and len(dest) == 2:
                to = as_level(ln.get("to_level"), None)
                if to in views and to not in done:
                    starts.setdefault(to, []).append(tuple(dest))
                    todo.append(to)
    for n, v in views.items():
        if n not in done:
            problems.append(f"{v['name']}: no stairs that can be reached lead to it")
    return problems + _stair_problems(views, links, tiles, ground)


def _stair_problems(views: dict, links: list, tiles: dict, ground: int) -> list:
    problems = []

    def tile(v, x, y):
        grid = v["map"]
        return v["legend"].get(grid[y][x]) if 0 <= y < len(grid) and 0 <= x < len(grid[y]) else None

    linked = set()
    for ln in links:
        n, to = as_level(ln.get("level"), ground), as_level(ln.get("to_level"), None)
        at, dest = ln.get("at"), ln.get("to")
        if not (isinstance(at, list) and len(at) == 2 and isinstance(dest, list) and len(dest) == 2):
            problems.append(f"stairs {ln} need 'at' and 'to' cells")
            continue
        if n not in views:
            problems.append(f"stairs at ({at[0]},{at[1]}) are on level {n}, which does not exist")
            continue
        if (n, tuple(at)) in linked:
            problems.append(f"stairs at ({at[0]},{at[1]}) on level {n} lead two ways")
        linked.add((n, tuple(at)))
        if tile(views[n], *at) not in STAIRS:
            problems.append(f"stairs at ({at[0]},{at[1]}) on level {n} are not on a stairs tile")
        if to not in views or to == n:
            problems.append(f"stairs at ({at[0]},{at[1]}) on level {n} lead to level {ln.get('to_level')}, "
                            "which does not exist")
            continue
        dv = views[to]
        t = tile(dv, *dest)
        if t is None or t not in tiles or tiles[t]["solid"] or t in STAIRS \
                or (dv["ground"] and list(dest) == list(dv.get("tally") or [])):
            problems.append(f"stairs at ({at[0]},{at[1]}) on level {n} land on ({dest[0]},{dest[1]}) on level {to}, "
                            "which is not clear floor")
        if not any(as_level(b.get("level"), ground) == to and as_level(b.get("to_level"), None) == n for b in links):
            problems.append(f"stairs from level {n} to level {to} have no way back")
    for n, v in views.items():
        for y, row in enumerate(v["map"]):
            for x, ch in enumerate(row):
                if v["legend"].get(ch) in STAIRS and (n, (x, y)) not in linked:
                    problems.append(f"the stairs at ({x},{y}) on level {n} lead nowhere")
    return problems


def _check_floor(world: dict, tiles: dict, starts: list):
    """The checks for one level, from `starts` (the spawn, or stair landings). Returns (problems, reached)."""
    ground = world.get("ground", True)
    grid, legend = world["map"], world["legend"]
    h, w = len(grid), max(len(r) for r in grid)
    problems = []

    if any(len(r) != w for r in grid):
        problems.append("map rows have different lengths")

    def tile(x, y):
        if not (0 <= y < h and 0 <= x < len(grid[y])):
            return None
        return legend.get(grid[y][x])

    desk = tuple(world["tally"]) if ground else None

    def walkable(x, y):
        t = tile(x, y)
        return t is not None and t in tiles and not tiles[t]["solid"] and (x, y) != desk

    for y, row in enumerate(grid):
        for x, ch in enumerate(row):
            if ch != " " and ch not in legend:
                problems.append(f"({x},{y}) {ch!r} is not in the legend")

    seen = set()
    for sx, sy in starts:
        if not walkable(sx, sy):
            if ground:
                problems.append(f"spawn ({sx},{sy}) is not walkable")
                return problems, seen
            problems.append(f"the stairs land on ({sx},{sy}), which is not walkable")
            continue
        seen.add((sx, sy))
    queue = deque(seen)
    while queue:
        x, y = queue.popleft()
        for dx, dy in STEPS:
            n = (x + dx, y + dy)
            if n not in seen and walkable(*n):
                seen.add(n)
                queue.append(n)

    def region_size(start, avoid, cap=MIN_ROOM):
        """Walkable cells reachable from start without stepping on `avoid` (stops counting at cap)."""
        found, todo = {start}, [start]
        while todo and len(found) < cap:
            cx, cy = todo.pop()
            for dx, dy in STEPS:
                n = (cx + dx, cy + dy)
                if n != avoid and n not in found and walkable(*n):
                    found.add(n)
                    todo.append(n)
        return len(found)

    exit_ = world.get("exit") if ground else None
    for y, row in enumerate(grid):
        for x, _ in enumerate(row):
            if walkable(x, y) and (x, y) not in seen:
                problems.append(f"({x},{y}) {tile(x, y)} cannot be reached from the spawn"
                                if ground else f"({x},{y}) {tile(x, y)} cannot be reached from the stairs")
            if tile(x, y) == "door" and [x, y] != exit_:
                sides = [((x - 1, y), (x + 1, y)), ((x, y - 1), (x, y + 1))]
                pair = next((p for p in sides if walkable(*p[0]) and walkable(*p[1])), None)
                if not pair:
                    problems.append(f"door at ({x},{y}) is blocked on one side")
                    continue
                for side in pair:
                    if region_size(side, avoid=(x, y)) < MIN_ROOM:
                        problems.append(f"door at ({x},{y}) opens onto a dead end at {side}")

    for spot in world.get("spots", []):
        sx, sy = spot["at"]
        if (sx, sy) != desk and (sx, sy) not in seen:
            problems.append(f"spot '{spot.get('id', '?')}' at ({sx},{sy}) cannot be reached")
    if ground:
        problems += _ground_problems(world, seen, tile)

    # Lamps and braziers that block movement must stand against a wall, out of the way.
    for y, row in enumerate(grid):
        for x, _ in enumerate(row):
            t = tile(x, y)
            d = tiles.get(t, {})
            if d.get("solid") and d.get("lamp"):
                if not any(tile(x + dx, y + dy) == "wall" for dx, dy in STEPS):
                    problems.append(f"{t} at ({x},{y}) blocks the floor; put it against a wall or make it non-solid")
    return problems, seen


def _ground_problems(world: dict, seen: set, tile) -> list:
    """The ground floor's own checks: Tally can be walked up to, Tally's posts, Brass's places."""
    problems = []
    tx, ty = world["tally"]
    talk_spots = [(tx + dx, ty + dy) for dx in range(-TALK_RANGE, TALK_RANGE + 1) for dy in range(-TALK_RANGE, TALK_RANGE + 1)]
    if not any(s in seen for s in talk_spots):
        problems.append("nobody can walk up to Tally")

    # Tally walks between posts; each must be a floor tile reachable from the spawn.
    for post in world.get("tally_posts", []):
        px, py = post["at"]
        if tuple(post["at"]) != tuple(world["tally"]) and (px, py) not in seen:
            problems.append(f"Tally's post in {post.get('room', '?')} at ({px},{py}) cannot be reached")

    # Brass's places ("brass"): he comes in by the way out if he is not already inside, and at the Outbox table and
    # the board he needs a reachable cell at or beside the anchor that is not in or by a doorway, by the
    # bell, on the welcome mat, on the cat's cushion or on the way in (the same rule as in denizens.js).
    brass = world.get("brass") or {}
    if brass and list(brass.get("door") or []) != list(world.get("exit") or []):
        problems.append("Brass's door must be the way out (exit)")
    fixed = {tuple(world["spawn"]), tuple(world["exit"]), tuple(world["tally"])}
    near8 = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]

    def brass_may_stand(x, y):
        if (x, y) not in seen or (x, y) in fixed or tile(x, y) in ("door", "mat", "cushion"):
            return False
        if any(tile(x + dx, y + dy) == "door" for dx, dy in STEPS):
            return False
        return not any(tile(x + dx, y + dy) == "bell" for dx, dy in near8)

    for name, at in brass.items():
        if name == "door":
            continue
        ax, ay = at
        if not any(brass_may_stand(ax + dx, ay + dy) for dx, dy in [(0, 0)] + near8):
            problems.append(f"Brass has nowhere to stand at his '{name}' place ({ax},{ay})")
    return problems


def main() -> int:
    world = json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))
    tiles = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))["tiles"]
    problems = check(world, tiles)
    for p in problems:
        print(f"map problem: {p}")
    if not problems:
        print(f"map ok: every floor tile and door on {len(floor_views(world))} level(s) is reachable with straight moves")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
