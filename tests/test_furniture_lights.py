"""Furniture brings its own light (docs/tile-spec.md, "Light kinds"): which pieces Tally can move comes
from world/tiles.json ("movable"), each lit piece carries its iso.light wherever it goes, and the
browser's lightNow() gives each light kind (steady, flicker, pulse, strobe, shift)."""

import json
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


if __name__ == "__main__":
    unittest.main()
