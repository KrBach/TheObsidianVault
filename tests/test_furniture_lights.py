"""Furniture brings its own light (docs/tile-spec.md, "Light kinds"): which pieces Tally can move comes
from world/tiles.json ("movable"), each lit piece carries its iso.light wherever it goes, and the
browser's lightNow() gives each light kind (steady, flicker, pulse, strobe, shift)."""

import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from obsidian_vault import vault_mcp
from obsidian_vault.world import MOVABLE, World, movable_ids

ROOT = Path(__file__).resolve().parent.parent
TILES = json.loads((ROOT / "world" / "tiles.json").read_text(encoding="utf-8"))["tiles"]
KINDS = {"steady", "flicker", "pulse", "strobe", "shift", "daylight"}  # daylight: Godot only (the frozen browser draws it steady)


class MovableTest(unittest.TestCase):
    def test_movable_comes_from_the_tiles(self):
        self.assertEqual(MOVABLE, movable_ids(TILES))
        for tid in ("candle", "brazier", "chair", "scrying_orb", "lamp_post"):
            self.assertIn(tid, MOVABLE)
        for tid in ("wall", "door", "shelf", "fireplace", "desk"):
            self.assertNotIn(tid, MOVABLE)

    def test_every_movable_piece_has_a_map_letter(self):
        legend = json.loads((ROOT / "world" / "vault.json").read_text(encoding="utf-8"))["legend"]
        for tid in MOVABLE:
            if TILES[tid].get("place") == "surface":
                continue  # it stands on furniture, not in the map
            self.assertIn(tid, legend.values(), f"{tid} needs a letter in world/vault.json's legend to be placed")

    def test_place_furniture_lists_them_with_their_hints(self):
        tool = next(t for t in vault_mcp.GAME_TOOLS if t["name"] == "place_furniture")
        text = tool["inputSchema"]["properties"]["item"]["description"]
        self.assertIn("scrying_orb", text)
        self.assertIn("chair (back to the north-west)", text)
        self.assertIn("its own light", tool["description"])

    def test_tally_places_the_orb_and_it_lights_where_it_stands(self):
        with tempfile.TemporaryDirectory() as tmp:
            w = World(Path(tmp))
            world = w.load()
            spot = next((x, y) for y, row in enumerate(world["map"]) for x, ch in enumerate(row)
                        if world["legend"].get(ch) == "floor" and 2 < x < len(row) - 3 and 2 < y < len(world["map"]) - 3)
            said = w.place("scrying_orb", *spot)
            self.assertIn("scrying orb", said)
            world = w.load()
            self.assertEqual(world["legend"][world["map"][spot[1]][spot[0]]], "scrying_orb")
            light = world["tiles"]["scrying_orb"]["iso"]["light"]
            self.assertEqual(light["kind"], "pulse")
            self.assertTrue(light["halo"])


class LightKindsInTheTilesTest(unittest.TestCase):
    def test_every_light_has_a_known_kind_and_any_colour(self):
        for tid, t in TILES.items():
            light = t.get("iso", {}).get("light")
            if not light:
                continue
            kind = light.get("kind", "flicker" if light.get("flicker") else "steady")
            self.assertIn(kind, KINDS, tid)
            if kind == "shift":
                self.assertIn("color2", light, tid)
            for c in (light.get("color"), light.get("color2")):
                if c and c.startswith("#"):
                    self.assertRegex(c, r"^#[0-9a-fA-F]{6}$", tid)


def _js(body: str):
    src = (ROOT / "web" / "js" / "palette.js").read_text(encoding="utf-8")
    src = re.sub(r"^import .*$", "", src, flags=re.M)
    src = re.sub(r"^export ", "", src, flags=re.M)
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False) as f:
        f.write(src + "\n" + body)
    done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=60)
    Path(f.name).unlink()
    return json.loads(done.stdout)


@unittest.skipUnless(shutil.which("osascript"), "needs macOS osascript")
class BrowserLightNowTest(unittest.TestCase):
    def test_the_kinds_move_as_described(self):
        out = _js("""
const L = (k) => ({x: 3, y: 4, rgb: [60, 120, 255], rgb2: [160, 255, 100], ...k});
const ks = (k) => { const v = []; for (let i = 0; i < 400; i++) v.push(lightNow(L(k), i * 0.05)[0]); return v; };
JSON.stringify({
  steady: ks({}), flick: ks({flicker: true}), pulse: ks({kind: "pulse", period: 4, depth: 0.35}),
  strobe: ks({kind: "strobe", every: 8}),
  shift: [lightNow(L({kind: "shift", period: 6}), 0)[1], lightNow(L({kind: "shift", period: 6}), 3)[1]],
});""")
        self.assertEqual(set(out["steady"]), {1})
        self.assertTrue(0.75 < min(out["flick"]) < max(out["flick"]) <= 1.0)
        self.assertLess(min(out["pulse"]), 0.7)
        self.assertGreater(max(out["pulse"]), 0.99)
        flashes = [k for k in out["strobe"] if k > 1.2]
        self.assertTrue(0 < len(flashes) < 20, len(flashes))  # rare and short
        self.assertGreater(max(out["strobe"]), 1.8)  # a flash (sampled every 0.05 s, so not always its peak)
        self.assertNotEqual(out["shift"][0], out["shift"][1])


if __name__ == "__main__":
    unittest.main()
