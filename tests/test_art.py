"""Art versions (obsidian_vault/art.py): candidate art kept side by side and swapped in live."""

import json
import tempfile
import unittest
from pathlib import Path

from obsidian_vault import vault_mcp
from obsidian_vault.art import ArtChoice, ArtError, versions
from obsidian_vault.world import World, WorldError

PNG = b"\x89PNG\r\n\x1a\n"


def version(folder: Path, piece: str, vid: str, files: list[str], **meta) -> None:
    d = folder / piece / vid
    d.mkdir(parents=True)
    for f in files:
        (d / f).write_bytes(PNG)
    (d / "version.json").write_text(json.dumps({"title": vid.title(), **meta}), encoding="utf-8")


class ArtTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.cand = Path(tmp.name) / "candidates"
        self.state = Path(tmp.name) / "state"
        tiles = ["fireplace", "fireplace_side", "fireplace_side_e"]
        version(self.cand, "fireplace", "joined", ["fireplace.png", "fireplace_f1.png", "fireplace_side.png",
                                                    "fireplace_side_e.png", "fireplace_glow.png", "preview.png"],
                tiles=tiles, preview="preview.png", note="One piece.")
        version(self.cand, "fireplace", "single-a", ["fireplace.png", "fireplace_side.png"], tiles=tiles)
        version(self.cand, "bell", "brass", ["bell.png", "notes.txt"])
        (self.cand / "fireplace" / "try1.png").write_bytes(PNG)  # a loose try is not a version
        self.base = ["fireplace.png", "fireplace_f1.png", "fireplace_side.png", "floor.png"]
        self.art = ArtChoice(self.state)

    def test_versions_are_the_folders_with_a_version_json(self):
        v = versions(self.cand)
        self.assertEqual(sorted(v), ["bell", "fireplace"])
        self.assertEqual([x["id"] for x in v["fireplace"]], ["joined", "single-a"])
        joined = v["fireplace"][0]
        self.assertNotIn("preview.png", joined["files"])  # only the tiles' own files
        self.assertIn("fireplace_side_e.png", joined["files"])
        self.assertEqual(joined["preview"], "assets/candidates/fireplace/joined/preview.png")
        self.assertEqual(v["bell"][0]["files"], ["bell.png"])
        self.assertEqual(v["bell"][0]["tiles"], ["bell"])

    def test_no_choice_keeps_web_assets(self):
        self.assertEqual(self.art.resolve(self.base, self.cand), {n: "assets/" + n for n in self.base})

    def test_a_version_replaces_all_its_tiles_files(self):
        self.art.set("fireplace", "single-a", self.cand)
        paths = self.art.resolve(self.base, self.cand)
        self.assertEqual(paths["fireplace.png"], "assets/candidates/fireplace/single-a/fireplace.png")
        self.assertNotIn("fireplace_f1.png", paths)  # the installed frames go with the installed art
        self.assertEqual(paths["floor.png"], "assets/floor.png")
        self.art.set("fireplace", "joined", self.cand)
        paths = self.art.resolve(self.base, self.cand)
        self.assertEqual(paths["fireplace_f1.png"], "assets/candidates/fireplace/joined/fireplace_f1.png")
        self.assertIn("fireplace_side_e.png", paths)

    def test_drawn_shows_no_file_and_back_again(self):
        self.assertIn("drawn", self.art.set("fireplace", "drawn", self.cand))
        paths = self.art.resolve(self.base, self.cand)
        self.assertFalse([n for n in paths if n.startswith("fireplace")])
        self.art.set("fireplace", "", self.cand)
        self.assertEqual(self.art.get(), {})
        self.assertIn("fireplace.png", self.art.resolve(self.base, self.cand))

    def test_unknown_pieces_and_versions_say_what_there_is(self):
        with self.assertRaisesRegex(ArtError, "bell, fireplace"):
            self.art.set("door", "x", self.cand)
        with self.assertRaisesRegex(ArtError, "joined, single-a"):
            self.art.set("fireplace", "wide", self.cand)

    def test_a_deleted_version_falls_back_to_the_installed_art(self):
        self.art.set("bell", "brass", self.cand)
        for f in (self.cand / "bell" / "brass").iterdir():
            f.unlink()
        (self.cand / "bell" / "brass").rmdir()
        self.assertEqual(self.art.resolve(["bell.png"], self.cand), {"bell.png": "assets/bell.png"})

    def test_a_chosen_version_brings_its_own_light(self):
        version(self.cand, "lamp_post", "warm", ["lamp_post.png"], light={"lamp_post": {"color": "#ffa040"}, "bell": {"color": "#fff"}})
        version(self.cand, "lamp_post", "green", ["lamp_post.png"])
        world = {"tiles": {"lamp_post": {"iso": {"light": {"color": "#2ee06a", "radius": 6}}}, "bell": {"iso": {}}}}
        self.art.apply_lights(world, self.cand)
        self.assertEqual(world["tiles"]["lamp_post"]["iso"]["light"]["color"], "#2ee06a", "no choice: the tile's own light")
        self.art.set("lamp_post", "warm", self.cand)
        self.art.apply_lights(world, self.cand)
        self.assertEqual(world["tiles"]["lamp_post"]["iso"]["light"], {"color": "#ffa040", "radius": 6}, "the colour changes, the rest stays")
        self.assertEqual(world["tiles"]["bell"], {"iso": {}}, "only tiles the version draws, and only ones that give light")
        self.art.set("lamp_post", "green", self.cand)
        self.assertEqual(self.art.lights(self.cand), {}, "a version without a light changes nothing")

    def test_the_real_candidates_lights_name_their_own_tiles(self):
        for piece, vs in versions().items():
            for v in vs:
                for tile, light in v["lights"].items():
                    self.assertIn(tile, v["tiles"], f"{piece}/{v['id']}")
                    self.assertRegex(str(light.get("color", "#000000")), r"^#[0-9a-f]{6}$", f"{piece}/{v['id']}")

    def test_two_rooms_show_different_walls_and_floors(self):
        version(self.cand, "floor", "oak", ["floor.png", "floor_v1.png"])
        version(self.cand, "floor", "marble", ["floor.png"])
        version(self.cand, "walls", "stone", ["wall.png", "wall_left.png"], tiles=["wall", "wall_left", "wall_right"])
        base = ["floor.png", "floor_v1.png", "floor_v2.png", "wall.png", "wall_right.png", "bell.png"]
        rooms = ["hearth", "library", "graph"]
        self.art.set("floor", "oak", self.cand)
        self.art.set_room("hearth", "walls", "stone", rooms, self.cand)
        self.art.set_room("library", "floor", "marble", rooms, self.cand)
        by_room = self.art.resolve_rooms(base, self.cand)
        self.assertEqual(sorted(by_room), ["hearth", "library"], "only rooms with a choice of their own")
        hearth, library = by_room["hearth"], by_room["library"]
        self.assertEqual(hearth["wall_left.png"], "assets/candidates/walls/stone/wall_left.png")
        self.assertNotIn("wall_right.png", hearth, "the room's walls version replaces every wall file")
        self.assertEqual(hearth["floor.png"], "assets/candidates/floor/oak/floor.png", "the Hearth keeps the vault-wide floor")
        self.assertEqual(library["floor.png"], "assets/candidates/floor/marble/floor.png")
        self.assertNotIn("floor_v1.png", library, "marble has no variants: none borrowed from oak")
        self.assertEqual(library["wall.png"], "assets/wall.png", "the library keeps the installed walls")
        self.assertEqual(hearth["bell.png"], "assets/bell.png")
        self.assertEqual(self.art.summary(self.cand)["floor"]["rooms"], {"library": "marble"})
        self.assertEqual(self.art.summary(self.cand)["bell"]["rooms"], {}, "only walls and floor go per room")
        self.art.set_room("library", "floor", "", rooms, self.cand)
        self.assertEqual(sorted(self.art.resolve_rooms(base, self.cand)), ["hearth"], "switching one leaves the other alone")
        self.assertEqual(self.art.resolve_rooms(base, self.cand)["hearth"]["wall_left.png"], "assets/candidates/walls/stone/wall_left.png")

    def test_a_room_choice_says_what_there_is(self):
        version(self.cand, "floor", "oak", ["floor.png"])
        with self.assertRaisesRegex(ArtError, "Rooms: graph, hearth"):
            self.art.set_room("kitchen", "floor", "oak", ["hearth", "graph"], self.cand)
        with self.assertRaisesRegex(ArtError, "walls and floor only"):
            self.art.set_room("hearth", "bell", "brass", ["hearth"], self.cand)
        with self.assertRaisesRegex(ArtError, "Its versions: oak"):
            self.art.set_room("hearth", "floor", "nope", ["hearth"], self.cand)

    def test_the_file_names_of_a_tile(self):
        from obsidian_vault.art import _file_tile
        for n in ["fireplace.png", "fireplace_f3.png", "fireplace_r1_glow.png", "fireplace_glow.png", "floor_v2.png"]:
            self.assertTrue(_file_tile(n, ["fireplace", "floor"]), n)
        for n in ["fireplace_side.png", "fireplacex.png", "fireplace_side_f1.png"]:
            self.assertFalse(_file_tile(n, ["fireplace"]), n)


