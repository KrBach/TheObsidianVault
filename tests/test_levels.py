"""Levels groundwork: the map, named places and resident positions carry a level, all 0 for now.

Saves written before levels existed (no "level" anywhere) must keep working and read as level 0.
"""

import json
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.cat import Cat
from obsidian_vault.world import World, level_of

ROOT = Path(__file__).resolve().parents[1]


class LevelOfTest(unittest.TestCase):
    def test_missing_or_odd_values_are_level_0(self):
        for v in (None, "", "upstairs", [], {}, 1.5, True, float("nan"), float("inf")):
            self.assertEqual(level_of(v), 0, v)
        self.assertEqual(level_of(0), 0)
        self.assertEqual(level_of(2), 2)
        self.assertEqual(level_of("1"), 1)
        self.assertEqual(level_of(-1.0), -1)


class LevelMigrationTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name) / "state"
        self.state.mkdir()
        self.w = World(self.state)

    def tearDown(self):
        self.tmp.cleanup()

    def test_the_built_map_is_level_0(self):
        built = json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))
        self.assertEqual(built.get("level"), 0)
        world = self.w.load()
        self.assertEqual(world["level"], 0)
        self.assertTrue(world["spots"])
        self.assertTrue(all(s["level"] == 0 for s in world["spots"]))

    def test_an_old_overlay_without_levels_still_loads(self):
        # a world.json from before levels: a moved candle and a named place with no level
        (self.state / "world.json").write_text(json.dumps(
            {"tiles": {"30,12": "i"}, "spots": [{"id": "nook", "name": "by the candle", "at": [31, 12], "room": ""}]}),
            encoding="utf-8")
        world = self.w.load()
        nook = next(s for s in world["spots"] if s["id"] == "nook")
        self.assertEqual(nook["level"], 0)
        self.assertEqual(world["legend"][world["map"][12][30]], "candle")
        # and Tally can still go there
        self.w.set_intent("go", "nook", "testing")
        self.assertEqual(json.loads((self.state / "intent.json").read_text(encoding="utf-8"))["level"], 0)

    def test_a_new_place_is_saved_with_its_level(self):
        self.w.name_place("nook", "a quiet corner", 31, 12)
        saved = json.loads((self.state / "world.json").read_text(encoding="utf-8"))
        self.assertEqual(saved["spots"][0]["level"], 0)

    def test_an_old_tally_save_reads_as_level_0(self):
        (self.state / "tally.json").write_text(json.dumps({"x": 26, "y": 3, "doing": {"kind": "round"}}), encoding="utf-8")
        self.assertEqual(self.w.tally()["level"], 0)
        self.assertEqual(self.w.tally()["x"], 26)

    def test_tallys_level_is_saved(self):
        out = self.w.save_tally({"x": 26, "y": 3, "doing": {"kind": "stay"}})  # an old browser sends no level
        self.assertEqual(out["level"], 0)
        self.assertEqual(self.w.tally()["level"], 0)

    def test_the_cats_level_is_kept_and_old_saves_read_as_0(self):
        (self.state / "cat.json").write_text(json.dumps({"x": 25, "y": 2, "mood": "sleepy"}), encoding="utf-8")
        cat = Cat(self.state)
        self.assertEqual(cat.get()["level"], 0)
        self.assertEqual(cat.save({"x": 25, "y": 2, "level": 0, "mood": "sleepy"})["level"], 0)
        self.assertEqual(cat.save({"x": 25, "y": 2})["level"], 0)


class ResidentLevelsInTheBrowserTest(unittest.TestCase):
    def test_every_resident_starts_on_level_0(self):
        main = (ROOT / "web" / "js" / "main.js").read_text(encoding="utf-8")
        den = (ROOT / "web" / "js" / "denizens.js").read_text(encoding="utf-8")
        self.assertIn('player: { kind: "player", x: 0, y: 0, level: 0', main)
        self.assertIn('tally: { kind: "tally", x: 0, y: 0, level: 0', main)
        for kind in ("cat", "imp", "brass"):
            self.assertRegex(den, rf'const {kind} = \{{ kind: "{kind}", x: [^,]+, y: [^,]+, level: 0,')
        self.assertIn("t.level = saved.level || 0", main)  # an old Tally save comes back on level 0


if __name__ == "__main__":
    unittest.main()
