"""Drop-in sprites (docs/tile-spec.md): the server's listing of art/assets/. The Godot client's own loading
and its fallback to the drawn art are tested in godot/tests (test_world_view, test_walls, test_art_versions)."""

import tempfile
import unittest
from pathlib import Path

from obsidian_vault.assets import list_assets

ROOT = Path(__file__).resolve().parents[1]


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
        self.assertTrue((ROOT / "art" / "assets" / "README.md").is_file())


if __name__ == "__main__":
    unittest.main()
