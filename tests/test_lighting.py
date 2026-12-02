"""Lighting: a base light per room (world.lighting in world/vault.json) and light that follows furniture.

The Godot client draws the light (godot/world/lighting.gd, tested in godot/tests). The table and the
furniture it reads come from the server, so they are tested here.
"""

import json
import re
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.world import World

ROOT = Path(__file__).resolve().parent.parent
PALETTE_GD = ROOT / "godot" / "world" / "palette.gd"
CANDLE = (46, 33)  # open floor in the Entrance Hall (also used by test_world)


def level(world, room):
    return world["lighting"]["rooms"][room]["level"]


class RoomLevelTableTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.world = World(Path(self.tmp.name) / "state").load()

    def tearDown(self):
        self.tmp.cleanup()

    def test_every_room_has_a_level_and_nothing_else_does(self):
        table = self.world["lighting"]["rooms"]
        rooms = {r["id"] for r in self.world["rooms"]}
        self.assertEqual(set(table), rooms)
        for rid, row in table.items():
            self.assertGreater(row["level"], 0, rid)
            self.assertLessEqual(row["level"], 2.5, rid)  # past this, flames stop standing out
            self.assertTrue(0 <= row.get("warm", 0) <= 1, rid)
        self.assertIn("level", self.world["lighting"]["default"])

    def test_the_levels_follow_the_brief(self):
        w = self.world
        others = [r["id"] for r in w["rooms"] if r["id"] != "scriptorium"]
        self.assertTrue(all(level(w, "scriptorium") > level(w, r) for r in others), "the writing room is brightest")
        self.assertTrue(all(level(w, "archive") < level(w, r) for r in others if r != "archive"), "cold memory is dimmest")
        self.assertGreater(level(w, "hearth"), level(w, "library"))  # warm and fairly bright
        self.assertEqual(level(w, "library"), level(w, "maproom"))  # both medium
        self.assertLess(level(w, "graph"), level(w, "library"))  # medium-low
        self.assertLess(level(w, "dormitory"), level(w, "graph"))  # dim...
        rows = w["lighting"]["rooms"]
        self.assertGreaterEqual(rows["dormitory"]["warm"], 0.5)  # ...and warm
        self.assertGreaterEqual(rows["hearth"]["warm"], 0.5)
        self.assertEqual(rows["archive"].get("warm", 0), 0)  # cold


class LightFollowsFurnitureTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.w = World(Path(self.tmp.name) / "state")

    def tearDown(self):
        self.tmp.cleanup()

    def light_at(self, world, x, y):
        return world["tiles"][world["legend"][world["map"][y][x]]].get("iso", {}).get("light")

    def test_a_placed_candle_gives_flickering_light_and_a_cleared_one_none(self):
        self.assertIsNone(self.light_at(self.w.load(), *CANDLE))
        self.w.place("candle", *CANDLE)
        light = self.light_at(self.w.load(), *CANDLE)
        self.assertIsNotNone(light)
        self.assertTrue(light.get("flicker"))
        self.assertGreater(light["radius"], 1)
        self.w.clear(*CANDLE)
        self.assertIsNone(self.light_at(self.w.load(), *CANDLE))

    def test_every_flame_flickers(self):
        tiles = self.w.load()["tiles"]
        for tid in ("candle", "brazier", "fireplace"):
            self.assertTrue(tiles[tid]["iso"]["light"].get("flicker"), tid)


COLOUR_KEYS = ("color", "floor", "stripe", "mantel", "cork", "pillow", "rail", "glow", "eyes", "paw", "tip", "metal", "apron", "skin")


class PaletteTest(unittest.TestCase):
    """Colours in an iso block may name a palette entry (godot/world/palette.gd) instead of a hex value."""

    def palette_names(self):
        src = PALETTE_GD.read_text(encoding="utf-8")
        body = src[src.index("const PALETTE := {"):]
        body = body[:body.index("\n}")]
        return set(re.findall(r'"(\w+)":', body))

    def test_every_named_colour_is_in_the_palette(self):
        names = self.palette_names()
        for accent in ("ember", "ink", "brass"):
            self.assertIn(accent, names)
        tiles = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))
        defs = {**tiles["tiles"], **tiles["creatures"]}
        for tid, d in defs.items():
            iso = d.get("iso", {})
            values = [iso.get(k) for k in COLOUR_KEYS] + [iso.get("light", {}).get("color")]
            for v in values:
                if isinstance(v, str) and not v.startswith("#"):
                    self.assertIn(v, names, f"{tid}: '{v}' is not in palette.js")

    def test_creatures_keep_hex_colours(self):
        # portrait.js reads a creature's iso.color and glow directly, so those stay hex
        tiles = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))
        for cid, d in tiles["creatures"].items():
            for k in ("color", "glow"):
                v = d.get("iso", {}).get(k)
                if v:
                    self.assertTrue(v.startswith("#"), f"{cid}.iso.{k}")


class PresetTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.world = World(Path(self.tmp.name) / "state").load()

    def tearDown(self):
        self.tmp.cleanup()

    def test_presets_run_from_bright_to_gloom(self):
        p = self.world["lighting"]["presets"]
        self.assertGreater(p["bright"]["level"], p["lit"]["level"])
        self.assertGreater(p["lit"]["level"], p["dim"]["level"])
        self.assertGreater(p["dim"]["level"], p["gloom"]["level"])
        # a cellar is darker than the dimmest room upstairs
        self.assertLess(p["gloom"]["level"], min(r["level"] for r in self.world["lighting"]["rooms"].values()))


if __name__ == "__main__":
    unittest.main()
