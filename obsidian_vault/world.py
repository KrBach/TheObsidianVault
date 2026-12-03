"""The vault's layout, plus the changes Tally has made to it.

world/vault.json and world/tiles.json in the repo are the vault as built. Tally may move
furniture and name new places; those changes live in <state_dir>/world.json (git-ignored,
so a pull never overwrites them) and are laid over the map whenever the game loads it.

Every change is checked with the same map check as the repo (check_map.check): if a candle
would block a doorway or a pool would cut a room off, the change is refused with the reason.
Walls, doors, shelves and Tally's desk cannot be moved from here.

Tally also tells the game where they mean to be (go somewhere, stay put, follow OWNER, or
wander freely). That intent is written to <state_dir>/intent.json by the vault tools and
picked up by the game when Tally's reply ends.

Where Tally is right now (their cell, what they are doing and why, their pose, a plan) is saved
by the game to <state_dir>/tally.json, so the next time the game opens Tally is where they were.

Levels are separate maps. The top-level map in vault.json is the ground floor (level 0); every other
floor is an entry in "levels" with its own map, rooms and lighting, and "stairs" links a stairs tile on
one level to the cell you land on in another. The map, every named place, every saved position and
every overlay change carry a level; data saved before levels is read as level 0 (with_levels, level_of).
In the overlay a ground-floor change is keyed "x,y" as before and a change on another level "x,y,level".
"""

from __future__ import annotations

import json
import re
import time
from pathlib import Path

from . import atomic
from .check_map import STAIRS, as_level, check, floor_views
from .config import REPO_ROOT

WORLD_FILE = REPO_ROOT / "world" / "vault.json"
TILES_FILE = REPO_ROOT / "world" / "tiles.json"



def movable_ids(tiles: dict) -> list[str]:
    """Furniture Tally may place or clear: the tiles marked "movable" in world/tiles.json, each with its
    own light (iso.light) wherever it goes. Everything else (walls, doors, shelves, the desk) is fixed."""
    return [tid for tid, t in tiles.items() if isinstance(t, dict) and t.get("movable")]


def surface_of(tile: dict):
    """How high a piece's top is, in pixels above its floor cell (tiles.json "surface": {"top": 13}), or
    None when nothing can stand on it."""
    s = tile.get("surface") if isinstance(tile, dict) else None
    return int(s.get("top", tile.get("iso", {}).get("h", 0))) if isinstance(s, dict) else None


def on_surface(tile: dict) -> bool:
    """A piece that stands on furniture, not the floor (tiles.json "place": "surface")."""
    return isinstance(tile, dict) and tile.get("place") == "surface"


def _tile_defs() -> dict:
    data = json.loads(TILES_FILE.read_text(encoding="utf-8"))
    return data.get("tiles", data)


MOVABLE = movable_ids(_tile_defs())
FLOORS = {"floor", "floor_glint"}
POSES = ("sit", "lie", "walk")
MAX_CHANGES = 400
MAX_SPOTS = 30
# The map, named places and where residents are each carry a level (a floor of the vault). The ground
# floor is level 0; anything saved before levels existed is read as level 0.
DEFAULT_LEVEL = 0


def level_of(value) -> int:
    """A level number from saved data: a whole number, or DEFAULT_LEVEL when missing or unreadable."""
    return as_level(value, DEFAULT_LEVEL)


def with_levels(world: dict) -> dict:
    """Fill in the level on the map, on every other level and on every named place where it is missing."""
    world["level"] = level_of(world.get("level"))
    for lv in world.get("levels", []):
        lv["level"] = level_of(lv.get("level"))
    for s in world.get("spots", []):
        s["level"] = level_of(s.get("level", world["level"]))
    return world


def tile_key(x: int, y: int, level: int = DEFAULT_LEVEL) -> str:
    """The overlay key for a cell: "x,y" on the ground floor (as before levels), "x,y,level" elsewhere."""
    return f"{x},{y}" if level == DEFAULT_LEVEL else f"{x},{y},{level}"


