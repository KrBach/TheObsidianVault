"""Levels: separate maps, linked by stairs. The ground floor is level 0; the cellar under the Archive is -1.

Saves written before levels existed (no "level" anywhere) must keep working and read as level 0.
"""

import copy
import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.cat import Cat
from obsidian_vault.check_map import check, main as check_map_main
from obsidian_vault.world import World, WorldError, floor_of, level_of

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
        # every built-in place has a level: the ground floor's carry none in vault.json and read as 0
        built = {s["id"]: s for s in json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))["spots"]}
        for s in world["spots"]:
            self.assertEqual(s["level"], built[s["id"]].get("level", 0), s["id"])
        self.assertTrue(all(s["level"] == 0 for s in world["spots"] if s["id"] not in ("cellar", "atelier")))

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

    def test_tally_in_the_cellar_cannot_pet_the_cat_upstairs(self):
        (self.state / "cat.json").write_text(json.dumps({"x": 25, "y": 2, "mood": "sleepy"}), encoding="utf-8")
        cat = Cat(self.state)
        res = cat.tend("tally", "pet", {"x": 25, "y": 2, "level": -1})  # same cell, one floor down
        self.assertFalse(res["ok"])
        self.assertIn("another level", res["text"])


class ResidentLevelsInTheBrowserTest(unittest.TestCase):
    def test_every_resident_starts_on_level_0(self):
        main = (ROOT / "web" / "js" / "main.js").read_text(encoding="utf-8")
        den = (ROOT / "web" / "js" / "denizens.js").read_text(encoding="utf-8")
        self.assertIn('player: { kind: "player", x: 0, y: 0, level: 0', main)
        self.assertIn('tally: { kind: "tally", x: 0, y: 0, level: 0', main)
        for kind in ("cat", "imp", "brass"):
            self.assertRegex(den, rf'const {kind} = \{{ kind: "{kind}", x: [^,]+, y: [^,]+, level: 0,')
        self.assertIn("t.level = saved.level || 0", main)  # an old Tally save comes back on level 0


CELLAR = -1
DOWN, DOWN_TO = (1, 13), (2, 1)  # the stairs in the Archive's south-west corner, and where they land
UP, UP_TO = (1, 1), (2, 13)  # the stairs back up, and where they land


def built_world():
    return World(Path(tempfile.mkdtemp())).load()


