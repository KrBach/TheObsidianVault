"""No painted floor under furniture (Tally's 8 Dec item 13): a sprite that brings its own floor square
shows that square on every floor it stands on (a green patch under the easel on wide oak). Pictures are
cut to the piece itself; the room draws the floor.

The check looks for a thin sheet at floor level: some diamond whose left, right and front corners are
opaque on one row while nothing rises from its side corners (a plinth, a box or a leg does). It cannot
tell a plinth that belongs to the piece from a painted floor, so a version that is flagged says which it
is in its version.json: "floor": "own" (its base belongs to it, looked at by eye) or "floor": "plate" (a
painted floor still to cut; it shows on the floor if chosen). New art that is flagged fails here until
someone looks.
"""

import json
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from godot_check import read_png  # noqa: E402

ART = ROOT / "art" / "assets"
TILES = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))["tiles"]
FLAT = {"block", "mat", "rug", "papers", "pool", "edge", "door", "inlay", "glint", "floor"}
FILLS_CELL = ("wall", "fireplace", "desk", "rug")  # pieces drawn edge to edge in their cell
DEFAULTS_OWN = {"lamp_post": "a stone foot", "scrying_orb": "its pedestal", "small_orb": "its stand",
                "crate": "its own bottom boards", "barrel": "its own base"}  # crate, barrel: 10 Dec, as their versions


def floor_plate(path: Path):
    """The size (0-1) of a thin opaque diamond at floor level in a 64-wide sprite, or None."""
    w, h, rows = read_png(path)
    if w != 64:
        return None
    a = lambda x, y: 0 <= y < h and rows[y][x * 4 + 3] > 128  # noqa: E731
    for cy in range(h - 22, h - 11):  # the art's floor may sit a few rows off the anchor
        for k in range(30, 98, 2):
            dx, dy = int(32 * k / 100), int(16 * k / 100)
            left, right = 32 - dx, 31 + dx
            corners = a(left, cy) and a(right, cy) and (a(32, cy + dy - 1) or a(31, cy + dy - 1))
            if corners and not a(left, cy - 5) and not a(right, cy - 5):
                return k / 100
    return None


def furniture_pictures():
    """(path, its tile id, its version folder or None for art/assets) for every furniture still."""
    for p in sorted(ART.rglob("*.png")):
        if p.name.endswith("_glow.png") or re.search(r"_f\d+$", p.stem) or p.parent.name.startswith("sheet"):
            continue
        tid = re.sub(r"_v\d+$", "", p.stem)
        t = TILES.get(tid)
        if not t or t.get("iso", {}).get("shape") in FLAT or tid.startswith(FILLS_CELL):
            continue
        version = p.parent if (p.parent / "version.json").is_file() else None
        if version is None and p.parent != ART:
            continue  # loose tries beside the versions are never drawn
        yield p, tid, version


class NoPaintedFloorTest(unittest.TestCase):
    def test_no_furniture_brings_a_floor_square(self):
        unlooked = []
        for p, tid, version in furniture_pictures():
            if floor_plate(p) is None:
                continue
            if version is None:
                if tid not in DEFAULTS_OWN:
                    unlooked.append(str(p.relative_to(ROOT)))
                continue
            label = json.loads((version / "version.json").read_text(encoding="utf-8")).get("floor")
            if label not in ("own", "plate"):
                unlooked.append(str(p.relative_to(ROOT)))
        self.assertEqual(unlooked, [], "These seem to carry a painted floor: cut it out (the room draws the "
                         "floor), or after looking set \"floor\": \"own\" (a base of its own) or \"plate\" "
                         "(still to cut) in the version.json.")

    def test_what_is_drawn_now_is_clean(self):
        # the defaults and the versions this game shows by default: the easel, the rush chair, the motes
        for rel in ("easel.png", "candidates/chair/rush-chair/chair.png", "candidates/chair/rush-chair/chair_ne.png"):
            self.assertIsNone(floor_plate(ART / rel), rel)

    def test_the_check_sees_a_painted_square(self):
        # known plates it must keep seeing: a sandy square under the bell, rubble under the stone basin
        for rel in ("candidates/bell/brass-gallows/bell.png", "candidates/brazier/stone-basin/brazier.png"):
            self.assertIsNotNone(floor_plate(ART / rel), rel)


if __name__ == "__main__":
    unittest.main()
