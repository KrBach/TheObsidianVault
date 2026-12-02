"""Tally looks closely at what is around them (vault_mcp look_closer): names, descriptions, lights, what
stands on furniture, and the pieces' own pictures, enlarged (obsidian_vault/pngscale.py)."""

import base64
import json
import tempfile
import unittest
from pathlib import Path

from obsidian_vault import pngscale, vault_mcp
from obsidian_vault.world import World

ROOT = Path(__file__).resolve().parent.parent


class PngScaleTest(unittest.TestCase):
    def test_a_sprite_comes_back_three_times_larger_and_crisp(self):
        data = (ROOT / "web" / "assets" / "scrying_orb.png").read_bytes()
        w, h, rows = pngscale.read(data)
        big = pngscale.enlarged(data, 3, pad=4)
        W, H, out = pngscale.read(big)
        self.assertEqual((W, H), ((w + 8) * 3, (h + 8) * 3))
        x, y = next((x, y) for y in range(h) for x in range(w) if rows[y][x][3] == 255)
        for dy in range(3):
            for dx in range(3):
                self.assertEqual(out[(y + 4) * 3 + dy][(x + 4) * 3 + dx][:3], rows[y][x][:3])
        self.assertEqual(out[0][0][:3], pngscale.BACKDROP)

    def test_it_refuses_what_is_not_a_png(self):
        with self.assertRaises(ValueError):
            pngscale.read(b"GIF89a")


class LookCloserTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.w = World(Path(tmp.name))

    def texts(self, out):
        return [b["text"] for b in out if b["type"] == "text"]

    def images(self, out):
        return [b for b in out if b["type"] == "image"]

    def test_a_spot_gives_its_piece_what_stands_on_it_and_their_light(self):
        self.w.place("small_orb", 19, 10)  # the library's reading table
        out = vault_mcp.call_game(self.w, "look_closer", {"x": 19, "y": 10})
        text = " ".join(self.texts(out))
        self.assertIn("table at (19,10)", text)
        self.assertIn("On it: small scrying orb", text)
        self.assertIn("swells and fades", text)
        self.assertIn("#4a8cff", text)
        png = base64.b64decode(self.images(out)[0]["data"])
        self.assertEqual(png[:8], b"\x89PNG\r\n\x1a\n")

    def test_every_piece_around_is_placed_even_the_same_kind_twice(self):
        out = vault_mcp.look_closer(self.w, around=(24, 6))  # shelves at (22,5), (25,5), (22,8), (26,8)...
        text = " ".join(self.texts(out))
        for cell in ("(22,5)", "(25,5)", "(22,8)", "(26,8)"):
            self.assertIn(cell, text)  # two cells out on the diagonal too (Tally's handoff, 2 Dec)
        self.assertEqual(text.count("Another shelf"), 1, "said once, not a line each")

    def test_around_tally_without_coordinates(self):
        world = self.w.load()
        floor = next((x, y) for y, row in enumerate(world["map"]) for x, ch in enumerate(row)
                     if world["legend"].get(ch) == "floor" and world["legend"].get(world["map"][y][x + 1]) == "floor")
        self.w.place("scrying_orb", floor[0] + 1, floor[1])
        self.w.tally_file.write_text(json.dumps({"x": floor[0], "y": floor[1], "level": 0}), encoding="utf-8")
        out = vault_mcp.call_game(self.w, "look_closer", {})
        self.assertTrue(self.texts(out)[0].startswith(f"Around you at ({floor[0]},{floor[1]})"))
        self.assertIn("scrying orb", " ".join(self.texts(out)))
        self.assertTrue(self.images(out), "its picture")

    def test_around_covers_the_diagonals_too(self):
        # Tally's test report (1 Dec): from the hammock (47,2) the lamp post at (49,1), two across and one
        # up, was not listed: "within two steps" counted grid steps. Now it is a 5 x 5 square.
        world = self.w.load()
        x, y = next((x, y) for y, row in enumerate(world["map"]) for x, ch in enumerate(row)
                    if 2 < x < len(row) - 3 and 2 < y < len(world["map"]) - 3 and world["legend"].get(ch) == "floor"
                    and world["legend"].get(world["map"][y - 1][x + 2]) == "floor")
        self.w.place("lamp_post", x + 2, y - 1)
        self.w.tally_file.write_text(json.dumps({"x": x, "y": y, "level": 0}), encoding="utf-8")
        out = vault_mcp.call_game(self.w, "look_closer", {})
        self.assertIn("arcane lamp post", " ".join(self.texts(out)))

    def test_a_piece_can_be_previewed_before_it_is_placed(self):
        out = vault_mcp.call_game(self.w, "look_closer", {"piece": "lamp_post"})
        text = " ".join(self.texts(out))
        self.assertIn("arcane lamp post", text)
        self.assertIn("on the floor", text)
        self.assertIn("drifting between two colours", text)
        self.assertTrue(self.images(out))
        out = vault_mcp.call_game(self.w, "look_closer", {"piece": "teapot"})
        self.assertIn("on furniture", " ".join(self.texts(out)))
        self.assertIn("not a piece you can place", vault_mcp.call_game(self.w, "look_closer", {"piece": "wall"}))

    def test_no_saved_place_and_bare_floor(self):
        self.assertIn("give x and y", vault_mcp.call_game(self.w, "look_closer", {}))
        world = self.w.load()
        x, y = next((x, y) for y, row in enumerate(world["map"]) for x, ch in enumerate(row) if world["legend"].get(ch) == "floor")
        self.assertIn("nothing to look at", vault_mcp.call_game(self.w, "look_closer", {"x": x, "y": y}))

    def test_the_tool_is_offered_and_allowed(self):
        from obsidian_vault import brains
        self.assertIn("look_closer", {t["name"] for t in vault_mcp.GAME_TOOLS})
        self.assertIn("mcp__vault__look_closer", brains.GAME_TOOLS)  # allowed
        self.assertIn("mcp__vault__look_closer", brains.TOOL_FLAVOUR)  # and the game log says it


if __name__ == "__main__":
    unittest.main()
