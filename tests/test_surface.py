"""Things that stand on furniture (tiles.json "place": "surface", hosts with "surface": {"top"}): Tally
sets a small orb on a table with place_furniture, clears it off, and it goes with the table."""

import tempfile
import unittest
from pathlib import Path

from obsidian_vault.world import World, WorldError, on_surface, surface_of


def find(world, tid):
    for y, row in enumerate(world["map"]):
        for x, ch in enumerate(row):
            if world["legend"].get(ch) == tid:
                return x, y
    raise AssertionError(f"no {tid} on the map")


class SurfaceTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.w = World(Path(tmp.name))
        self.world = self.w.load()

    def test_the_tiles_say_where_things_go(self):
        t = self.world["tiles"]
        self.assertEqual(surface_of(t["table"]), 13)
        self.assertEqual(surface_of(t["shelf"]), 46)
        self.assertIsNone(surface_of(t["floor"]))
        self.assertTrue(on_surface(t["small_orb"]))
        self.assertFalse(on_surface(t["lamp_post"]))

    def test_a_small_orb_goes_on_a_table_and_comes_off_first(self):
        x, y = find(self.world, "scribe_desk")
        said = self.w.place("small_orb", x, y)
        self.assertIn("on the", said)
        world = self.w.load()
        self.assertEqual(world["on"], [{"x": x, "y": y, "level": 0, "item": "small_orb"}])
        self.assertEqual(world["legend"][world["map"][y][x]], "scribe_desk", "the desk stays")
        self.assertIn("small scrying orb at", self.w.map_text())
        self.assertIn("Took the small scrying orb off", self.w.clear(x, y))
        self.assertEqual(self.w.load()["on"], [])
        self.assertIn("Cleared", self.w.clear(x, y), "then the desk itself")

    def test_not_on_the_bare_floor(self):
        x, y = find(self.world, "floor")
        with self.assertRaisesRegex(WorldError, "stands on furniture"):
            self.w.place("small_orb", x, y)

    def test_it_goes_with_the_table_it_stood_on(self):
        x, y = find(self.world, "scribe_desk")
        self.w.place("small_orb", x, y)
        self.w.place("chair", x, y)  # the desk is swapped for a chair
        self.assertEqual(self.w.load()["on"], [])


if __name__ == "__main__":
    unittest.main()
