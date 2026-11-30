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
    else if (v.includes("small")) { this.complete = true; this.naturalWidth = 32; this.naturalHeight = 32; this.onload(); }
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
        (dark, d_sum, _), (bright, b_sum, _), (fire, f_sum, f_warm), (bfire, bf_sum, _) = out
        self.assertEqual([dark, bright, fire, bfire], ["dark", "bright", "dark, by a fire", "bright, by a fire"])
        self.assertLess(d_sum, b_sum)
        self.assertGreater(f_sum, d_sum)
        self.assertGreater(f_warm, 0)  # firelight is warm: more red than blue
        self.assertGreater(bf_sum, b_sum)


def glow_renderer(files: str) -> str:
    """JS: a renderer with drop-in sprites and masks from a fake listing, and a ctx that records draws."""
    return f"""
const r = Object.create(IsoRenderer.prototype);
r.tiles = {{ candle: {{ iso: {{ shape: "flame" }} }}, wall: {{ iso: {{ shape: "block" }} }} }};
r.images = {{}}; r.noAssets = false; r.noGlow = false;
r.tileIds = new Map(Object.entries(r.tiles).map(([id, d]) => [d, id]));
const files = {files};
r.assets = new AssetSprites(assetPlan(r.tiles, files), fakeImage, warn, glowPlan(r.tiles, files));
const drawn = [];
r.ctx = {{ drawImage: (img) => drawn.push(typeof img === "string" ? img : img.src), set globalAlpha(v) {{}} }};
r.shade = () => "lit";
r.selfLit = (img, mask) => "unlit:" + mask.src;
const draw = (id) => {{ drawn.length = 0; r.drawSprite(r.assets.get(id), {{}}, 0, 0, [32, 72], 1, [0.1, 0.1, 0.2]); return [...drawn]; }};
"""


@unittest.skipUnless(shutil.which("osascript"), "needs macOS osascript")
class GlowMaskTest(unittest.TestCase):
    def test_mask_found_draws_the_masked_part_unlit_over_the_lit_sprite(self):
        out = run_js(glow_renderer('["candle.png", "candle_glow.png", "wall.png"]') + """
const withGlow = draw("candle");
r.noGlow = true; const noGlow = draw("candle"); r.noGlow = false;
JSON.stringify({ plan: glowPlan(r.tiles, files), withGlow, noGlow, wall: draw("wall"), requested, warnings })""")
        self.assertEqual(out["plan"], {"candle": "assets/candle_glow.png"})
        self.assertEqual(out["withGlow"], ["lit", "unlit:assets/candle_glow.png"])
        self.assertEqual(out["noGlow"], ["lit"])  # the test room's "file, no glow" column
        self.assertEqual(out["wall"], ["lit"])  # no mask: lit as before
        self.assertEqual(sorted(out["requested"]), ["assets/candle.png", "assets/candle_glow.png", "assets/wall.png"])
        self.assertEqual(out["warnings"], [])

    def test_missing_mask_is_never_requested(self):
        out = run_js(glow_renderer('["candle.png"]') + """
JSON.stringify({ candle: draw("candle"), glow: r.assets.glow("candle"), requested, warnings })""")
        self.assertEqual(out["candle"], ["lit"])
        self.assertIsNone(out["glow"])
        self.assertEqual(out["requested"], ["assets/candle.png"])
        self.assertEqual(out["warnings"], [])

    def test_mask_without_its_sprite_is_ignored(self):
        out = run_js(glow_renderer('["candle_glow.png"]') + "JSON.stringify({ plan: glowPlan(r.tiles, files), requested })")
        self.assertEqual(out, {"plan": {}, "requested": []})

    def test_bad_mask_falls_back_with_one_warning(self):
        out = run_js(f"""
const tiles = {{ candle: {{}} }};
const a = new AssetSprites({{ candle: "assets/candle.png" }}, fakeImage, warn, {{ candle: "assets/bad_candle_glow.png" }});
a.failGlow("candle", "assets/bad_candle_glow.png", "again");
JSON.stringify({{ sprite: a.get("candle")?.src || null, glow: a.glow("candle"), warnings }})""")
        self.assertEqual(out["sprite"], "assets/candle.png")  # the sprite itself still shows, lit
        self.assertIsNone(out["glow"])
        self.assertEqual(len(out["warnings"]), 1)
        self.assertIn("is lit as usual", out["warnings"][0])

    def test_mask_of_the_wrong_size_falls_back_with_one_warning(self):
        out = run_js("""
const a = new AssetSprites({ candle: "assets/candle.png" }, fakeImage, warn, { candle: "assets/small_glow.png" });
const first = a.glow("candle"), second = a.glow("candle");
JSON.stringify({ first, second, warnings })""")
        self.assertIsNone(out["first"])
        self.assertIsNone(out["second"])
        self.assertEqual(len(out["warnings"]), 1)
        self.assertIn("not the sprite's 64x88", out["warnings"][0])

    def test_server_lists_masks(self):
        with tempfile.TemporaryDirectory() as d:
            for name in ("candle.png", "candle_glow.png"):
                (Path(d) / name).write_bytes(b"x")
            self.assertEqual(list_assets(Path(d)), ["candle.png", "candle_glow.png"])