class CellarLoadsTest(unittest.TestCase):
    """The cellar is a map of its own under the Archive, gloomy, with stairs both ways."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.w = World(Path(self.tmp.name))
        self.world = self.w.load()

    def tearDown(self):
        self.tmp.cleanup()

    def test_the_cellar_is_a_separate_map(self):
        cellar = floor_of(self.world, CELLAR)
        self.assertIsNotNone(cellar)
        self.assertEqual(cellar["name"], "The Cellar")
        self.assertNotEqual(cellar["map"], self.world["map"])
        self.assertLess(len(cellar["map"]) * len(cellar["map"][0]), len(self.world["map"]) * len(self.world["map"][0]) // 10)
        self.assertEqual([r["id"] for r in cellar["rooms"]], ["cellar"])
        self.assertEqual([s["id"] for s in cellar["spots"]], ["cellar"])
        # the ground floor's own view keeps none of the cellar's places
        self.assertNotIn("cellar", [s["id"] for s in floor_of(self.world, 0)["spots"]])
        self.assertIsNone(floor_of(self.world, 5))

    def test_the_stairs_link_the_archive_and_the_cellar(self):
        legend = self.world["legend"]
        self.assertEqual(legend[self.world["map"][DOWN[1]][DOWN[0]]], "stairs_down")
        self.assertEqual(self.w.room_at(self.world, *DOWN)["id"], "archive")
        cellar = floor_of(self.world, CELLAR)
        self.assertEqual(legend[cellar["map"][UP[1]][UP[0]]], "stairs_up")
        flights = {(tuple(s["at"]), s["level"]): (tuple(s["to"]), s["to_level"]) for s in self.world["stairs"]}
        self.assertEqual(flights[(DOWN, 0)], (DOWN_TO, CELLAR))
        self.assertEqual(flights[(UP, CELLAR)], (UP_TO, 0))

    def test_the_cellar_is_gloomy(self):
        light = floor_of(self.world, CELLAR)["lighting"]
        row = light["rooms"]["cellar"]
        level = {**light["presets"].get(row.get("preset"), {}), **row}.get("level")
        self.assertLessEqual(level, 0.35)  # gloom: darker than every ground-floor room
        ground = self.world["lighting"]["rooms"]
        self.assertLess(level, min(r["level"] for r in ground.values()))

    def test_the_stairs_are_walkable_and_not_movable(self):
        from obsidian_vault.world import MOVABLE
        for tid in ("stairs_down", "stairs_up"):
            self.assertFalse(self.world["tiles"][tid]["solid"])
            self.assertNotIn(tid, MOVABLE)
        with self.assertRaises(WorldError):
            self.w.clear(*DOWN)


class ReachabilityAcrossLevelsTest(unittest.TestCase):
    """check_map checks every level, reached by the stairs, and the stairs themselves."""

    def setUp(self):
        self.world = built_world()
        self.tiles = self.world["tiles"]

    def problems(self, world):
        return check(world, self.tiles)

    def test_the_built_vault_passes(self):
        self.assertEqual(self.problems(self.world), [])

    def set_cellar(self, rows):
        world = copy.deepcopy(self.world)
        world["levels"][0]["map"] = rows
        return world

    def test_a_cut_off_corner_of_the_cellar_is_found(self):
        rows = list(floor_of(self.world, CELLAR)["map"])
        rows[3] = "#..b....R#..#"  # a wall across ...
        rows[2] = "#........#..#"
        rows[1] = "#<.....,.#.%#"
        rows[4] = "#......,.#..#"
        rows[5] = "#i.......#.i#"
        found = self.problems(self.set_cellar(rows))
        self.assertTrue(any(p.startswith("The Cellar: (10,") and "cannot be reached from the stairs" in p for p in found), found)

    def test_a_cellar_without_stairs_down_to_it_is_unreachable(self):
        world = copy.deepcopy(self.world)
        world["stairs"] = [s for s in world["stairs"] if s["level"] != 0]
        rows = list(world["map"])
        rows[DOWN[1]] = rows[DOWN[1]][:DOWN[0]] + "." + rows[DOWN[1]][DOWN[0] + 1:]
        world["map"] = rows
        found = self.problems(world)
        self.assertIn("The Cellar: no stairs that can be reached lead to it", found)
        self.assertTrue(any("have no way back" in p for p in found), found)

    def test_stairs_that_lead_nowhere_or_land_on_furniture(self):
        world = copy.deepcopy(self.world)
        world["stairs"] = [s for s in world["stairs"] if s["level"] != CELLAR]
        found = self.problems(world)
        self.assertIn("the stairs at (1,1) on level -1 lead nowhere", found)
        self.assertIn("stairs from level 0 to level -1 have no way back", found)
        world = copy.deepcopy(self.world)
        world["stairs"][0]["to"] = [8, 3]  # the cellar table
        found = self.problems(world)
        self.assertTrue(any("land on (8,3) on level -1, which is not clear floor" in p for p in found), found)

    def test_a_cellar_place_is_checked_on_the_cellar_map(self):
        world = copy.deepcopy(self.world)
        # (6,2), the cellar place, is a Library shelf on the ground floor
        self.assertTrue(self.tiles[self.world["legend"][self.world["map"][2][6]]]["solid"])
        self.assertEqual(self.problems(world), [])  # so the cellar place must not be checked on that map
        next(s for s in world["spots"] if s["id"] == "cellar")["at"] = [8, 3]  # on the cellar table
        self.assertTrue(any("spot 'cellar' at (8,3) cannot be reached" in p for p in self.problems(world)))

    def test_the_command_line_check_passes(self):
        self.assertEqual(check_map_main(), 0)


class MapToolsPerLevelTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name)
        self.w = World(self.state)

    def tearDown(self):
        self.tmp.cleanup()

    def test_furniture_in_the_cellar_is_kept_per_level(self):
        self.w.place("candle", 5, 2, level=CELLAR)
        saved = json.loads((self.state / "world.json").read_text(encoding="utf-8"))
        self.assertEqual(saved["tiles"], {"5,2,-1": "i"})  # ground-floor keys stay "x,y"
        world = self.w.load()
        self.assertEqual(world["legend"][floor_of(world, CELLAR)["map"][2][5]], "candle")
        self.assertNotEqual(world["legend"][world["map"][2][5]], "candle")  # the ground floor is untouched
        self.w.clear(5, 2, level=CELLAR)
        self.assertEqual(self.w.load()["legend"][floor_of(self.w.load(), CELLAR)["map"][2][5]], "floor")

    def test_a_change_that_would_cut_off_the_cellar_is_refused(self):
        with self.assertRaises(WorldError) as e:
            self.w.place("table", *DOWN_TO, level=CELLAR)  # where the stairs land
        self.assertIn("stairs come out", str(e.exception))
        for x, y in [(2, 2), (1, 2), (3, 1)]:
            try:
                self.w.place("table", x, y, level=CELLAR)
            except WorldError as err:
                self.assertIn("would break the map", str(err))
                break
        else:
            self.fail("boxing in the stairs should have been refused")

    def test_a_place_in_the_cellar_and_going_there(self):
        self.w.name_place("nook", "in the cellar's corner", 10, 4, level=CELLAR)
        world = self.w.load()
        nook = next(s for s in world["spots"] if s["id"] == "nook")
        self.assertEqual((nook["level"], nook["room"]), (CELLAR, "cellar"))
        self.w.set_intent("go", "nook", "a quiet corner")
        intent = json.loads((self.state / "intent.json").read_text(encoding="utf-8"))
        self.assertEqual((intent["at"], intent["level"]), ([10, 4], CELLAR))
        with self.assertRaises(WorldError):
            self.w.name_place("stairs", "on the stairs", *UP, level=CELLAR)

    def test_the_map_text_shows_one_level(self):
        text = self.w.map_text(level=CELLAR)
        self.assertTrue(text.startswith("Level -1, The Cellar"))
        self.assertIn("Stairs: (1,1) to level 0, coming out at (2,13)", text)
        self.assertIn("cellar (6,2)", text)
        self.assertEqual(self.w.map_text("cellar").splitlines()[0], "Level -1, The Cellar")
        ground = self.w.map_text()
        self.assertIn("the ground floor", ground.splitlines()[0])
        self.assertIn("Other levels (pass level to see one): -1 (The Cellar)", ground)
        self.assertNotIn("cellar (6,2)", ground)
        with self.assertRaises(WorldError):
            self.w.map_text(level=3)


class TallySaveOnLevelsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name)
        self.w = World(self.state)

    def tearDown(self):
        self.tmp.cleanup()

    def test_tally_in_the_cellar_is_saved_and_restored(self):
        self.w.save_tally({"x": 6, "y": 2, "level": CELLAR, "doing": {"kind": "go"},
                           "goal": {"at": [6, 2], "level": CELLAR, "name": "down in the cellar"}})
        back = self.w.tally()
        self.assertEqual((back["x"], back["y"], back["level"], back["goal"]["level"]), (6, 2, CELLAR, CELLAR))

    def test_a_cellar_position_is_checked_against_the_cellar_map(self):
        with self.assertRaises(WorldError):
            self.w.save_tally({"x": 40, "y": 3, "level": CELLAR})  # inside the ground floor, outside the cellar
        with self.assertRaises(WorldError):
            self.w.save_tally({"x": 1, "y": 1, "level": 7})  # no such level

    def test_an_old_goal_and_plan_read_as_level_0(self):
        (self.state / "tally.json").write_text(json.dumps(
            {"x": 26, "y": 3, "doing": {"kind": "go"}, "goal": {"at": [9, 4], "name": "library"},
             "plan": [{"at": [58, 12], "name": "map table"}]}), encoding="utf-8")
        back = self.w.tally()
        self.assertEqual((back["goal"]["level"], back["plan"][0]["level"]), (0, 0))

    def test_a_save_on_a_level_that_is_gone_starts_at_the_desk(self):
        (self.state / "tally.json").write_text(json.dumps({"x": 2, "y": 2, "level": -4}), encoding="utf-8")
        self.assertIsNone(self.w.tally())


class TickOnLevelsTest(unittest.TestCase):
    def test_the_tick_knows_tally_is_in_the_cellar(self):
        from obsidian_vault.tick import build_prompt, parse
        world = built_world()
        prompt = build_prompt(world, {"tally": {"x": 6, "y": 2, "level": CELLAR}, "player": {"x": 26, "y": 13}})
        self.assertIn("You are at (6,2) in The Cellar, down in the cellar, under the Archive.", prompt)
        self.assertIn("on another level (upstairs)", prompt)
        self.assertIn("- cellar: down in the cellar, under the Archive, The Cellar", prompt)
        self.assertEqual(parse('{"go": "cellar"}', world)["level"], CELLAR)
        self.assertEqual(parse('{"go": "pool"}', world)["level"], 0)


# Stair transitions in the browser's own code (web/js/levels.js), in macOS's JavaScript runner.
LEVELS_JS = ROOT / "web" / "js" / "levels.js"


def run_levels_js(body: str):
    src = LEVELS_JS.read_text(encoding="utf-8")
    src = re.sub(r"^export ", "", src, flags=re.M)
    stairs = json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))["stairs"]
    script = f"const STAIRS = {json.dumps(stairs)};\n{src}\n{body}"
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
        f.write(script)
    try:
        done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=60)
    finally:
        Path(f.name).unlink()
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


@unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
class StairTransitionsTest(unittest.TestCase):
    def test_down_and_back_up(self):
        out = run_levels_js(r"""
