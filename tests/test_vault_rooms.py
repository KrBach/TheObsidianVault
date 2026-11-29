"""Rooms that show the real vault: shelves and the Graph Room from a small fixture vault, read-only."""

import tempfile
import unittest
from pathlib import Path

from obsidian_vault import vault_rooms
from obsidian_vault.world import World

FIXTURE = {
    "INDEX.md": "# Index\n\n- [Games](games/games-index.md)\n- [[obsidian-index]]\n- [Elsewhere](../other/x.md)\n",
    "soul.md": "# Soul\n",
    "games/games-index.md": "# Games\n\nBack to [INDEX](../INDEX.md). See [Obsidian](../obsidian/obsidian-index.md).\n",
    "games/chess.md": "# Chess\n",
    "games/go.md": "# Go\n",
    "games/sub/deep.md": "# Deep\n",
    "obsidian/obsidian-index.md": "# Obsidian\n\n[[work::Somewhere]]\n",
    "obsidian/graph.md": "# Graph\n",
    "experiments/experiments-index.md": "# Experiments\n\nNo links up.\n",
    "loose/note.md": "# A folder without an index is not a theme\n",
    ".obsidian/app.md": "hidden\n",
    "archive/log-2026-10.md": "---\ntitle: Interaction log, October\n---\n# x\n",
    "archive/log-2026-10-b.md": "# Log part two\n",
    "archive/self-observations.md": "no title here\n",
}


def make_vault(root: Path, files: dict) -> None:
    for rel, text in files.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")


def snapshot(root: Path) -> dict:
    return {str(p.relative_to(root)): (p.stat().st_mtime_ns, p.read_bytes()) for p in root.rglob("*") if p.is_file()}


class VaultRoomsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name) / "vault"
        make_vault(self.root, FIXTURE)
        self.world = World(Path(self.tmp.name) / "state").load()

    def tearDown(self):
        self.tmp.cleanup()

    def test_themes_are_folders_with_their_own_index_largest_first(self):
        ts = vault_rooms.themes(self.root)
        self.assertEqual([t["name"] for t in ts], ["games", "obsidian", "experiments"])
        games = ts[0]
        self.assertEqual(games["notes"], 4)  # subfolders count too
        self.assertIn("sub/deep", games["list"])
        self.assertIn("chess", games["list"])

    def test_more_themes_than_shelves_ends_in_a_more_shelf(self):
        lib = vault_rooms.library(self.root, 2)
        self.assertEqual(lib[0]["name"], "games")
        self.assertTrue(lib[1].get("more"))
        self.assertEqual(lib[1]["notes"], 3)  # obsidian 2 + experiments 1
        self.assertEqual(lib[1]["list"], ["obsidian (2 notes)", "experiments (1 notes)"])
        self.assertEqual(len(vault_rooms.library(self.root, 6)), 3)

    def test_library_and_archive_shelves_on_the_built_map(self):
        s = vault_rooms.shelves(self.world, self.root)
        lib = [i for i in s["shelves"] if i["room"] == "library"]
        self.assertEqual(len(lib), 6)  # the Library has six shelves
        self.assertEqual([i["label"] for i in lib[:3]], ["games", "obsidian", "experiments"])
        self.assertEqual(lib[3]["label"], "an empty shelf")
        arch = [i for i in s["shelves"] if i["room"] == "archive"]
        self.assertEqual([i["label"] for i in arch], ["Log part two", "Interaction log, October", "self-observations"])
        # every shelf cell in the Library and the Archive is labelled, and only those
        for key in s["at"]:
            x, y = map(int, key.split(","))
            self.assertIn(self.world["map"][y][x], "SA")
        a_cells = sum(row[:18].count("A") for row in self.world["map"])
        self.assertEqual(sum(1 for i in s["at"].values() if s["shelves"][i]["room"] == "archive"), a_cells)

    def test_too_many_archive_files_share_a_more_stretch(self):
        cells = sum(row[:18].count("A") for row in self.world["map"])
        make_vault(self.root, {f"archive/extra-{i:02}.md": "# x\n" for i in range(cells + 3)})
        arch = [i for i in vault_rooms.shelves(self.world, self.root)["shelves"] if i["room"] == "archive"]
        self.assertEqual(len(arch), cells)
        self.assertEqual(arch[-1]["file"], "more")
        self.assertEqual(len(arch[-1]["list"]), 3 + 3 + 1)

    def test_graph_hangs_index_and_theme_indexes_with_their_real_links(self):
        notes, edges = vault_rooms.graph_notes(self.root, 8)
        self.assertEqual(notes, ["INDEX", "games/games-index", "obsidian/obsidian-index", "experiments/experiments-index"])
        self.assertEqual(edges, [("INDEX", "games/games-index"), ("INDEX", "obsidian/obsidian-index"),
                                 ("games/games-index", "obsidian/obsidian-index")])
        before = list(self.world["map"])
        g = vault_rooms.graph(self.world, self.root)
        self.assertEqual(len(g["nodes"]), 4)
        lone = next(n for n in g["nodes"].values() if n["name"].startswith("experiments"))
        self.assertEqual(lone["links"], [])
        # edges are redrawn inside the Graph Room only, never over a node or furniture
        rx, ry, w, h = next(r["rect"] for r in self.world["rooms"] if r["id"] == "graph")
        for y, (old, new) in enumerate(zip(before, self.world["map"])):
            for x, (a, b) in enumerate(zip(old, new)):
                if a != b:
                    self.assertTrue(rx <= x < rx + w and ry <= y < ry + h, (x, y))
                    self.assertIn(a, ".,-|\\/")
                    self.assertIn(b, ".-|\\/")
        drawn = sum(sum(new[x] in "-|\\/" for x in range(rx, rx + w)) for new in self.world["map"][ry:ry + h])
        self.assertGreater(drawn, 0)
        # the world still passes the map check
        from obsidian_vault.check_map import check
        self.assertEqual(check(self.world, self.world["tiles"]), [])

    def test_line_steps_between_two_cells(self):
        self.assertEqual(vault_rooms._line((0, 0), (3, 0)), [(1, 0, "-"), (2, 0, "-")])
        self.assertEqual(vault_rooms._line((0, 0), (0, 2)), [(0, 1, "|")])
        self.assertEqual(vault_rooms._line((0, 0), (2, 2)), [(1, 1, "\\")])
        self.assertEqual(vault_rooms._line((0, 2), (2, 0)), [(1, 1, "/")])

    def test_stamp_changes_when_a_note_is_added(self):
        a = vault_rooms.stamp(self.root)
        make_vault(self.root, {"games/new.md": "# New\n"})
        self.assertNotEqual(a, vault_rooms.stamp(self.root))
        self.assertEqual(vault_rooms.stamp(None), "")

    def test_nothing_is_written_to_the_vault(self):
        before = snapshot(self.root)
        vault_rooms.apply(self.world, self.root)
        vault_rooms.stamp(self.root)
        self.assertEqual(before, snapshot(self.root))
        self.assertIn("vault_shelves", self.world)
        self.assertIn("graph", self.world)

    def test_no_vault_adds_nothing(self):
        world = World(Path(self.tmp.name) / "state").load()
        vault_rooms.apply(world, None)
        vault_rooms.apply(world, self.root / "missing")
        self.assertNotIn("vault_shelves", world)
        self.assertNotIn("graph", world)


if __name__ == "__main__":
    unittest.main()
