"""Tally's own changes to the vault: laid over the map, checked by the map check, never in the repo."""

import json
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.world import World, WorldError


class WorldTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.w = World(Path(self.tmp.name) / "state")

    def tearDown(self):
        self.tmp.cleanup()

    def at(self, x, y):
        world = self.w.load()
        return world["legend"][world["map"][y][x]]

    def test_furniture_can_be_placed_and_used(self):
        world = self.w.load()
        for item in ("chair", "bench", "couch", "hammock", "bed", "treadmill", "cushion"):
            self.assertIn("use", world["tiles"][item], item)
        self.w.place("bed", 46, 33)
        self.assertEqual(self.at(46, 33), "bed")
        # the built-in pieces stand where the spots say
        for sid, kind in (("couch", "couch"), ("hammock", "hammock"), ("pool_chair", "chair"), ("hall_bench", "bench")):
            spot = next(s for s in world["spots"] if s["id"] == sid)
            self.assertEqual(self.at(*spot["at"]), kind)

    def test_a_built_in_place_goes_when_its_furniture_moves(self):
        self.w.clear(37, 35)  # the hall bench...
        self.w.place("bench", 43, 35)  # ...moved beside the bell
        ids = [s["id"] for s in self.w.load()["spots"]]
        self.assertNotIn("hall_bench", ids)
        self.assertIn("couch", ids)  # the rest stay

    def test_settle_intent(self):
        msg = self.w.settle("sit", "rest my feet", item="floor", place="pool")
        self.assertIn("on the floor by the still pool", msg)
        intent = self.w.take_intent()
        self.assertEqual((intent["kind"], intent["how"], intent["item"], intent["spot"]), ("settle", "sit", "floor", "pool"))
        self.w.settle("lie", "watch the notes", item="hammock")
        self.assertEqual(self.w.take_intent()["item"], "hammock")
        for bad in (("dance", ""), ("lie", "treadmill"), ("walk", "floor"), ("sit", "shelf")):
            with self.assertRaises(WorldError):
                self.w.settle(bad[0], "x", item=bad[1])
        with self.assertRaises(WorldError):
            self.w.settle("sit", "x", place="moon")

    def test_place_and_clear_a_candle(self):
        self.w.place("candle", 46, 33)
        self.assertEqual(self.at(46, 33), "candle")
        self.w.clear(46, 33)
        self.assertEqual(self.at(46, 33), "floor")
        log = (Path(self.tmp.name) / "state" / "world-journal.jsonl").read_text().splitlines()
        self.assertEqual(len(log), 2)

    def test_blocking_a_doorway_is_refused(self):
        # (64,12) is the Scriptorium's door to the east gallery; (64,11) is the floor in front of it
        with self.assertRaises(WorldError) as e:
            self.w.place("pool", 64, 11)
        self.assertIn("break the map", str(e.exception))
        self.assertEqual(self.at(64, 11), "floor")

    def test_fixed_things_and_bad_items(self):
        for args in (("shelf", 46, 33), ("candle", 0, 0), ("pool", 44, 4), ("pool", 44, 36)):
            with self.assertRaises(WorldError):
                self.w.place(*args)
        with self.assertRaises(WorldError):
            self.w.clear(44, 5)  # the desk
        with self.assertRaises(WorldError):
            self.w.place("brazier", 46, 32)  # braziers stand against a wall

    def test_columns_frame_the_hearth_arch(self):
        # free-standing columns may stand beside the wall ends of the arch, and are solid like a wall
        world = self.w.load()
        col = world["tiles"]["column"]
        self.assertTrue(col["solid"])
        self.assertNotIn("use", col)  # nothing to sit or lie on
        self.assertNotIn("lamp", col)
        for x in (42, 46):  # the Stem's mouth into the Hearth
            self.assertEqual(self.at(x - 1 if x == 42 else x + 1, 26), "wall")
            self.w.place("column", x, 26)
            self.assertEqual(self.at(x, 26), "column")
        # standing in the open is fine too, unlike a brazier
        self.w.place("column", 46, 33)
        self.w.clear(46, 33)
        self.assertEqual(self.at(46, 33), "floor")
        # and it cannot block a doorway
        with self.assertRaises(WorldError):
            self.w.place("column", 64, 11)

    def test_place_furniture_lists_column(self):
        from obsidian_vault.vault_mcp import GAME_TOOLS, TOOLS
        tool = next(t for t in TOOLS + GAME_TOOLS if t["name"] == "place_furniture")
        self.assertIn("column", tool["inputSchema"]["properties"]["item"]["description"])
        self.assertIn("column", tool["description"].lower())

    def test_named_places_and_intents(self):
        self.w.name_place("reading-nook", "by the new candle", 47, 33)
        spot = next(s for s in self.w.load()["spots"] if s["id"] == "reading-nook")
        self.assertEqual((spot["at"], spot["room"]), ([47, 33], "hall"))
        with self.assertRaises(WorldError):
            self.w.name_place("pool", "mine now", 47, 33)
        msg = self.w.set_intent("go", "reading-nook", "a quiet minute after the talk")
        self.assertIn("until the game next asks you", msg)
        intent = self.w.take_intent()
        self.assertEqual((intent["kind"], intent["at"], intent["why"]), ("go", [47, 33], "a quiet minute after the talk"))
        self.assertIsNone(self.w.take_intent())
        with self.assertRaises(WorldError):
            self.w.set_intent("go", "the moon")

    def test_tally_can_end_the_conversation(self):
        self.assertIsNone(self.w.take_end_talk())
        msg = self.w.end_talk("off to the pool")
        self.assertIn("free to move again", msg)
        self.assertEqual(self.w.take_end_talk()["why"], "off to the pool")
        self.assertIsNone(self.w.take_end_talk())  # taken once

    def test_tally_position_is_kept_across_sessions(self):
        self.assertIsNone(self.w.tally())
        self.w.save_tally({"x": 20, "y": 4, "pose": "lie", "evil": "x",
                           "doing": {"kind": "stay", "why": "  resting\n by the pool ", "firm_until": 0},
                           "plan": [{"at": [22, 3], "name": "by the chair", "why": "then read"}, {"at": "bad"}]})
        again = World(self.w.state)  # a new game, same state folder
        t = again.tally()
        self.assertEqual((t["x"], t["y"], t["pose"]), (20, 4, "lie"))
        self.assertEqual(t["doing"], {"kind": "stay", "why": "resting by the pool", "name": "", "firm_until": 0.0})
        self.assertEqual([p["at"] for p in t["plan"]], [[22, 3]])
        self.assertNotIn("evil", t)
        self.w.save_tally({"x": 1, "y": 1, "doing": {"kind": "rule the world"}, "pose": "dance"})
        self.assertEqual(self.w.tally()["doing"]["kind"], "round")
        self.assertNotIn("pose", self.w.tally())
        with self.assertRaises(WorldError):
            self.w.save_tally({"x": 9999, "y": 1})
        with self.assertRaises(WorldError):
            self.w.save_tally({"x": "a", "y": 1})

    def test_map_text_has_coordinates(self):
        text = self.w.map_text("hall")
        self.assertIn(" 33  ", text)
        self.assertIn("B the front desk bell", text)


