"""Drop-in sprites (docs/tile-spec.md): the server's listing of web/assets/ and the browser loader
(web/js/sprites.js) with its fallback to the current art.

The JavaScript runs in macOS's own JavaScript runner (osascript), as in test_view.py; elsewhere
those tests are skipped.
"""

import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.assets import list_assets

ROOT = Path(__file__).resolve().parents[1]
JS = ROOT / "web" / "js"


def plain(name: str) -> str:
    src = (JS / name).read_text(encoding="utf-8")
    src = re.sub(r"^import .*$", "", src, flags=re.M)
    return re.sub(r"^export ", "", src, flags=re.M)


def run_js(body: str):
    src = "\n".join(plain(n) for n in ("view.js", "palette.js", "sprites.js"))
    src += "\nconst frameOf = () => null, preload = () => {};\n" + plain("iso.js") + "\n"
    # a fake image: loads (with a size) unless its path has "bad" in it
    src += """
const requested = [], warnings = [];
function fakeImage() {
  const img = { complete: false, naturalWidth: 0 };
  Object.defineProperty(img, "src", { set(v) {
    requested.push(v); this._src = v;
    if (v.includes("bad")) { this.complete = true; this.onerror(); }
    else { this.complete = true; this.naturalWidth = 64; this.naturalHeight = 88; this.onload(); }
  }, get() { return this._src; } });
  return img;
}
const warn = (m) => warnings.push(m);
"""
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
        f.write(src + body)
    try:
        done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=60)
    finally:
        Path(f.name).unlink()
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


class ListAssetsTest(unittest.TestCase):
    def test_lists_only_names_that_follow_the_convention(self):
        with tempfile.TemporaryDirectory() as d:
            for name in ("wall.png", "shelf.png", "Wall.PNG", "notes.txt", "my wall.png"):
                (Path(d) / name).write_bytes(b"x")
            (Path(d) / "sub.png").mkdir()
            self.assertEqual(list_assets(Path(d)), ["shelf.png", "wall.png"])

    def test_missing_folder_is_an_empty_list(self):
        self.assertEqual(list_assets(Path(tempfile.gettempdir()) / "no-such-assets-folder-xyz"), [])

    def test_folder_is_in_the_repo(self):
        self.assertTrue((ROOT / "web" / "assets" / "README.md").is_file())


@unittest.skipUnless(shutil.which("osascript"), "needs macOS osascript")
class LoaderTest(unittest.TestCase):
    TILES = {"wall": {"iso": {"shape": "block", "h": 56}},
             "shelf": {"iso": {"shape": "box", "sprite": "sprites/bookshelf.png"}},
             "desk": {"iso": {"shape": "box"}}}

    def setUp(self):
        self.tiles = json.dumps(self.TILES)

    def test_plan_names_files_by_tile_id(self):
        out = run_js(f"JSON.stringify(assetPlan({self.tiles}, ['wall.png', 'unknown.png']))")
        self.assertEqual(out, {"wall": "assets/wall.png"})

    def test_found_file_is_drawn_for_its_tile(self):
        out = run_js(f"""
const r = Object.create(IsoRenderer.prototype);
r.tiles = {self.tiles}; r.images = {{}}; r.noAssets = false;
r.tileIds = new Map(Object.entries(r.tiles).map(([id, d]) => [d, id]));
r.assets = new AssetSprites(assetPlan(r.tiles, ["wall.png"]), fakeImage, warn);
JSON.stringify({{ wall: r.spriteFor(r.tiles.wall)?.src || null, desk: r.spriteFor(r.tiles.desk),
  variant: r.variantFor(r.tiles.wall, 3, 4)?.src || null, requested, warnings,
  off: (r.noAssets = true, r.spriteFor(r.tiles.wall)) }})""")
        self.assertEqual(out["wall"], "assets/wall.png")
        self.assertEqual(out["variant"], "assets/wall.png")
        self.assertIsNone(out["desk"])  # no file: the code-drawn placeholder stays
        self.assertIsNone(out["off"])  # the test room's "current art" column
        self.assertEqual(out["requested"], ["assets/wall.png"])
        self.assertEqual(out["warnings"], [])

    def test_missing_file_is_never_requested_and_keeps_the_current_art(self):
        out = run_js(f"""
const a = new AssetSprites(assetPlan({self.tiles}, []), fakeImage, warn);
JSON.stringify({{ wall: a.get("wall"), shelf: a.get("shelf"), requested, warnings }})""")
        self.assertEqual(out, {"wall": None, "shelf": None, "requested": [], "warnings": []})