def parse_key(key: str):
    """(x, y, level) from an overlay key, or None if it is not one."""
    try:
        parts = [int(v) for v in str(key).split(",")]
    except ValueError:
        return None
    if len(parts) == 2:
        return parts[0], parts[1], DEFAULT_LEVEL
    if len(parts) == 3:
        return parts[0], parts[1], parts[2]
    return None


def floor_of(world: dict, level=DEFAULT_LEVEL) -> dict | None:
    """One level of the loaded world as a map of its own (map, rooms, legend, its places), or None."""
    return floor_views(world).get(level_of(level))


class WorldError(Exception):
    """A change to the vault that is not allowed. The message is shown to Tally."""


def _write_json(path: Path, data) -> None:
    atomic.write_text(path, json.dumps(data, ensure_ascii=False, indent=1))


def _read_json(path: Path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return default


class World:
    def __init__(self, state_dir: Path):
        self.state = Path(state_dir)
        self.file = self.state / "world.json"
        self.intent_file = self.state / "intent.json"
        self.tally_file = self.state / "tally.json"

    # ---------- loading ----------

    def overlay(self) -> dict:
        data = _read_json(self.file, {})
        ov = {"tiles": dict(data.get("tiles", {})), "spots": list(data.get("spots", [])), "on": dict(data.get("on", {})),
              "ground": str(data.get("ground", ""))}
        ground = str(json.loads(WORLD_FILE.read_text(encoding="utf-8")).get("ground", ""))
        if ov["ground"] != ground:
            ov = self._move_to_new_ground(ov, data, ground)
        return ov

    def _move_to_new_ground(self, ov: dict, data: dict, ground: str) -> dict:
        """The ground floor was rebuilt (vault.json "ground" changed): Tally's changes to the old ground floor
        point at cells that now hold something else. They are kept in world-before-<ground>.json (Tally
        places them again from that list); changes on other floors stay. Paintings on the old ground
        floor's walls are taken down (kept), and Tally and Vellum start again at the desk and the cushion."""
        ov = {**ov, "ground": ground}
        if not self.file.exists():  # a game with no changes of Tally's yet: just mark which ground floor it is on
            if self.state.is_dir():
                _write_json(self.file, ov)
            return ov
        def ground_key(k):
            cell = parse_key(k)
            return cell is not None and cell[2] == DEFAULT_LEVEL
        old = {"tiles": {k: v for k, v in ov["tiles"].items() if ground_key(k)},
               "spots": [sp for sp in ov["spots"] if level_of(sp.get("level")) == DEFAULT_LEVEL],
               "on": {k: v for k, v in ov["on"].items() if ground_key(k)}}
        ov["tiles"] = {k: v for k, v in ov["tiles"].items() if not ground_key(k)}
        ov["spots"] = [sp for sp in ov["spots"] if level_of(sp.get("level")) != DEFAULT_LEVEL]
        ov["on"] = {k: v for k, v in ov["on"].items() if not ground_key(k)}
        from .atelier import Atelier
        atelier = Atelier(self.state)
        old["paintings"] = [p["id"] for p in atelier.all() if p.get("hung") and level_of(p["hung"].get("level")) == DEFAULT_LEVEL]
        for pid in old["paintings"]:
            atelier.take_down(pid)
        name = re.sub(r"[^\w-]", "", ground) or "ground"
        _write_json(self.state / f"world-before-{name}.json", {"was": data, "moved_out": old})
        _write_json(self.file, ov)
        for f in (self.tally_file, self.state / "cat.json"):
            saved = _read_json(f, None)
            if isinstance(saved, dict) and level_of(saved.get("level")) == DEFAULT_LEVEL:
                for k in ("x", "y", "goal", "plan", "pose", "at_talk", "on", "lap"):
                    saved.pop(k, None)
                if f == self.tally_file:
                    saved = None
                if saved is None:
                    f.unlink()
                else:
                    _write_json(f, saved)
        return ov

    def base(self) -> dict:
        world = json.loads(WORLD_FILE.read_text(encoding="utf-8"))
        world.update(json.loads(TILES_FILE.read_text(encoding="utf-8")))
        return world

    def load(self, overlay: dict | None = None) -> dict:
        """The vault as built with Tally's changes laid over it: every level, the stairs, all named places."""
        world = with_levels(self.base())
        world.setdefault("levels", [])
        world.setdefault("stairs", [])
        ov = self.overlay() if overlay is None else overlay
        floors = {world["level"]: world, **{lv["level"]: lv for lv in world["levels"]}}
        rows = {n: [list(r) for r in f["map"]] for n, f in floors.items()}
        moved = set()  # (x, y, level) where the furniture of the built map was cleared or replaced
        for key, ch in ov["tiles"].items():
            cell = parse_key(key)
            if not cell or cell[2] not in rows:
                continue  # a change on a level that no longer exists
            x, y, n = cell
            grid = rows[n]
            if 0 <= y < len(grid) and 0 <= x < len(grid[y]) and ch in world["legend"]:
                base_id = world["legend"].get(grid[y][x], "")
                if base_id not in FLOORS and base_id not in MOVABLE:
                    continue  # the built map has something fixed there now (a wall, the fireplace): it wins
                was = world["tiles"].get(base_id, {})
                if was.get("use") and ch != grid[y][x]:
                    moved.add((x, y, n))
                grid[y][x] = ch
        for n, f in floors.items():
            f["map"] = ["".join(r) for r in rows[n]]
        # What stands on top of furniture (a small orb on a table): kept only where the piece below still
        # has a surface. [{x, y, level, item}], for the clients and the map.
        world["on"] = []
        for key, item in sorted(ov.get("on", {}).items()):
            cell = parse_key(key)
            if not cell or cell[2] not in rows or item not in world["tiles"]:
                continue
            x, y, n = cell
            grid = rows[n]
            host = world["legend"].get(grid[y][x], "") if 0 <= y < len(grid) and 0 <= x < len(grid[y]) else ""
            if surface_of(world["tiles"].get(host, {})) is not None:
                world["on"].append({"x": x, "y": y, "level": n, "item": item})
        # A built-in place on a piece of furniture that has since moved points at nothing: drop it.
        built = [s for s in world.get("spots", []) if (*s["at"], s["level"]) not in moved]
        base_ids = {s["id"] for s in built}
        world["spots"] = built + [
            {**s, "mine": True} for s in ov["spots"] if s.get("id") not in base_ids]
        return with_levels(world)

    def _floor(self, world: dict, level) -> dict:
        f = floor_of(world, level)
        if f is None:
            n = sorted({world["level"], *(lv["level"] for lv in world.get("levels", []))})
            raise WorldError(f"there is no level {level}; levels: {', '.join(map(str, n))}")
        return f

    def version(self) -> float:
        try:
            return self.file.stat().st_mtime
        except OSError:
            return 0.0

    # ---------- helpers ----------

    def _char_for(self, world: dict, item: str) -> str:
        for ch, tid in world["legend"].items():
            if tid == item and ch not in ("T",):
                return ch
        raise WorldError(f"no map character for {item}")

    def _tile(self, world: dict, x: int, y: int, level=DEFAULT_LEVEL) -> str:
        f = self._floor(world, level)
        grid = f["map"]
        if not (0 <= y < len(grid) and 0 <= x < len(grid[y])):
            raise WorldError(f"({x},{y}) is outside the vault" + (f" on level {f['level']}" if not f["ground"] else ""))
        return world["legend"].get(grid[y][x], "")

    def room_at(self, world: dict, x: int, y: int, level=DEFAULT_LEVEL) -> dict | None:
        f = floor_of(world, level) or {}
        for r in f.get("rooms", []):
            rx, ry, w, h = r["rect"]
            if rx <= x < rx + w and ry <= y < ry + h:
                return r
        return None

    def _protected(self, world: dict, x: int, y: int, level=DEFAULT_LEVEL) -> str:
        level = level_of(level)
        if level == world["level"] and [x, y] in (world.get("spawn"), world.get("exit"), world.get("tally")):
            return "the way in and Tally's desk stay clear"
        for ln in world.get("stairs", []):
            if level_of(ln.get("to_level")) == level and list(ln.get("to") or []) == [x, y]:
                return "that is where the stairs come out; it stays clear"
        for s in world.get("spots", []):
            if s["at"] == [x, y] and s["level"] == level:
                return f"that is the place '{s['id']}'; something solid there would leave nowhere to stand"
        return ""

    def _commit(self, ov: dict, what: str) -> dict:
        world = self.load(ov)
        problems = check(world, world["tiles"])
        if problems:
            raise WorldError(f"{what} would break the map: " + "; ".join(problems[:3]))
        _write_json(self.file, ov)
        with open(self.state / "world-journal.jsonl", "a", encoding="utf-8") as f:
            f.write(json.dumps({"time": time.strftime("%Y-%m-%dT%H:%M:%S"), "change": what}, ensure_ascii=False) + "\n")
        return world

    # ---------- changes ----------

    @staticmethod
    def _on(level: int) -> str:
        return "" if level == DEFAULT_LEVEL else f" on level {level}"

    def place(self, item: str, x: int, y: int, level=DEFAULT_LEVEL) -> str:
        item = str(item).strip().lower().replace(" ", "_")
        if item not in MOVABLE:
            raise WorldError(f"{item} cannot be placed; you can place: {', '.join(MOVABLE)}")
        x, y, level = int(x), int(y), level_of(level)
        world = self.load()
        here = self._tile(world, x, y, level)
        if on_surface(world["tiles"][item]):
            return self._place_on(world, item, here, x, y, level)
        if here not in FLOORS and here not in MOVABLE:
            raise WorldError(f"({x},{y}){self._on(level)} is {here or 'nothing'}; furniture goes on the floor")
        solid = world["tiles"][item].get("solid")
        why = self._protected(world, x, y, level) if solid else ""
        if why:
            raise WorldError(why)
        ov = self.overlay()
        if len(ov["tiles"]) >= MAX_CHANGES:
            raise WorldError("too many changes; clear something first")
        ov["tiles"][tile_key(x, y, level)] = self._char_for(world, item)
        ov["on"].pop(tile_key(x, y, level), None)  # what stood on the piece that was here goes with it
        room = self.room_at(world, x, y, level)
        self._commit(ov, f"place {item} at ({x},{y}){self._on(level)}")
        return f"Placed a {world['tiles'][item]['name']} at ({x},{y}){self._on(level)} in {room['name'] if room else 'the vault'}."

    def _place_on(self, world: dict, item: str, here: str, x: int, y: int, level: int) -> str:
        """A piece that stands on furniture: on top of the table, desk or shelf at (x, y)."""
        host = world["tiles"].get(here, {})
        if surface_of(host) is None:
            hosts = sorted({t.get("name", tid) for tid, t in world["tiles"].items() if surface_of(t) is not None})
            raise WorldError(f"a {world['tiles'][item]['name']} stands on furniture, and ({x},{y}){self._on(level)} is "
                             f"{host.get('name', here) or 'nothing'}; it can go on: {', '.join(hosts)}")
        ov = self.overlay()
        key = tile_key(x, y, level)
        was = ov["on"].get(key)
        ov["on"][key] = item
        self._commit(ov, f"set {item} on the {here} at ({x},{y}){self._on(level)}")
        swapped = f" in place of the {world['tiles'][was]['name']}" if was and was in world["tiles"] and was != item else ""
        return f"Set a {world['tiles'][item]['name']} on the {host.get('name', here)} at ({x},{y}){self._on(level)}{swapped}."

    def clear(self, x: int, y: int, level=DEFAULT_LEVEL) -> str:
        x, y, level = int(x), int(y), level_of(level)
        world = self.load()
        ov = self.overlay()
        on = ov["on"].pop(tile_key(x, y, level), None)
        if on:  # what stands on top comes off first
            self._commit(ov, f"take {on} off ({x},{y}){self._on(level)}")
            name = world["tiles"].get(on, {}).get("name", on)
            return f"Took the {name} off the {world['tiles'].get(self._tile(world, x, y, level), {}).get('name', 'furniture')} at ({x},{y}){self._on(level)}."
        here = self._tile(world, x, y, level)
        if here not in MOVABLE:
            raise WorldError(f"({x},{y}){self._on(level)} is {here or 'nothing'}, which cannot be moved from here")
        ov = self.overlay()
        ov["tiles"][tile_key(x, y, level)] = "."
        self._commit(ov, f"clear ({x},{y}){self._on(level)}")
        return f"Cleared the {world['tiles'][here]['name']} at ({x},{y}){self._on(level)}."

    def name_place(self, pid: str, name: str, x: int, y: int, level=DEFAULT_LEVEL) -> str:
        pid = re.sub(r"[^a-z0-9_-]", "", str(pid).strip().lower())[:24]
        name = " ".join(str(name).split())[:80]
        if not pid or not name:
            raise WorldError("a place needs an id (letters, digits, - or _) and a name")
        x, y, level = int(x), int(y), level_of(level)
        world = self.load()
        if any(s["id"] == pid and not s.get("mine") for s in world["spots"]):
            raise WorldError(f"'{pid}' is one of the built-in places; pick another id")
        here = self._tile(world, x, y, level)
        if world["tiles"].get(here, {}).get("solid", True) or here in STAIRS:
            raise WorldError(f"({x},{y}){self._on(level)} is not floor; a place must be somewhere you can stand")
        ov = self.overlay()
        ov["spots"] = [s for s in ov["spots"] if s.get("id") != pid]
        if len(ov["spots"]) >= MAX_SPOTS:
            raise WorldError("too many named places; forget one first")
        room = self.room_at(world, x, y, level)
        ov["spots"].append({"id": pid, "name": name, "at": [x, y], "level": level,
                            "room": room["id"] if room else ""})
        self._commit(ov, f"name place {pid} at ({x},{y}){self._on(level)}")
        return f"'{pid}' ({name}) is now a place you can go, at ({x},{y}){self._on(level)}."

    def forget_place(self, pid: str) -> str:
        ov = self.overlay()
        keep = [s for s in ov["spots"] if s.get("id") != pid]
        if len(keep) == len(ov["spots"]):
            raise WorldError(f"'{pid}' is not one of the places you named")
        ov["spots"] = keep
        self._commit(ov, f"forget place {pid}")
        return f"Forgot the place '{pid}'."

    def map_text(self, room_id: str = "", level=None) -> str:
        """The map of one level (or one room, on whichever level it is) as text with coordinates."""
        world = self.load()
        views = floor_views(world)
        if room_id:
            hit = next(((n, r) for n, f in views.items() for r in f.get("rooms", []) if r["id"] == room_id), None)
            if not hit:
                raise WorldError(f"no room '{room_id}'; rooms: "
                                 f"{', '.join(r['id'] for f in views.values() for r in f.get('rooms', []))}")
            level, room = hit
        f = self._floor(world, DEFAULT_LEVEL if level is None else level)
        grid = f["map"]
        x0, y0, w, h = 0, 0, len(grid[0]), len(grid)
        if room_id:
            x0, y0, w, h = room["rect"]
        cols = range(x0, x0 + w)
        lines = ["     " + "".join(str(x // 10 % 10) for x in cols), "     " + "".join(str(x % 10) for x in cols)]
        for y in range(y0, y0 + h):
            lines.append(f"{y:>3}  " + grid[y][x0:x0 + w])
        used = sorted({grid[y][x] for y in range(y0, y0 + h) for x in cols})
        legend = ", ".join(f"{ch!s} {world['tiles'].get(world['legend'][ch], {}).get('name', world['legend'][ch])}"
                           for ch in used if ch in world["legend"])
        spots = [f"{s['id']} ({s['at'][0]},{s['at'][1]},{level_of(s.get('level'))})" for s in f["spots"]
                 if x0 <= s["at"][0] < x0 + w and y0 <= s["at"][1] < y0 + h]
        rooms = "; ".join(f"{r['id']} x{r['rect'][0]}-{r['rect'][0] + r['rect'][2] - 1} "
                          f"y{r['rect'][1]}-{r['rect'][1] + r['rect'][3] - 1}" for r in f.get("rooms", []))
        stairs = [f"({ln['at'][0]},{ln['at'][1]}) to level {ln['to_level']}, coming out at ({ln['to'][0]},{ln['to'][1]})"
                  for ln in world.get("stairs", []) if level_of(ln.get("level")) == f["level"]]
        others = [f"{n} ({v.get('name', '')})" for n, v in sorted(views.items()) if n != f["level"]]
        head = f"Level {f['level']}" + (f", {f['name']}" if not f["ground"] and f.get("name") else ", the ground floor")
        return "\n".join([head] + lines + ["", f"Key: {legend}", f"Places: {', '.join(spots) or 'none'}",
                                           f"Rooms: {rooms}", f"Stairs: {'; '.join(stairs) or 'none'}",
                                           f"Other levels (pass level to see one): {', '.join(others) or 'none'}",
                                           f"You can place: {', '.join(MOVABLE)}",
                                           f"On furniture: {', '.join(self._on_text(world, f['level'], x0, y0, w, h)) or 'nothing'}",
                                           "Not on this plan: Vellum the cat, the errand imp and Brass. They move about in the game itself, "
                                           "so where the cat (and Brass, when he is in) is comes with each message, in <game_state>."])

    @staticmethod
    def _on_text(world: dict, level: int, x0: int, y0: int, w: int, h: int) -> list[str]:
        out = []
        for o in world.get("on", []):
            if o["level"] == level and x0 <= o["x"] < x0 + w and y0 <= o["y"] < y0 + h:
                out.append(f"{world['tiles'][o['item']]['name']} at ({o['x']},{o['y']})")
        return out

    # ---------- where Tally means to be ----------

    def set_intent(self, kind: str, spot: str = "", why: str = "", minutes: float = 0) -> str:
        """Where Tally means to be, and why. Without minutes it holds until the next tick asks again."""
        world = self.load()
        minutes = max(0.0, min(float(minutes or 0), 120.0))
        why = " ".join(str(why or "").split())[:200]
        intent = {"kind": kind, "minutes": minutes, "why": why, "time": time.time()}
        until = (f"for {minutes:g} minutes, then the game asks you again" if minutes
                 else "until the game next asks you (every few minutes), when you can keep it or change your mind")
        if kind == "go":
            s = next((s for s in world["spots"] if s["id"] == str(spot).strip().lower()), None)
            if not s:
                raise WorldError(f"no place '{spot}'; places: {', '.join(s['id'] for s in world['spots'])}")
            intent.update(spot=s["id"], at=s["at"], level=s["level"], name=s["name"], room=s.get("room", ""))
            msg = f"You will walk to {s['name']}{self._apart(s)} when this reply ends, and stay {until}."
        elif kind == "stay":
            msg = f"You will stay where you are {until}."
        elif kind == "follow":
            msg = f"You will walk with OWNER {until}."
        elif kind == "free":
            msg = "You are free to wander again."
        else:
            raise WorldError(f"unknown intent {kind}")
        _write_json(self.intent_file, intent)
        return msg

    def _apart(self, spot: dict) -> str:
        """', on level 1 (upstairs)' when a named place is on another level than Tally, else ''."""
        here = self.tally()
        mine = level_of(here.get("level")) if isinstance(here, dict) else DEFAULT_LEVEL
        there = level_of(spot.get("level"))
        if there == mine:
            return ""
        return f" (level {there}, {'upstairs' if there > mine else 'downstairs'} from you)"

    def settle(self, how: str, why: str = "", item: str = "", place: str = "", minutes: float = 0) -> str:
        """Sit, lie or walk: on furniture of a kind, the nearest that suits, or the floor. Resolved by the game."""
        how = str(how).strip().lower()
        if how not in POSES:
            raise WorldError(f"how must be one of: {', '.join(POSES)}")
        item = str(item or "").strip().lower().replace(" ", "_")
        world = self.load()
        kinds = {tid for tid, d in world["tiles"].items() if how in (d.get("use") or {}).get("poses", [])}
        if item and item != "floor" and item not in kinds:
            raise WorldError(f"you cannot {how} on a {item}; for '{how}' try: {', '.join(sorted(kinds | ({'floor'} if how != 'walk' else set())))}")
        if item == "floor" and how == "walk":
            raise WorldError("walking in place needs a treadmill")
        minutes = max(0.0, min(float(minutes or 0), 120.0))
        intent = {"kind": "settle", "how": how, "item": item, "minutes": minutes,
                  "why": " ".join(str(why or "").split())[:200], "time": time.time()}
        where = "where you stand" if not place else ""
        if place:
            s = next((s for s in world["spots"] if s["id"] == str(place).strip().lower()), None)
            if not s:
                raise WorldError(f"no place '{place}'; places: {', '.join(s['id'] for s in world['spots'])}")
            intent.update(spot=s["id"], at=s["at"], level=s["level"], name=s["name"], room=s.get("room", ""))
            where = s["name"] + self._apart(s)
        what = {"sit": "sit", "lie": "lie down", "walk": "walk in place"}[how]
        on = f"on the floor {where}" if item == "floor" else (f"on a {world['tiles'][item]['name']}" if item else "on the nearest thing that suits, or the floor")
        if place and item != "floor":
            on = f"{where}" + (f", on a {world['tiles'][item]['name']}" if item else ", on whatever is there, or the floor")
        _write_json(self.intent_file, intent)
        return f"You will {what} {on} when this reply ends, until the game next asks you" + (f" (at least {minutes:g} minutes)." if minutes else ".")

    def take_intent(self) -> dict | None:
        data = _read_json(self.intent_file, None)
        if data is not None:
            try:
                self.intent_file.unlink()
            except OSError:
                pass
        return data

    # ---------- where Tally is, kept across sessions ----------

    def save_tally(self, rec: dict) -> dict:
        """Keep where Tally is, sent by the game. Only known fields, cleaned, are kept."""
        def txt(v, n):
            return " ".join(str(v or "").split())[:n]

        def cell(v):
            if isinstance(v, (list, tuple)) and len(v) == 2 and all(isinstance(c, (int, float)) for c in v):
                return [int(v[0]), int(v[1])]
            return None

        at = cell([rec.get("x"), rec.get("y")])
        if not at:
            raise WorldError("Tally's position needs x and y")
        world = self.load()
        level = level_of(rec.get("level"))
        grid = self._floor(world, level)["map"]
        if not (0 <= at[1] < len(grid) and 0 <= at[0] < len(grid[at[1]])):
            raise WorldError("that is outside the vault")
        d = rec.get("doing") or {}
        kind = d.get("kind") if d.get("kind") in ("round", "go", "stay", "follow") else "round"
        out = {"x": at[0], "y": at[1], "level": level, "saved": time.time(),
               "doing": {"kind": kind, "why": txt(d.get("why"), 200), "name": txt(d.get("name"), 120),
                         "firm_until": float(d.get("firm_until") or 0)}}
        if rec.get("pose") in POSES:
            out["pose"] = rec["pose"]
        g = rec.get("goal") or {}
        if cell(g.get("at")):
            out["goal"] = {"at": cell(g["at"]), "level": level_of(g.get("level")), "name": txt(g.get("name"), 120),
                           "room": txt(g.get("room"), 40)}
        plan = [p for p in (rec.get("plan") or [])[:3] if isinstance(p, dict) and cell(p.get("at"))]
        if plan:
            out["plan"] = [{"at": cell(p["at"]), "level": level_of(p.get("level")), "name": txt(p.get("name"), 120),
                            "room": txt(p.get("room"), 40),
                            "why": txt(p.get("why"), 200)} for p in plan]
        _write_json(self.tally_file, out)
        return out

    def tally(self) -> dict | None:
        """Where Tally was when the game last saved, or None the first time. Old saves get level 0 (their
        goal and plan too); a save on a level that no longer exists is dropped, so Tally starts at the desk."""
        data = _read_json(self.tally_file, None)
        if not isinstance(data, dict):
            return data
        data["level"] = level_of(data.get("level"))
        for p in [data.get("goal")] + list(data.get("plan") or []):
            if isinstance(p, dict):
                p["level"] = level_of(p.get("level"))
        if floor_of(self.load(), data["level"]) is None:
            return None
        return data