const e = { x: 1, y: 13, rx: 1.4, ry: 12.6, level: 0, pose: { how: "sit" } };
const r = [];
const down = stairAt(STAIRS, e.x, e.y, e.level);
r.push(land(e, down), { x: e.x, y: e.y, rx: e.rx, ry: e.ry, level: e.level, pose: e.pose });
r.push(stairAt(STAIRS, 2, 1, -1) || null);          // the landing is not itself a flight
r.push(stairAt(STAIRS, 1, 1, 0) || null);           // (1,1) on the ground floor is plain Library floor
const up = stairAt(STAIRS, 1, 1, -1);
r.push(land(e, up), { x: e.x, y: e.y, level: e.level });
r.push(stairsToward(STAIRS, 0, -1).map((s) => s.at), stairsToward(STAIRS, -1, 0).map((s) => s.at), stairsToward(STAIRS, 0, 3));
JSON.stringify(r);
""")
        self.assertEqual(out[0], "down")
        self.assertEqual(out[1], {"x": 2, "y": 1, "rx": 2, "ry": 1, "level": -1, "pose": None})
        self.assertIsNone(out[2])
        self.assertIsNone(out[3])
        self.assertEqual(out[4], "up")
        self.assertEqual(out[5], {"x": 2, "y": 13, "level": 0})
        self.assertEqual(out[6:], [[[1, 13]], [[1, 1]], []])

    def test_main_and_iso_still_parse(self):
        """main.js and iso.js as plain scripts (imports dropped), parsed but not run: catches a syntax slip."""
        for name in ("main.js", "iso.js"):
            src = (ROOT / "web" / "js" / name).read_text(encoding="utf-8")
            src = re.sub(r"^export ", "", re.sub(r"^import .*$", "", src, flags=re.M), flags=re.M)
            out = run_levels_js(f"new Function({json.dumps(src)}); JSON.stringify('parsed');")
            self.assertEqual(out, "parsed", name)

    def test_main_takes_the_stairs_for_the_owner_and_tally(self):
        main = (ROOT / "web" / "js" / "main.js").read_text(encoding="utf-8")
        mv = main[main.index("function move("):main.index("async function atTheDoor(")]
        self.assertIn("if (flight) return takeStairs(state.player, flight);", mv)
        st = main[main.index("function stepTally("):main.index("function tallyTick(")]
        self.assertIn("t.viaStairs && stairAt(nx, ny, lv)", st)  # Tally takes stairs only on a route that needs them
        den = main[main.index("const groundTile"):main.index("state.denizens.restore(")]
        self.assertIn("createDenizens(groundWorld", den)  # Vellum, the imp and Brass stay on the ground floor
        self.assertIn("tileAt: groundTile", den)


if __name__ == "__main__":
    unittest.main()