def variants_of(rows):
    """Every wall cell's variant in a small map ('#' wall, '+' door, '.' floor), as (x, y) -> name."""
    return variants_of_world(rows, {"#": "wall", "+": "door", ".": "floor"})


def variants_of_world(rows, legend):
    out = run_js(f"""
const v = wallVariants({json.dumps(rows)}, {json.dumps(legend)});
JSON.stringify(Object.fromEntries(v))""")
    return {tuple(int(n) for n in k.split(",")): name for k, name in out.items()}


@unittest.skipUnless(shutil.which("osascript"), "needs macOS osascript")
class WallVariantTest(unittest.TestCase):
    def test_a_closed_room(self):
        v = variants_of(["####",
                         "#..#",
                         "####"])
        self.assertEqual(v[(0, 0)], "wall_corner_inner")  # top of the screen
        self.assertEqual(v[(3, 2)], "wall_corner_outer")  # bottom, toward the camera
        self.assertEqual(v[(0, 2)], "wall_corner_left")
        self.assertEqual(v[(3, 0)], "wall_corner_right")
        self.assertEqual(v[(1, 0)], "wall_right")  # runs along x
        self.assertEqual(v[(0, 1)], "wall_left")  # runs along y

    def test_doors_make_jambs_not_ends(self):
        v = variants_of(["#+##",
                         "#..#",
                         "+..#",
                         "#..#",
                         "####"])
        self.assertEqual(v[(2, 0)], "wall_right_door")
        self.assertEqual(v[(0, 1)], "wall_left_door")
        self.assertEqual(v[(0, 3)], "wall_left_door")
        self.assertEqual(v[(0, 0)], "wall_corner_inner")  # a door as one arm: still a corner
        self.assertEqual(v[(3, 1)], "wall_left")

    def test_ends_tees_cross_and_pillar(self):
        v = variants_of(["..#..",
                         "#####",
                         "..#..",
                         ".....",
                         ".#.##"])
        self.assertEqual(v[(2, 1)], "wall_cross")
        self.assertEqual(v[(0, 1)], "wall_end")
        self.assertEqual(v[(2, 0)], "wall_end")
        self.assertEqual(v[(1, 4)], "wall_pillar")
        self.assertEqual(v[(3, 4)], "wall_end")
        v = variants_of(["#####",
                         "..#..",
                         "..#.."])
        self.assertEqual(v[(2, 0)], "wall_tee_sw")  # stem toward S, down-left on screen
        v = variants_of(["#..",
                         "###",
                         "#.."])
        self.assertEqual(v[(0, 1)], "wall_tee_se")  # stem toward E, down-right

    def test_every_variant_name_is_listed_once(self):
        names = run_js("JSON.stringify(WALL_VARIANTS)")
        self.assertEqual(len(names), len(set(names)))
        for n in names:
            self.assertRegex(n, r"^wall_[a-z_]+$")

    def test_every_wall_in_the_shipped_maps_is_classified(self):
        world = json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))
        names = set(run_js("JSON.stringify(WALL_VARIANTS)"))
        maps = [world["map"]] + [lv["map"] for lv in world.get("levels", [])]
        for rows in maps:
            out = run_js(f"""
const v = wallVariants({json.dumps(rows)}, {json.dumps(world["legend"])});
const n = {{}}; for (const k of v.values()) n[k] = (n[k] || 0) + 1;
JSON.stringify(n)""")
            self.assertTrue(set(out) <= names, out)
            self.assertEqual(sum(out.values()), sum(r.count("#") for r in rows))


