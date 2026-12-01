"""Arrival check-ins (Tally's request, 1 Dec late): when Tally reaches a place they chose, the game asks
again with the look_closer view of that spot; Tally may go on, settle, tend the cat, place or clear a
piece, or stop, at most 8 times in a row, each step written in the moves log with its reason."""

import json
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.moves import MoveLog
from obsidian_vault.tick import ARRIVAL_CHAIN, Ticker, build_prompt, parse
from obsidian_vault.world import World

from tests.test_tick import Cfg, FakeBrain


class ArrivalTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.cfg = Cfg()
        self.cfg.state_dir = Path(tmp.name)
        self.layout = World(self.cfg.state_dir)
        self.w = self.layout.load()
        self.floor = next((x, y) for y, row in enumerate(self.w["map"]) for x, ch in enumerate(row)
                          if 2 < x < len(row) - 3 and 2 < y < len(self.w["map"]) - 3 and self.w["legend"].get(ch) == "floor"
                          and self.w["legend"].get(self.w["map"][y][x + 1]) == "floor")

    def payload(self, step=1):
        x, y = self.floor
        return {"tally": {"x": x, "y": y, "level": 0}, "player": {"x": x, "y": y, "level": 0},
                "arrived": {"name": "by the pool", "at": [x, y]}, "chain": step, "chain_max": ARRIVAL_CHAIN}

    def test_the_prompt_says_where_you_arrived_and_what_you_see(self):
        p = build_prompt(self.w, {**self.payload(3), "look": "Around you: a reading candle."})
        self.assertIn("You just arrived at by the pool (stop 3 of at most 8", p)
        self.assertIn("Around you: a reading candle.", p)
        self.assertIn('"stop": true', p)
        self.assertNotIn("then", p.splitlines()[-1])  # no planned round on an arrival

    def test_parse_place_clear_and_stop(self):
        r = parse('{"go": "stay", "place": {"item": "Candle", "x": 3, "y": 4}, "why": "too dark to read"}', self.w)
        self.assertEqual(r["furnish"], {"place": "candle", "x": 3, "y": 4})
        self.assertEqual(parse('{"go": "stay", "clear": {"x": 3, "y": 4}}', self.w)["furnish"]["clear"], True)
        self.assertTrue(parse('{"stop": true, "why": "enough"}', self.w)["stop"])

    def test_an_arrival_places_a_piece_and_logs_the_step(self):
        x, y = self.floor
        brain = FakeBrain(json.dumps({"go": "stay", "place": {"item": "candle", "x": x + 1, "y": y},
                                      "why": "a light for the chair"}))
        res = Ticker(self.cfg, brain, layout=self.layout).tick(self.w, self.payload(2))
        self.assertIn("Placed a", res["furnished"])
        self.assertTrue(res["world"])
        self.assertEqual(self.layout.load()["legend"][self.layout.load()["map"][y][x + 1]], "candle")
        self.assertIn("You just arrived", brain.calls[0][1])
        self.assertIn("Around you at", brain.calls[0][1])  # the look_closer view went in
        rec = MoveLog(self.cfg.state_dir).recent(1)[-1]
        self.assertEqual((rec["source"], rec["kind"]), ("arrive", "place"))
        self.assertTrue(rec["why"].startswith("[arrival 2/8] a light for the chair"))

    def test_a_refused_change_is_reported_not_raised(self):
        brain = FakeBrain('{"go": "stay", "place": {"item": "wall", "x": 0, "y": 0}, "why": "why not"}')
        res = Ticker(self.cfg, brain, layout=self.layout).tick(self.w, self.payload())
        self.assertTrue(res["furnished"].startswith("Not done:"))
        self.assertNotIn("world", res)

    def test_a_stop_ends_the_walk_and_says_so(self):
        brain = FakeBrain('{"stop": true, "why": "nothing more to do here"}')
        res = Ticker(self.cfg, brain, layout=self.layout).tick(self.w, self.payload(8))
        self.assertTrue(res["stop"])
        rec = MoveLog(self.cfg.state_dir).recent(1)[-1]
        self.assertEqual(rec["kind"], "stop")
        self.assertIn("[arrival 8/8]", rec["why"])


if __name__ == "__main__":
    unittest.main()
