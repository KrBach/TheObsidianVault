"""Small life in the vault: pool ripples, a page the cat knocks loose, a candle that gutters, the imp's flourish.

The Godot client plays these out. The rates come from `ambient` in world/vault.json, so they are checked here.
"""

import tempfile
import unittest
from pathlib import Path

from obsidian_vault.world import World

ROOT = Path(__file__).resolve().parent.parent


def load_world():
    tmp = tempfile.TemporaryDirectory()
    try:
        return World(Path(tmp.name) / "state").load()
    finally:
        tmp.cleanup()


def cells(world, tid):
    return [(x, y) for y, row in enumerate(world["map"]) for x, ch in enumerate(row) if world["legend"].get(ch) == tid]


def room_of(world, x, y):
    for r in world["rooms"]:
        rx, ry, w, h = r["rect"]
        if rx <= x < rx + w and ry <= y < ry + h:
            return r["id"]
    return None


class RatesTest(unittest.TestCase):
    """The tuning in world/vault.json keeps every event rare and quiet."""

    @classmethod
    def setUpClass(cls):
        cls.world = load_world()
        cls.a = cls.world["ambient"]

    def test_ripples_are_occasional_and_slow(self):
        r = self.a["ripple"]
        self.assertGreaterEqual(r["min_s"], 30)
        self.assertGreater(r["max_s"], r["min_s"])
        self.assertGreaterEqual(r["life_s"], 3)  # slow: a ring takes seconds to spread and fade
        self.assertLessEqual(r["max_at_once"], 3)
        self.assertTrue(cells(self.world, "pool"))

    def test_pages_only_in_their_room_and_not_often(self):
        p = self.a["page"]
        self.assertTrue(0 < p["chance"] < 1)
        self.assertGreaterEqual(p["cooldown_s"], 60)
        self.assertGreaterEqual(p["settle_min_s"], 60)
        self.assertGreater(p["settle_max_s"], p["settle_min_s"])
        rooms = {room_of(self.world, x, y) for x, y in cells(self.world, "papers")}
        self.assertIn(p["room"], rooms)

    def test_a_candle_at_most_once_an_hour(self):
        c = self.a["candle"]
        self.assertGreaterEqual(c["min_gap_s"], 3600)
        self.assertTrue(0 < c["chance"] < 1)
        self.assertGreaterEqual(c["check_s"], 10)
        self.assertTrue(cells(self.world, "candle"))


if __name__ == "__main__":
    unittest.main()
