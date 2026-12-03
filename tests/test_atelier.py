"""The Atelier (atelier.py): Tally paints (through a painter: here a fake one, never PixelLab), at most
a few a day, kept outside the repo; hangs a painting on a wall face with floor in front; takes it down."""

import tempfile
import unittest
from pathlib import Path
from unittest import mock

from obsidian_vault import atelier as atelier_mod, vault_mcp
from obsidian_vault.atelier import Atelier, AtelierError, wall_face
from obsidian_vault.config import Config
from obsidian_vault.tick import build_prompt, parse
from obsidian_vault.world import World, WorldError

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 40


class AtelierTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.state = Path(tmp.name)
        self.calls = []
        self.a = Atelier(self.state, 2, lambda prompt: self.calls.append(prompt) or PNG)
        self.world = World(self.state).load()

    def test_paint_keeps_the_picture_outside_the_repo_and_counts_the_day(self):
        p = self.a.paint("a fireplace with a cat on the mantel", "The day the fireplace went in")
        self.assertTrue((self.state / "paintings" / f"{p['id']}.png").read_bytes().startswith(b"\x89PNG"))
        self.assertEqual(self.calls, ["a fireplace with a cat on the mantel"])
        self.a.paint("a ledger", "The first errand")
        with self.assertRaisesRegex(AtelierError, "2 paintings today"):
            self.a.paint("a third", "Too many")
        with self.assertRaisesRegex(AtelierError, "caption"):
            Atelier(self.state, 9, lambda p: PNG).paint("something", "")

    def test_not_a_png_is_refused(self):
        with self.assertRaisesRegex(AtelierError, "not a PNG"):
            Atelier(self.state, 5, lambda p: b"GIF89a").paint("x", "y")

    def test_hang_on_a_wall_with_floor_in_front_then_take_down(self):
        p = self.a.paint("a fireplace", "The day the fireplace went in")
        self.assertEqual(wall_face(self.world, 23, 0), "south")  # the Hearth's north wall, floor below it
        self.assertIn("Hung", self.a.hang(p["id"], self.world, 23, 0))
        self.assertEqual(self.a.hung(0), [{"id": p["id"], "caption": "The day the fireplace went in",
                                           "date": p["date"], "at": [23, 0], "level": 0, "face": "south"}])
        q = self.a.paint("another", "Another day")
        with self.assertRaisesRegex(AtelierError, "already hangs there"):
            self.a.hang(q["id"], self.world, 23, 0)
        floor = next((x, y) for y, row in enumerate(self.world["map"]) for x, ch in enumerate(row)
                     if self.world["legend"].get(ch) == "floor")
        with self.assertRaisesRegex(AtelierError, "not a wall"):
            self.a.hang(q["id"], self.world, *floor)
        self.assertIn("kept", self.a.take_down(p["id"]))
        self.assertEqual(self.a.hung(0), [])

    def test_paintings_upstairs_reach_the_client(self):
        p = self.a.paint("the easel", "The day the Atelier opened")
        self.assertIn("Hung", self.a.hang(p["id"], self.world, 1, 8, 1))  # the Atelier's west wall
        self.assertEqual(self.a.hung(0), [])
        self.assertEqual([(q["at"], q["level"]) for q in self.a.hung(1)], [([1, 8], 1)])
        self.assertEqual([(q["at"], q["level"]) for q in self.a.hung(None)], [([1, 8], 1)])  # what /api/world sends
        self.assertIn("hangs at (1,8) on level 1", self.a.text())  # list_paintings tells the floors apart

    def test_tally_tools_go_through_the_same_rules(self):
        w = World(self.state)
        with mock.patch.object(atelier_mod, "claude_painter", lambda cfg: (lambda prompt: PNG)), \
                mock.patch.object(vault_mcp, "load_config", lambda: Config(core_dir=None, state_dir=self.state)):
            with self.assertRaisesRegex(WorldError, "no place"):  # Tally paints only at an easel
                vault_mcp.call_game(w, "paint", {"prompt": "a quiet vault", "caption": "The first night shift"})
            w.save_tally({"x": 24, "y": 3, "level": 0})  # in the Hearth: too far
            with self.assertRaisesRegex(WorldError, "only at an easel"):
                vault_mcp.call_game(w, "paint", {"prompt": "a quiet vault", "caption": "The first night shift"})
            w.save_tally({"x": 10, "y": 10, "level": 1})  # one step from the Atelier's easel (9,9), on the diagonal
            said = vault_mcp.call_game(w, "paint", {"prompt": "a quiet vault", "caption": "The first night shift"})
            pid = said.split("(id ")[1].split(")")[0]
            self.assertIn("The first night shift", vault_mcp.call_game(w, "list_paintings", {}))
            self.assertIn("OWNER sees it", vault_mcp.call_game(w, "hang_painting", {"id": pid, "x": 23, "y": 0}))
            out = vault_mcp.call_game(w, "look_closer", {"x": 23, "y": 0})
            self.assertIn("A painting on the wall at (23,0): 'The first night shift'", " ".join(b["text"] for b in out if b["type"] == "text"))
        names = {t["name"] for t in vault_mcp.GAME_TOOLS}
        self.assertTrue({"paint", "list_paintings", "hang_painting", "take_down_painting"} <= names)

    def test_painting_on_a_schedule_is_on_unless_owner_turns_it_off(self):
        self.assertTrue(Config(core_dir=None).atelier_ticks)  # OWNER agreed, 3 Dec 2026
        self.assertNotIn('"paint"', build_prompt(self.world, {}))
        self.assertIn('"paint"', build_prompt(self.world, {"may_paint": True}))
        self.assertEqual(parse('{"go": "stay", "paint": {"prompt": "p", "caption": "c"}}', self.world)["paint"],
                         {"prompt": "p", "caption": "c"})

    def test_the_easel_can_be_placed(self):
        from obsidian_vault.world import MOVABLE
        self.assertIn("easel", MOVABLE)


if __name__ == "__main__":
    unittest.main()
