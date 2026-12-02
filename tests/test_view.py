"""The isometric view's geometry (web/js/view.js): footprint depth sorting and zoom hit-testing.

The JavaScript runs in macOS's own JavaScript runner (osascript), as in test_lighting.py, so no
browser or Node is needed. On other systems these tests are skipped.
"""

import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VIEW_JS = ROOT / "web" / "js" / "view.js"
ISO_JS = ROOT / "web" / "js" / "iso.js"
PALETTE_JS = ROOT / "web" / "js" / "palette.js"


def module(path: Path) -> str:
    """A browser module as a plain script: imports dropped, exports made ordinary declarations."""
    src = path.read_text(encoding="utf-8")
    src = re.sub(r"^import .*$", "", src, flags=re.M)
    return re.sub(r"^export ", "", src, flags=re.M)


def run_js(body: str, with_iso: bool = False):
    src = module(VIEW_JS)
    if with_iso:
        src += "\n" + module(PALETTE_JS) + "\nconst frameOf = () => null, preload = () => {};\n" + module(ISO_JS)
    script = src + "\n" + body
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
        f.write(script)
    try:
        done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=60)
    finally:
        Path(f.name).unlink()
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


# A small room: a three-cell desk (e d e) at y=5, x=5..7, and a couch at (2, 2).
SORT_SCRIPT = r"""
const map = ["##########", "#........#", "#.c......#", "#........#", "#........#",
             "#....ede.#", "#........#", "#........#", "##########"];
const legend = { "#": "wall", ".": "floor", "e": "desk_side", "d": "desk", "c": "couch" };
const fp = { desk: "desk", desk_side: "desk", couch: "couch" };
const groups = footprints(map, legend, (id) => fp[id] || null);
const g = groups.get("6,5");
const items = [], seen = new Set();
for (let y = 0; y < map.length; y++) for (let x = 0; x < map[y].length; x++) {
  const id = legend[map[y][x]];
  if (id === "floor") continue;
  const grp = groups.get(`${x},${y}`);
  if (grp) { if (seen.has(grp)) continue; seen.add(grp);
    items.push({ name: id === "couch" ? "couch" : "desk", depth: grp.x0 + grp.y0, x: grp.x0, group: true, box: grp }); }
  else items.push({ name: `${id}@${x},${y}`, depth: x + y, x, box: cellBox(x, y) });
}
const fig = (name, x, y) => ({ name, depth: x + y + 0.5, x, figure: true, box: cellBox(x, y) });
const behindEnd = fig("behind", 7, 4), frontEnd = fig("front", 5, 6), sitter = fig("sitter", 2, 2);
const order = depthOrder([...items, behindEnd, frontEnd, sitter]).map((i) => i.name);
// the old way: every cell on its own, by x + y (the desk sprite sits on the middle cell, 6,5)
const old = [{ name: "desk", depth: 11, x: 6 }, { name: "behind", depth: 11.5, x: 7 }, { name: "front", depth: 11.5, x: 5 }]
  .sort((a, b) => a.depth - b.depth || a.x - b.x).map((i) => i.name);
const walls = order.filter((n) => n.startsWith("wall@"));
const wallsByDepth = items.filter((i) => i.name.startsWith("wall@")).sort((a, b) => a.depth - b.depth || a.x - b.x).map((i) => i.name);
JSON.stringify({
  box: [g.x0, g.y0, g.x1, g.y1], cells: g.cells.length, same: groups.get("5,5") === g && groups.get("7,5") === g,
  floorGrouped: groups.has("1,1"), couch: groups.get("2,2").cells.length,
  order, old, wallsKeptOrder: JSON.stringify(walls) === JSON.stringify(wallsByDepth),
});
"""


@unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
class FootprintSortTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.out = run_js(SORT_SCRIPT)

    def test_touching_cells_of_one_footprint_are_one_box(self):
        self.assertEqual(self.out["box"], [5, 5, 8, 6])
        self.assertEqual(self.out["cells"], 3)
        self.assertTrue(self.out["same"])
        self.assertFalse(self.out["floorGrouped"])  # no footprint: left as 1x1
        self.assertEqual(self.out["couch"], 1)

    def test_a_figure_behind_one_end_is_drawn_before_the_whole_desk(self):
        order = self.out["order"]
        self.assertLess(order.index("behind"), order.index("desk"))
        # sorting by the desk's one sprite cell drew it after the desk, on top of it
        self.assertGreater(self.out["old"].index("behind"), self.out["old"].index("desk"))

    def test_a_figure_in_front_of_the_other_end_is_drawn_after_it(self):
        order = self.out["order"]
        self.assertGreater(order.index("front"), order.index("desk"))

    def test_someone_sitting_on_furniture_is_drawn_on_top_of_it(self):
        order = self.out["order"]
        self.assertGreater(order.index("sitter"), order.index("couch"))

    def test_single_tiles_keep_their_order(self):
        self.assertTrue(self.out["wallsKeptOrder"])


@unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
class RealVaultFootprintTest(unittest.TestCase):
    def test_the_vaults_furniture_groups_as_built(self):
        world = json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))
        world.update(json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8")))
        out = run_js(f"""
const w = {json.dumps(world)};
const r = Object.create(IsoRenderer.prototype);
r.world = w; r.tiles = w.tiles; r.creatures = w.creatures;
const items = r.standingOrder(w.map, w.legend);
const groups = items.filter((i) => i.group);
const size = (ch) => groups.filter((g) => w.map[g.box.y0][g.box.x0] === ch || g.cells.some(([x, y]) => w.map[y][x] === ch))
  .map((g) => g.cells.length);
JSON.stringify({{ map: size("M"), desk: size("d"), fire: size("F"),
  cells: items.reduce((n, i) => n + i.cells.length, 0),
  standing: w.map.reduce((n, row) => n + [...row].filter((ch) => !FLAT.has((w.tiles[w.legend[ch]]?.iso || {{ shape: "floor" }}).shape)).length, 0),
  again: r.standingOrder(w.map, w.legend) === items }});
""", with_iso=True)
        self.assertEqual(out["map"], [15])  # the great map table, 5 x 3, is one object
        self.assertEqual(out["desk"], [3])  # Tally's desk with both its ends
        self.assertEqual(out["fire"], [3])  # the fireplace and its two cheeks
        self.assertEqual(out["cells"], out["standing"])  # every standing cell is drawn, once
        self.assertTrue(out["again"])  # worked out once per map, not every frame


ZOOM_SCRIPT = r"""
const res = { misses: [], defaults: {}, clamp: [], step: [] };
const cams = [[0, 0], [37.3, -11.8], [1234.56, 409.2]];
for (const z of ZOOMS) for (const cam of cams) for (const dpr of [1, 2]) {
  const origin = originFor(1600, 900, cam, z, dpr);
  for (let x = -3; x < 40; x += 3) for (let y = -2; y < 16; y += 2) {
    const [wx, wy] = toScreen(x, y);
    // the centre and points just inside each corner of the diamond
    for (const [dx, dy] of [[0, 0], [TW / 2 - 3, 0], [-(TW / 2 - 3), 0], [0, TH / 2 - 2], [0, -(TH / 2 - 2)], [10, 5]]) {
      const mx = origin[0] + (wx + dx) * z, my = origin[1] + (wy + dy) * z;
      const c = pickCell(mx, my, origin, z);
      if (c.x !== x || c.y !== y) res.misses.push([z, cam, dpr, x, y, dx, dy, c]);
    }
  }
  const o = originFor(1600, 900, cam, z, dpr);
  if (Math.abs(o[0] * dpr - Math.round(o[0] * dpr)) > 1e-9 || Math.abs(o[1] * dpr - Math.round(o[1] * dpr)) > 1e-9) res.misses.push(["origin not on a device pixel", z, cam, dpr]);
}
for (const [w, h] of [[800, 500], [1280, 720], [1920, 1080], [2560, 1440], [3840, 2160], [7680, 4320]]) res.defaults[`${w}x${h}`] = defaultZoom(w, h);
for (const v of [0, 1, 1.4, 2.6, 99, -3, NaN, "3", null]) res.clamp.push(clampZoom(v));
res.step = [stepZoom(1, 1), stepZoom(4, 1), stepZoom(1, -1), stepZoom(3, -1), stepZoom(2, 0)];
JSON.stringify(res);
"""


@unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
class ZoomTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.out = run_js(ZOOM_SCRIPT)

    def test_clicks_pick_the_right_cell_at_every_zoom(self):
        self.assertEqual(self.out["misses"], [])

    def test_the_default_suits_the_window(self):
        d = self.out["defaults"]
        self.assertEqual(d["800x500"], 1)
        self.assertEqual(d["1280x720"], 1)
        self.assertEqual(d["1920x1080"], 2)
        self.assertEqual(d["3840x2160"], 4)
        self.assertEqual(d["7680x4320"], 4)  # never past the largest step

    def test_zoom_is_whole_steps_only(self):
        self.assertEqual(self.out["clamp"], [1, 1, 1, 3, 4, 1, 1, 3, 1])
        self.assertEqual(self.out["step"], [2, 4, 1, 2, 2])


class ZoomWiringTest(unittest.TestCase):
    def test_the_wheel_and_keys_step_whole_zooms_and_remember_them(self):
        main = (ROOT / "web" / "js" / "main.js").read_text(encoding="utf-8")
        self.assertNotIn("r.zoom * (ev.deltaY", main)  # the old smooth, fractional zoom
        self.assertIn('localStorage.setItem("vault-zoom"', main)
        self.assertIn("zoomBy(1)", main)
        self.assertIn("zoomBy(-1)", main)
        iso = ISO_JS.read_text(encoding="utf-8")
        self.assertIn("imageSmoothingEnabled = false", iso)
        self.assertIn("pickCell(mx, my, this.origin, this.zoom)", iso)


if __name__ == "__main__":
    unittest.main()


RUN_SCRIPT = r"""
const run = { x0: 2, y0: 4, x1: 8, y1: 5 };
const items = [
  { name: "shelves", depth: 6, x: 2, group: true, box: run },
  { name: "orb", depth: 10, x: 7, box: cellBox(7, 3) },
  { name: "candle", depth: 8, x: 3, box: cellBox(3, 5) },
  { name: "chair", depth: 2, x: 1, box: cellBox(1, 1) },
];
JSON.stringify(depthOrder(items).map((i) => i.name));
"""


@unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
class LongRunTest(unittest.TestCase):
    def test_a_long_run_goes_between_things_at_its_two_ends(self):
        # A run of shelves with an orb behind its far end and a candle in front of its near end: the
        # run comes after the orb and before the candle (OWNER's screenshot of the Archive, 1 Dec).
        order = run_js(RUN_SCRIPT)
        self.assertLess(order.index("orb"), order.index("shelves"))
        self.assertLess(order.index("shelves"), order.index("candle"))
        self.assertEqual(order[0], "chair")

