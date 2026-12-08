"""Rugs (Tally's request, 8 Dec, item 4): a round rug, a square rug and a runner in both directions,
lying flat on the floor, walked over, placed and swapped with place_furniture like any other piece.
Runners tile: each version brings an east-west and a north-south file that meet edge to edge."""

import json
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.art import versions
from obsidian_vault.world import MOVABLE, World

ROOT = Path(__file__).resolve().parent.parent
RUGS = ("rug_round", "rug_area", "rug_runner", "rug_runner_y")
TILES = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))["tiles"]


class RugTest(unittest.TestCase):
    def test_rugs_are_flat_walkable_movable_and_drawn(self):
        for tid in RUGS:
            self.assertIn(tid, MOVABLE)
            self.assertFalse(TILES[tid]["solid"], tid)
            self.assertEqual(TILES[tid]["iso"]["shape"], "rug", tid)
            self.assertTrue((ROOT / "art" / "assets" / f"{tid}.png").is_file(), f"{tid} has a default file")

    def test_runner_versions_bring_both_directions(self):
        woven = [v for v in versions()["rug_runner"] if v["id"].startswith("woven-")]
        self.assertEqual(len(woven), 2)
        for v in woven:
            self.assertEqual(sorted(v["files"]), ["rug_runner.png", "rug_runner_y.png"], v["id"])

    def test_tally_lays_rugs_and_swaps_one_for_a_chair(self):
        with tempfile.TemporaryDirectory() as tmp:
            w = World(Path(tmp))
            w.place("rug_round", 37, 8)
            w.place("rug_area", 37, 11)
            for x in (41, 42, 43):
                w.place("rug_runner", x, 10)
            for y in (10, 11):
                w.place("rug_runner_y", 46, y)
            world = w.load()
            ids = lambda x, y: world["legend"][world["map"][y][x]]
            self.assertEqual([ids(x, 10) for x in (41, 42, 43)], ["rug_runner"] * 3)
            self.assertEqual([ids(46, y) for y in (10, 11)], ["rug_runner_y"] * 2)
            self.assertEqual((ids(37, 8), ids(37, 11)), ("rug_round", "rug_area"))
            w.place("chair", 37, 8)  # one thing to a cell: the chair takes the rug's place
            world = w.load()
            self.assertEqual(ids(37, 8), "chair")
            self.assertIn("Cleared the runner", w.clear(42, 10))


if __name__ == "__main__":
    unittest.main()
