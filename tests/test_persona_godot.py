"""Tally knows about the Godot rebuild: the plan's progress log goes into the game's context layer."""

from __future__ import annotations

import tempfile
import json
import unittest
from pathlib import Path

from obsidian_vault.config import Config
from obsidian_vault.persona import GODOT_MARKER, godot_progress, load_persona


class GodotProgressTest(unittest.TestCase):
    def test_the_real_plan_has_a_progress_log(self):
        text = godot_progress()
        self.assertIn("**Works:**", text)
        self.assertIn("**Next:**", text)
        self.assertNotIn("Details", text)  # only the plain words, not the developers' log
        self.assertNotIn("branch", text)
        self.assertNotIn("Update this", text)
        self.assertLess(len(text), 1500)  # it goes into every turn: keep it short

    def test_it_goes_into_tallys_context(self):
        with tempfile.TemporaryDirectory() as tmp:
            vault = Path(tmp) / "vault"
            vault.mkdir()
            (vault / "soul.md").write_text("# Soul\n", encoding="utf-8")
            (vault / "bootstrap.md").write_text("# Bootstrap\n", encoding="utf-8")
            prompt = load_persona(Config(core_dir=vault, state_dir=Path(tmp) / "state")).system_prompt
        self.assertIn("The game's client is built in the Godot engine", prompt)
        self.assertIn(godot_progress()[:80], prompt)
        self.assertNotIn(GODOT_MARKER, prompt)

    def test_a_missing_or_odd_plan_gives_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            plan = Path(tmp) / "plan.md"
            self.assertEqual(godot_progress(plan), "")
            plan.write_text("# Plan\n\n## Other\n\ntext\n", encoding="utf-8")
            self.assertEqual(godot_progress(plan), "")
            plan.write_text("# Plan\n\n## Progress\n\nDone: a.\n\n## Principles\n\nx\n", encoding="utf-8")
            self.assertEqual(godot_progress(plan), "Done: a.")
            plan.write_text("# Plan\n\n## Progress\n\nUpdate this.\n\nWorks: a.\n\n### Details\n\nbranch x\n", encoding="utf-8")
            self.assertEqual(godot_progress(plan), "Works: a.")


if __name__ == "__main__":
    unittest.main()


class ReadGamePlanToolTest(unittest.TestCase):
    def test_the_tool_is_listed_allowed_and_returns_the_plan(self):
        from obsidian_vault import vault_mcp
        from obsidian_vault.brains import GAME_TOOLS
        self.assertIn("mcp__vault__read_game_plan", GAME_TOOLS)
        tools = [t["name"] for t in vault_mcp.TOOLS + vault_mcp.GAME_TOOLS]  # the game's own tools
        self.assertIn("read_game_plan", tools)
        text = vault_mcp.call_game(None, "read_game_plan", {})
        self.assertIn("## Progress", text)
        self.assertIn("## Principles", text)

    def test_the_context_points_at_the_tool_not_a_file(self):
        context = (Path(__file__).resolve().parents[1] / "context" / "the-vault-game.md").read_text(encoding="utf-8")
        self.assertIn("read_game_plan", context)
        self.assertNotIn("The plan is docs/godot-plan.md", context)


class GameHistoryToolTest(unittest.TestCase):
    def test_the_list_and_an_entry_with_its_screenshots(self):
        from obsidian_vault import vault_mcp
        from obsidian_vault.brains import GAME_TOOLS
        self.assertIn("mcp__vault__game_history", GAME_TOOLS)
        listing = vault_mcp.call_game(None, "game_history", {})
        self.assertIn("PR #70", listing)
        blocks = vault_mcp.call_game(None, "game_history", {"pr": 70})
        self.assertEqual(blocks[0]["type"], "text")
        images = [b for b in blocks if b["type"] == "image"]
        self.assertEqual(len(images), 2)
        import base64
        self.assertTrue(base64.b64decode(images[0]["data"]).startswith(b"\x89PNG"))
        self.assertIn("No entry", vault_mcp.call_game(None, "game_history", {"pr": 1}))

    def test_history_entries_are_one_file_per_pr_and_well_formed(self):
        # one file per PR, so two PRs never conflict over the history (it was one list, history.json)
        from obsidian_vault import vault_mcp
        folder = vault_mcp.HISTORY
        self.assertFalse((folder / "history.json").exists(), "entries live in entries/<pr>.json now")
        entries = vault_mcp.history_entries()
        self.assertGreater(len(entries), 60)
        for f in sorted((folder / "entries").glob("*.json")):
            e = json.loads(f.read_text(encoding="utf-8"))
            self.assertEqual(sorted(e), ["date", "pictures", "pr", "title", "what"], f.name)
            self.assertEqual(f.stem, str(e["pr"]), f"{f.name} holds PR {e['pr']}")
            for pic in e["pictures"]:
                self.assertTrue((folder / pic).is_file(), f"{f.name}: {pic} is missing")
        keys = [(e["date"], e["pr"] if isinstance(e["pr"], int) else 0) for e in entries]
        self.assertEqual(keys, sorted(keys), "oldest first")

    def test_the_server_passes_image_blocks_through(self):
        from obsidian_vault import vault_mcp

        class FakeLedger:
            mode = "review"
        msg = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "game_history", "arguments": {"pr": 60}}}
        out = vault_mcp.handle(FakeLedger(), msg, world=object())
        kinds = [c["type"] for c in out["result"]["content"]]
        self.assertEqual(kinds, ["text", "image"])
        self.assertFalse(out["result"]["isError"])