if __name__ == "__main__":
    unittest.main()


class NewGroundFloorTest(unittest.TestCase):
    """When the ground floor is rebuilt, a saved game's changes to the old one move out (world.py)."""

    def test_old_ground_floor_changes_move_out_and_the_rest_stays(self):
        import json as _json
        from obsidian_vault.atelier import Atelier
        with tempfile.TemporaryDirectory() as d:
            state = Path(d)
            (state / "world.json").write_text(_json.dumps({
                "tiles": {"22,1": "H", "5,5,1": "i"},
                "spots": [{"id": "pond_seat", "name": "old chair", "at": [22, 1]},
                          {"id": "painting_wall", "name": "by the paintings", "at": [2, 8], "level": 1, "room": "atelier"}],
                "on": {"59,11": "small_orb"}}), encoding="utf-8")
            (state / "tally.json").write_text(_json.dumps({"x": 22, "y": 1, "level": 0, "pose": "sit"}), encoding="utf-8")
            (state / "cat.json").write_text(_json.dumps({"x": 23, "y": 2, "level": 0, "mood": "curious", "affinity": {"owner": {"value": 0.4}}}), encoding="utf-8")
            a = Atelier(state, 5, lambda prompt: b"\x89PNG\r\n\x1a\nx")
            pid = a.paint("the fireplace", "The day the fireplace went in")["id"]
            paintings = _json.loads((a.dir / "paintings.json").read_text())
            paintings[0]["hung"] = {"at": [31, 0], "level": 0, "face": "south"}
            (a.dir / "paintings.json").write_text(_json.dumps(paintings))
            w = World(state)
            world = w.load()
            ids = [s["id"] for s in world["spots"]]
            self.assertNotIn("pond_seat", ids)
            self.assertIn("painting_wall", ids, "the Atelier's own place stays")
            self.assertEqual(world["on"], [])
            ov = _json.loads((state / "world.json").read_text())
            self.assertEqual(ov["tiles"], {"5,5,1": "i"})
            moved = _json.loads(next(state.glob("world-before-*.json")).read_text())["moved_out"]
            self.assertEqual(moved["tiles"], {"22,1": "H"})
            self.assertEqual(moved["paintings"], [pid])
            self.assertIsNone(Atelier(state).all()[0]["hung"], "taken down, kept")
            self.assertFalse((state / "tally.json").exists(), "Tally starts at the desk")
            cat = _json.loads((state / "cat.json").read_text())
            self.assertNotIn("x", cat)
            self.assertEqual(cat["affinity"]["owner"]["value"], 0.4, "Vellum still likes OWNER")
            w.load()
            self.assertEqual(len(list(state.glob("world-before-*.json"))), 1, "only once")
