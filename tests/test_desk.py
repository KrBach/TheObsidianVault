"""Tally's desk moves (Tally's request, Kristian agreed, 8 Dec): as one three-cell piece, by its middle,
on the ground floor; Tally's place behind it, the "desk" place, Tally's post and what stands on it go
with it. It is never cleared: the ledger lives on it."""

import tempfile
import unittest
from pathlib import Path

from obsidian_vault import vault_mcp
from obsidian_vault.world import World, WorldError


class DeskTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.w = World(Path(self.tmp.name))
        self.built = self.w.load()
        self.at = World.desk_at(self.built)
        self.post = list(self.built["tally"])

    def ids(self, world, y, xs):
        return [world["legend"][world["map"][y][x]] for x in xs]

    def test_the_desk_moves_one_step_and_everything_follows(self):
        x, y = self.at
        said = self.w.place("desk", x, y + 1)
        self.assertIn("Moved your desk", said)
        world = self.w.load()
        self.assertEqual(World.desk_at(world), [x, y + 1])
        self.assertEqual(self.ids(world, y + 1, (x - 1, x, x + 1)), ["desk_side", "desk", "desk_side_e"])
        self.assertEqual(self.ids(world, y, (x - 1, x, x + 1)), ["floor"] * 3, "the old cells are bare floor")
        self.assertEqual(world["tally"], [self.post[0], self.post[1] + 1], "Tally's place behind it follows")
        spot = next(s for s in world["spots"] if s["id"] == "desk")
        self.assertEqual(spot["at"], world["tally"], "the 'desk' place follows")
        self.assertIn(world["tally"], [p["at"] for p in world["tally_posts"]], "Tally's post follows")
        self.assertNotIn(self.post, [p["at"] for p in world["tally_posts"]])

    def test_what_stands_on_the_desk_goes_with_it(self):
        x, y = self.at
        self.w.place("candlestick", x + 1, y)
        self.w.place("desk", x, y + 1)
        self.assertIn({"x": x + 1, "y": y + 1, "level": 0, "item": "candlestick"}, self.w.load()["on"])

    def test_the_old_cells_take_furniture_and_the_new_ones_refuse_it(self):
        x, y = self.at
        self.w.place("desk", x, y + 1)
        self.w.place("chair", x - 1, y)  # where the desk's west end was
        world = self.w.load()
        self.assertEqual(world["legend"][world["map"][y][x - 1]], "chair")
        with self.assertRaises(WorldError):
            self.w.place("chair", x, y + 1)  # onto the desk

    def test_it_is_moved_not_cleared_and_only_onto_floor(self):
        x, y = self.at
        with self.assertRaisesRegex(WorldError, "moved .*not cleared"):
            self.w.clear(x, y)
        with self.assertRaisesRegex(WorldError, "bare floor"):
            self.w.place("desk", 2, 0)  # into a wall
        with self.assertRaisesRegex(WorldError, "ground floor"):
            self.w.place("desk", x, y, 1)
        self.assertEqual(World.desk_at(self.w.load()), self.at, "a refused move leaves it")

    def test_the_tool_moves_it(self):
        x, y = self.at
        said = vault_mcp.call_game(self.w, "place_furniture", {"item": "desk", "x": x, "y": y + 1})
        self.assertIn("OWNER sees it", said)
        self.assertEqual(World.desk_at(self.w.load()), [x, y + 1])


if __name__ == "__main__":
    unittest.main()
