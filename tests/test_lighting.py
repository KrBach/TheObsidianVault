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
PALETTE_JS = ROOT / "web" / "js" / "palette.js"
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

    def test_flames_flicker_about_once_a_second(self):
        # flickerLights multiplies two sines; the product's fastest swing is at the sum of their
        # rates. Kept near 1 Hz (it was ~2.3 Hz), and two unequal rates keep it irregular.
        # the formula is lightNow's "flicker" kind (web/js/palette.js), which flickerLights uses
        src = (ROOT / "web" / "js" / "palette.js").read_text(encoding="utf-8")
        body = src[src.index('if (kind === "flicker")'):]
        body = body[:body.index("\n")]
        rates = [float(r) for r in re.findall(r"Math\.sin\(t \* ([\d.]+)", body)]
        self.assertEqual(len(rates), 2, body)
        self.assertNotEqual(rates[0], rates[1])
        hz = sum(rates) / (2 * 3.141592653589793)
        self.assertTrue(0.8 <= hz <= 1.4, hz)

    def test_the_browser_rebuilds_its_lights_when_the_map_changes(self):
        main = (ROOT / "web" / "js" / "main.js").read_text(encoding="utf-8")
        body = main[main.index("async function reloadWorld"):]
        body = body[:body.index("\n}\n")]
        # every level's map comes back (setFloors), and the shown one is drawn again with new lights (showLevel)
        self.assertIn("setFloors(fresh)", body)
        self.assertIn("showLevel(", body)
        show = main[main.index("function showLevel("):]
        show = show[:show.index("\n}\n")]
        self.assertIn("w.map = f.map", show)
        self.assertIn("r.lights = r.findLights()", show)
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


COLOUR_KEYS = ("color", "floor", "stripe", "mantel", "cork", "pillow", "rail", "glow", "eyes", "paw", "tip", "metal", "apron", "skin")


class PaletteTest(unittest.TestCase):
    """Colours in an iso block may name a palette entry (web/js/palette.js) instead of a hex value."""

    def palette_names(self):
        src = PALETTE_JS.read_text(encoding="utf-8")
        body = src[src.index("export const PALETTE = {"):]
        body = body[:body.index("\n};")]
        return set(re.findall(r"^\s+(\w+):", body, flags=re.M))

    def test_every_named_colour_is_in_the_palette(self):
        names = self.palette_names()
        for accent in ("ember", "ink", "brass"):
            self.assertIn(accent, names)
        tiles = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))
        defs = {**tiles["tiles"], **tiles["creatures"]}
        for tid, d in defs.items():
            iso = d.get("iso", {})
            values = [iso.get(k) for k in COLOUR_KEYS] + [iso.get("light", {}).get("color")]
            for v in values:
                if isinstance(v, str) and not v.startswith("#"):
                    self.assertIn(v, names, f"{tid}: '{v}' is not in palette.js")

    def test_creatures_keep_hex_colours(self):
        # portrait.js reads a creature's iso.color and glow directly, so those stay hex
        tiles = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))
        for cid, d in tiles["creatures"].items():
            for k in ("color", "glow"):
                v = d.get("iso", {}).get(k)
                if v:
                    self.assertTrue(v.startswith("#"), f"{cid}.iso.{k}")


class PresetTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.world = World(Path(self.tmp.name) / "state").load()

    def tearDown(self):
        self.tmp.cleanup()

    def test_presets_run_from_bright_to_gloom(self):
        p = self.world["lighting"]["presets"]
        self.assertGreater(p["bright"]["level"], p["lit"]["level"])
        self.assertGreater(p["lit"]["level"], p["dim"]["level"])
        self.assertGreater(p["dim"]["level"], p["gloom"]["level"])
        # a cellar is darker than the dimmest room upstairs
        self.assertLess(p["gloom"]["level"], min(r["level"] for r in self.world["lighting"]["rooms"].values()))

    @unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
    def test_a_room_set_to_gloom_renders_darker(self):
        plain = run_renderer(self.world, self.world, CANDLE)
        gloomy = json.loads(json.dumps(self.world))
        gloomy["lighting"]["rooms"]["archive"] = {"preset": "gloom"}
        dark = run_renderer(gloomy, gloomy, CANDLE)
        self.assertLess(dark["base"]["archive"], plain["base"]["archive"])
        self.assertAlmostEqual(dark["base"]["scriptorium"], plain["base"]["scriptorium"], places=6)


def run_renderer(before, after, at):
    """Load iso.js in osascript (no browser), point a renderer at each world and read back light values."""
    # iso.js imports anim.js (stubbed here) and view.js (its geometry, inlined ahead of it)
    view = re.sub(r"^export ", "", (ISO_JS.parent / "view.js").read_text(encoding="utf-8"), flags=re.M)
    src = ISO_JS.read_text(encoding="utf-8")
    src = re.sub(r"^import .*$", "", src, flags=re.M)  # anim.js is stubbed, view.js and palette.js are inlined
    palette = re.sub(r"^export ", "", PALETTE_JS.read_text(encoding="utf-8"), flags=re.M)
    src = view + "\n" + palette + "\nconst frameOf = () => null, preload = () => {};\n" + re.sub(r"^export ", "", src, flags=re.M)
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