@unittest.skipUnless(shutil.which("osascript"), "needs macOS osascript")
class WallFallbackTest(unittest.TestCase):
    TILES = {"wall": {"iso": {"shape": "block", "h": 56}}, "door": {"iso": {"shape": "door"}},
             "floor": {"iso": {"shape": "floor"}}}

    def renderer(self, files, extra=""):
        return f"""
const r = Object.create(IsoRenderer.prototype);
r.tiles = {json.dumps(self.TILES)}; r.images = {{}}; r.noAssets = false;
r.tileIds = new Map(Object.entries(r.tiles).map(([id, d]) => [d, id]));
r.assets = new AssetSprites(assetPlan(r.tiles, {json.dumps(files)}), fakeImage, warn);
{extra}"""

    def pick(self, files, variant):
        """The file a wall of this variant draws with these files in web/assets/ (None: the drawn wall)."""
        return run_js(self.renderer(files, f"r.forceWall = {json.dumps(variant)};")
                      + "JSON.stringify(r.wallAssetAt(0, 0)?.src || null)")

    def test_chain(self):
        self.assertEqual(run_js('JSON.stringify(wallChain("wall_left_door"))'), ["wall_left_door", "wall_left", "wall"])
        self.assertEqual(run_js('JSON.stringify(wallChain("wall_corner_outer"))'), ["wall_corner_outer", "wall"])

    def test_own_file_wins(self):
        self.assertEqual(self.pick(["wall.png", "wall_left.png"], "wall_left"), "assets/wall_left.png")

    def test_jamb_falls_back_to_its_run_then_wall(self):
        self.assertEqual(self.pick(["wall.png", "wall_left.png"], "wall_left_door"), "assets/wall_left.png")
        self.assertEqual(self.pick(["wall.png"], "wall_left_door"), "assets/wall.png")

    def test_missing_variant_falls_back_to_wall_then_drawn(self):
        self.assertEqual(self.pick(["wall.png", "wall_right.png"], "wall_corner_inner"), "assets/wall.png")
        self.assertIsNone(self.pick(["wall_right.png"], "wall_corner_inner"))

    def test_bad_variant_file_falls_back(self):
        out = run_js(self.renderer([], 'r.assets = new AssetSprites({ wall_left: "assets/bad_wall_left.png", '
                                       'wall: "assets/wall.png" }, fakeImage, warn); r.forceWall = "wall_left";')
                     + "JSON.stringify({ got: r.wallAssetAt(0, 0)?.src, warnings: warnings.length })")
        self.assertEqual(out, {"got": "assets/wall.png", "warnings": 1})

    def test_map_position_picks_the_variant(self):
        out = run_js(self.renderer(["wall_left.png", "wall_corner_inner.png"],
                                   'r.world = { map: ["###", "#.#", "###"], legend: { "#": "wall", ".": "floor" } };')
                     + "JSON.stringify([r.wallAssetAt(0, 0)?.src, r.wallAssetAt(0, 1)?.src, r.wallAssetAt(1, 0)?.src || null,"
                       " (r.noAssets = true, r.wallAssetAt(0, 1))])")
        self.assertEqual(out, ["assets/wall_corner_inner.png", "assets/wall_left.png", None, None])

    def test_bad_file_falls_back_with_one_warning(self):
        out = run_js(f"""
const a = new AssetSprites({{ wall: "assets/bad_wall.png" }}, fakeImage, warn);
a.fail("wall", "assets/bad_wall.png", "again");
JSON.stringify({{ wall: a.get("wall"), ids: a.ids(), warnings }})""")
        self.assertIsNone(out["wall"])
        self.assertEqual(out["ids"], [])
        self.assertEqual(len(out["warnings"]), 1)
        self.assertIn("keeps its current art", out["warnings"][0])

    def test_test_room_and_main_parse(self):
        # parsed, not run (they need a DOM): a syntax error fails here instead of in the browser
        for name in ("testroom.js", "main.js"):
            src = json.dumps("async function _unused() {\n" + plain(name) + "\n}")
            self.assertEqual(run_js(f"new Function({src}); JSON.stringify('ok')"), "ok", name)

    def test_sample_lights_are_dark_bright_and_warm_by_fire(self):
        out = run_js("""
const r = Object.create(IsoRenderer.prototype);
r.world = { lighting: { presets: { gloom: { level: 0.3 }, bright: { level: 1.9, warm: 0.3 } } } };
r.lights = [{ x: 5, y: 5, radius: 4, strength: 1, flicker: true, rgb: [255, 122, 36] }];
JSON.stringify(r.sampleLights().map(([name, l]) => [name, l.reduce((s, v) => s + v, 0), l[0] - l[2]]))""")
        (dark, d_sum, _), (bright, b_sum, _), (fire, f_sum, f_warm) = out
        self.assertLess(d_sum, b_sum)
        self.assertGreater(f_sum, d_sum)
        self.assertGreater(f_warm, 0)  # firelight is warm: more red than blue


if __name__ == "__main__":
    unittest.main()