@unittest.skipUnless(shutil.which("osascript"), "needs macOS osascript")
class BrightPresetTest(unittest.TestCase):
    """What a sprite shows under the world's presets: the factor its drawn colour is multiplied by."""

    @classmethod
    def setUpClass(cls):
        from obsidian_vault.world import World
        with tempfile.TemporaryDirectory() as d:
            lighting = World(Path(d) / "state").load()["lighting"]
        presets = lighting["presets"]
        cls.f = run_js(f"""
const p = {json.dumps(presets)}, rooms = {json.dumps(lighting["rooms"])};
const raw = (row) => Math.max(...baseLight(roomLight(row, p)).map((v) => v * SPRITE_GAIN));
const base = {{}};
for (const k of Object.keys(p)) base["preset " + k] = raw({{ preset: k }});
for (const [k, row] of Object.entries(rooms)) base["room " + k] = raw(row);
const r = Object.create(IsoRenderer.prototype);
r.world = {{ lighting: {{ presets: p }} }};
r.lights = [{{ x: 5, y: 5, radius: 4, strength: 1.2, flicker: true, rgb: [255, 122, 36] }}];
const out = {{}};
for (const k of Object.keys(p)) out[k] = spriteFactor(baseLight(roomLight({{ preset: k }}, p)));
for (const [name, l] of r.sampleLights()) out["sample " + name] = spriteFactor(l);
out.near = spriteFactor(baseLight(roomLight({{ preset: "bright" }}, p)).map((v) => v + 5));
out.cap = SPRITE_CAP;
out.base = base;
JSON.stringify(out)""")

    def test_no_room_light_alone_lifts_a_sprite_past_its_colour(self):
        # so only flames use the headroom up to SPRITE_CAP
        for name, v in self.f["base"].items():
            self.assertLessEqual(v, 1.0, name)

    def test_bright_is_about_full_colour_neutral_and_slightly_warm(self):
        r, g, b = self.f["bright"]
        for v in (r, g, b):
            self.assertGreaterEqual(v, 0.9)
            self.assertLessEqual(v, 1.0)  # the room alone never lifts a sprite past its own colour
        self.assertGreaterEqual(r, b)  # slight warmth: red at least blue...
        self.assertLessEqual(r - b, 0.1)  # ...but neutral, not tinted
        self.assertLessEqual(abs(g - b), 0.1)  # and no purple cast

    def test_gloom_is_unchanged(self):
        self.assertEqual(self.f["gloom"], [0.0625, 0.0625, 0.125])  # the cool blue-black of PR #43

    def test_presets_step_down_from_bright_to_gloom(self):
        total = {k: sum(v) for k, v in self.f.items() if k in ("bright", "lit", "dim", "gloom")}
        self.assertGreater(total["bright"], total["lit"])
        self.assertGreater(total["lit"], total["dim"])
        self.assertGreater(total["dim"], total["gloom"])

    def test_fire_lifts_past_full_colour_but_only_to_the_cap(self):
        self.assertEqual(self.f["cap"], 1.15)
        self.assertEqual(self.f["near"], [1.125, 1.125, 1.125])  # 1.15 quantised to sixteenths
        fire = self.f["sample bright, by a fire"]
        self.assertGreater(fire[0], 1.0)  # the warm pool reads in a bright room
        self.assertTrue(all(v <= 1.15 for v in fire))
        self.assertEqual(self.f["sample bright"], self.f["bright"])


if __name__ == "__main__":
    unittest.main()