class TallyArtToolsTest(unittest.TestCase):
    def test_the_tools_list_and_swap_the_real_catalogue(self):
        with tempfile.TemporaryDirectory() as tmp:
            world = World(Path(tmp))
            text = vault_mcp.call_game(world, "art_versions", {})
            self.assertIn("fireplace: shows the installed art", text)
            blocks = vault_mcp.call_game(world, "art_versions", {"piece": "fireplace"})
            self.assertTrue(any(b["type"] == "image" for b in blocks))
            said = vault_mcp.call_game(world, "use_art", {"piece": "fireplace", "version": "single-a"})
            self.assertIn("OWNER sees it", said)
            self.assertEqual(ArtChoice(Path(tmp)).get(), {"fireplace": "single-a"})
            with self.assertRaises(WorldError):
                vault_mcp.call_game(world, "use_art", {"piece": "fireplace", "version": "nope"})
            said = vault_mcp.call_game(world, "use_art", {"piece": "floor", "version": "wide-oak", "room": "hearth"})
            self.assertIn("The hearth has its own floor", said)
            self.assertEqual(ArtChoice(Path(tmp)).rooms(), {"hearth": {"floor": "wide-oak"}})
            self.assertIn("rooms of their own: hearth wide-oak", vault_mcp.call_game(world, "art_versions", {}))
            with self.assertRaises(WorldError):
                vault_mcp.call_game(world, "use_art", {"piece": "floor", "version": "wide-oak", "room": "nowhere"})
            names = {t["name"] for t in vault_mcp.GAME_TOOLS}
            self.assertTrue({"art_versions", "use_art"} <= names)


if __name__ == "__main__":
    unittest.main()
