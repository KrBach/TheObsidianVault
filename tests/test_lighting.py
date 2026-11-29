"""Lighting: a base light per room (world.lighting in world/vault.json) and light that follows furniture.

The renderer (web/js/iso.js) draws the light. The table and the furniture it reads come from the server,
so they are tested here. Where macOS's JavaScript runner (osascript) is present, the renderer's own
light functions are also run against the served world.
"""

import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.world import World

ROOT = Path(__file__).resolve().parent.parent
ISO_JS = ROOT / "web" / "js" / "iso.js"
CANDLE = (30, 12)  # open floor in the Entrance Hall (also used by test_world)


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

    def test_the_browser_rebuilds_its_lights_when_the_map_changes(self):
        main = (ROOT / "web" / "js" / "main.js").read_text(encoding="utf-8")
        body = main[main.index("async function reloadWorld"):]
        body = body[:body.index("\n}\n")]
        self.assertIn("w.map = fresh.map", body)
        self.assertIn("r.lights = r.findLights()", body)
        iso = ISO_JS.read_text(encoding="utf-8")
        self.assertRegex(iso, r"findLights\(\) \{\s*const \{ map, legend \} = this\.world;")

    @unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
    def test_the_renderer_lights_a_placed_candle(self):
        """Run iso.js's own light code: the tile under a new candle gets brighter, a far tile does not."""
        before = self.w.load()
        self.w.place("candle", *CANDLE)
        after = self.w.load()
        out = run_renderer(before, after, CANDLE)
        x, y = CANDLE
        self.assertGreater(out["after"]["near"][0], out["before"]["near"][0] + 0.2)
        self.assertAlmostEqual(out["after"]["far"][0], out["before"]["far"][0], places=6)
        # the room's base light: the Scriptorium is brighter than the Archive, before any flame
        self.assertGreater(out["base"]["scriptorium"], out["base"]["archive"])
        # characters never go below the floor, even in the dark
        self.assertTrue(all(v >= 0.45 for v in out["creature"]))


def run_renderer(before, after, at):
    """Load iso.js in osascript (no browser), point a renderer at each world and read back light values."""
    # iso.js imports anim.js (stubbed here) and view.js (its geometry, inlined ahead of it)
    view = re.sub(r"^export ", "", (ISO_JS.parent / "view.js").read_text(encoding="utf-8"), flags=re.M)
    src = ISO_JS.read_text(encoding="utf-8")
    src = re.sub(r"^import .*$", "", src, flags=re.M)
    src = view + "\nconst frameOf = () => null, preload = () => {};\n" + re.sub(r"^export ", "", src, flags=re.M)
    x, y = at
    script = src + f"""
const worlds = {{ before: {json.dumps(before)}, after: {json.dumps(after)} }};
const res = {{}};
for (const k of ["before", "after"]) {{
  const r = Object.create(IsoRenderer.prototype);
  r.world = worlds[k]; r.tiles = worlds[k].tiles; r.creatures = worlds[k].creatures;
  r.lights = r.findLights(); r.creatureLight = [0, 0, 0];
  r.flickerLights(0.5);
  const base = r.ambientGrid(worlds[k]);
  res[k] = {{ near: Array.from(r.lightAt({x}, {y}, 0.5, [], [0, 0, 0], base[{y}][{x}])),
             far: Array.from(r.lightAt(2, 12, 0.5, [], [0, 0, 0], base[12][2])) }};
  if (k === "before") {{
    const room = (id) => {{ const q = worlds[k].rooms.find((m) => m.id === id).rect; return base[q[1] + 2][q[0] + 2][0]; }};
    res.base = {{ scriptorium: room("scriptorium"), archive: room("archive") }};
    res.creature = Array.from(r.creatureLightFrom([0, 0, 0]));
  }}
}}
JSON.stringify(res);
"""
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
        f.write(script)
    try:
        done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=60)
    finally:
        Path(f.name).unlink()
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


if __name__ == "__main__":
    unittest.main()
