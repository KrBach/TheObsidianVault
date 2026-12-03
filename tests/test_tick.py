"""Tally's tick: the prompt is grounded in the map, and odd replies never move Tally anywhere strange."""

import json
import tempfile
import threading
import time
import unittest
from pathlib import Path

from obsidian_vault.moves import MoveLog
from obsidian_vault.tick import Ticker, build_prompt, nearby, parse

ROOT = Path(__file__).resolve().parent.parent


def world() -> dict:
    w = json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))
    w.update(json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8")))
    return w


class FakeBrain:
    def __init__(self, reply="", fail=False):
        self.reply, self.fail, self.lock, self.calls = reply, fail, threading.Lock(), []

    def muse(self, system, prompt, model):
        self.calls.append((system, prompt, model))
        if self.fail:
            raise RuntimeError("no claude here")
        return self.reply


class Cfg:
    tick_model = "haiku"

    def __init__(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.state_dir = Path(self._tmp.name)


class TickTest(unittest.TestCase):
    def setUp(self):
        self.w = world()

    def test_prompt_names_place_neighbours_and_spots(self):
        p = build_prompt(self.w, {"tally": {"x": 44, "y": 12}, "player": {"x": 44, "y": 8}, "here_minutes": 3})
        self.assertIn("(44,12) in The Hearth, by the still pool", p)
        self.assertIn("still pool", p.split("Near you:")[1].splitlines()[0])
        self.assertIn("(same room)", p)
        for s in self.w["spots"]:
            self.assertIn(f"- {s['id']}:", p)

    def test_scheduled_painting_only_at_the_easel(self):
        from obsidian_vault.world import World
        cfg = Cfg()
        cfg.atelier_ticks, cfg.atelier_per_day = True, 5
        t = Ticker(cfg, FakeBrain('{"go": "stay", "paint": {"prompt": "the easel", "caption": "The day the Atelier opened"}}'),
                   layout=World(cfg.state_dir))
        t.painter = lambda prompt: b"\x89PNG\r\n\x1a\nx"
        far = t.tick(self.w, {"tally": {"x": 44, "y": 7, "level": 0}})
        self.assertIn("only at an easel", far["painted"])
        near = t.tick(self.w, {"tally": {"x": 9, "y": 10, "level": 1}})
        self.assertEqual(near["painted"], "The day the Atelier opened")

    def test_a_check_in_at_the_easel_paints_once_and_hangs_it_next(self):
        from obsidian_vault.atelier import Atelier
        from obsidian_vault.world import World
        cfg = Cfg()
        cfg.atelier_ticks, cfg.atelier_per_day = True, 5
        layout = World(cfg.state_dir)
        reply = '{"go": "stay", "why": "I promised OWNER a woodcut of the Atelier opening", "paint": {"prompt": "a woodcut of a round room", "caption": "The Atelier opens"}}'
        t = Ticker(cfg, FakeBrain(reply), layout=layout)
        t.painter = lambda prompt: b"\x89PNG\r\n\x1a\nx"
        res = t.tick(self.w, {"tally": {"x": 9, "y": 10, "level": 1}})  # one step from the Atelier's easel
        self.assertEqual(res["painted"], "The Atelier opens")
        self.assertEqual([p["caption"] for p in Atelier(cfg.state_dir).all()], ["The Atelier opens"])
        self.assertIn("The Atelier opens", Atelier(cfg.state_dir).text())  # what list_paintings says
        self.assertIn("(painted: The Atelier opens)", t.moves.for_prompt(4))
        # the next check-in hangs the newest painting on the Atelier's west wall
        t.brain = FakeBrain('{"go": "stay", "hang": {"x": 1, "y": 8, "level": 1}}')
        res = t.tick(self.w, {"tally": {"x": 9, "y": 10, "level": 1}})
        self.assertIn("Hung", res["hung"])
        self.assertTrue(res["world"])
        self.assertEqual(Atelier(cfg.state_dir).all()[0]["hung"]["at"], [1, 8])
        # away from the easel: refused, nothing painted
        t.brain = FakeBrain(reply)
        res = t.tick(self.w, {"tally": {"x": 44, "y": 7, "level": 0}})
        self.assertIn("only at an easel", res["painted"])
        self.assertEqual(len(Atelier(cfg.state_dir).all()), 1)

    def test_a_check_in_is_told_what_it_can_do(self):
        p = build_prompt(self.w, {"may_paint": True, "paintings": "painted today 1 of 5; not hung: ab12 'X'"})
        self.assertIn("What a check-in can do", p)
        self.assertIn('"hang"', p)
        self.assertIn("not hung: ab12 'X'", p)
        self.assertIn("Do not say you are doing anything that is not on this list", p)
        self.assertNotIn('"paint"', build_prompt(self.w, {}))

    def test_nearby_says_your_desk(self):
        self.assertIn("your desk", nearby(self.w, 44, 4))

    def test_parse_spot_and_line(self):
        r = parse('Here: {"go": "Pool", "say": "  The pool  is quiet. "}', self.w)
        self.assertEqual((r["go"], r["at"], r["say"]), ("pool", [44, 12], "The pool is quiet."))

    def test_parse_unknown_or_garbage_stays(self):
        for reply in ("", "I'd like to go to the moon", '{"go": "moon"}', "{not json}"):
            self.assertEqual(parse(reply, self.w)["go"], "stay")
            self.assertIsNone(parse(reply, self.w)["at"])

    def test_spots_are_on_walkable_tiles(self):
        from obsidian_vault.world import floor_of
        legend, tiles = self.w["legend"], self.w["tiles"]
        for s in self.w["spots"]:
            x, y = s["at"]
            grid = floor_of(self.w, s.get("level", 0))["map"]  # each level is a map of its own
            self.assertFalse(tiles[legend[grid[y][x]]].get("solid"), s["id"])

    def test_ticker_skips_while_talking_and_survives_errors(self):
        brain = FakeBrain('{"go": "maproom", "say": ""}')
        t = Ticker(Cfg(), brain)
        with brain.lock:
            self.assertEqual(t.tick(self.w, {}).get("skipped"), "busy")
        self.assertEqual(t.tick(self.w, {})["go"], "maproom")
        self.assertEqual(brain.calls[0][2], "haiku")
        bad = Ticker(Cfg(), FakeBrain(fail=True)).tick(self.w, {})
        self.assertEqual(bad["go"], "stay")
        self.assertIn("no claude here", bad["error"])

    def test_parse_keeps_a_small_planned_round_of_real_places(self):
        r = parse('{"go": "pool", "why": "quiet", "then": [{"go": "maproom", "why": "check the indexes"},'
                  ' {"go": "moon"}, {"go": "desk"}]}', self.w)
        self.assertEqual([p["go"] for p in r["plan"]], ["maproom"])  # unknown places dropped, at most two looked at
        self.assertEqual(r["plan"][0]["why"], "check the indexes")

    def test_parse_rest(self):
        self.assertEqual(parse('{"go": "pool", "rest": "Sit"}', self.w)["rest"], "sit")
        self.assertEqual(parse('{"go": "stay", "rest": "lie"}', self.w)["rest"], "lie")
        self.assertEqual(parse('{"go": "pool", "rest": "dance"}', self.w)["rest"], "")

    def test_tick_choices_are_written_down_and_remembered(self):
        cfg = Cfg()
        brain = FakeBrain('{"go": "pool", "why": "the talk was long; I want the quiet", "say": "Quiet here.",'
                          ' "then": [{"go": "maproom", "why": "look at the new links"}]}')
        Ticker(cfg, brain).tick(self.w, {})
        memory = MoveLog(cfg.state_dir).for_prompt()
        self.assertIn("on your own, between conversations: you chose to go to by the still pool", memory)
        self.assertIn('Your reason: "the talk was long; I want the quiet"', memory)
        self.assertIn('Then you meant to go on to', memory)
        # the next tick is reminded of it
        Ticker(cfg, brain).tick(self.w, {})
        self.assertIn("Your own recent choices", brain.calls[-1][1])
        self.assertIn("the talk was long", brain.calls[-1][1])

    def test_talk_choices_and_old_entries(self):
        cfg = Cfg()
        from obsidian_vault.names import fill
        log = MoveLog(cfg.state_dir, fill=lambda t: fill(t, "Robin", "Tally"))
        log.add("talk", "settle", "by the still pool", "rest my feet", how="sit", item="floor")
        self.assertIn("in a conversation with Robin: you chose to sit down on the floor, by the still pool", log.for_prompt())
        log.add("talk", "stay", "", "we are talking")
        self.assertIn("in a conversation with Robin: you chose to stay where you were", log.for_prompt())
        old = json.dumps({"time": time.time() - 2 * 86400, "source": "tick", "kind": "go", "place": "x"})
        with open(log.path, "a", encoding="utf-8") as f:
            f.write(old + "\n")
        self.assertEqual(len(log.recent()), 2)  # a two-day-old move is not handed back


    def test_last_talk_survives_a_reload(self):
        cfg = Cfg()
        brain = FakeBrain('{"go": "stay"}')
        t = Ticker(cfg, brain)
        t.last_talk.add("shall we look at the map room later?", "Yes. After the ledger.")
        t.last_talk.add("good, I'll be back", "I'll be at the desk.")
        t.last_talk.add("one more", "x" * 400)
        t.tick(self.w, {})  # the page was reloaded: nothing about the talk in the payload
        prompt = brain.calls[-1][1]
        self.assertIn("The end of your last conversation", prompt)
        self.assertIn("good, I'll be back", prompt)
        self.assertIn("one more", prompt)
        self.assertNotIn("map room later", prompt)  # only the last two exchanges
        self.assertNotIn("x" * 301, prompt)

    def test_think_harder_starts_one_counted_research_errand(self):
        class FakeErrands:
            def __init__(self):
                self.started, self.recs = [], {}

            def start(self, op):
                self.started.append(op)
                self.recs[op["id"]] = {"status": "running"}

            def get(self, eid):
                return self.recs.get(eid)

        cfg = Cfg()
        cfg.thoughts_per_day, cfg.errands, cfg.claude_path, cfg.writes_mode = 2, True, "/bin/claude", "review"
        errands = FakeErrands()
        reply = '{"go": "stay", "think": {"about": "whether the Archive needs an index", "why": "it came up"}}'
        brain = FakeBrain(reply)
        t = Ticker(cfg, brain, errands)
        res = t.tick(self.w, {})
        self.assertIn("think", brain.calls[-1][1])  # offered in the prompt
        self.assertEqual(res["thinking"], "whether the Archive needs an index")
        self.assertNotIn("think", res)
        op = errands.started[0]
        self.assertEqual((op["errand_kind"], op["self_started"]), ("research", True))
        self.assertIn("whether the Archive needs an index", op["brief"])
        # one at a time: while it runs, no second thought, and the prompt says so
        res = t.tick(self.w, {})
        self.assertNotIn("thinking", res)
        self.assertIn("already thinking harder", brain.calls[-1][1])
        self.assertEqual(len(errands.started), 1)
        # a day's limit
        errands.recs[op["id"]]["status"] = "done"
        t.tick(self.w, {})
        for r in errands.recs.values():
            r["status"] = "done"
        res = t.tick(self.w, {})
        self.assertEqual(len(errands.started), 2)
        self.assertNotIn("thinking", res)
        saved = json.loads((cfg.state_dir / "thoughts.json").read_text())
        self.assertEqual(saved["total"], 2)
        # off, or with writes off, a tick is never offered the choice
        cfg2 = Cfg()
        cfg2.thoughts_per_day, cfg2.errands, cfg2.claude_path, cfg2.writes_mode = 3, True, "/bin/claude", "off"
        brain2 = FakeBrain(reply)
        self.assertNotIn("thinking", Ticker(cfg2, brain2, FakeErrands()).tick(self.w, {}))
        self.assertNotIn('"think"', brain2.calls[-1][1])


if __name__ == "__main__":
    unittest.main()
