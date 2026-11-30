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
