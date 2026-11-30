"""Tally knows about the Godot rebuild: the plan's progress log goes into the game's context layer."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from obsidian_vault.config import Config
from obsidian_vault.persona import GODOT_MARKER, godot_progress, load_persona


class GodotProgressTest(unittest.TestCase):
    def test_the_real_plan_has_a_progress_log(self):
        text = godot_progress()
        self.assertIn("**Works in the Godot client:**", text)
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
        self.assertIn("rebuilding the game's client in the Godot engine", prompt)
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
