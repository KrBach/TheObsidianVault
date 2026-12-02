extends "res://tests/test_case.gd"
## Art versions in the client: where a drop-in file is (world.asset_paths), the right cheek borrowing the
## left one's file (iso.assetFrom), and the test room's row of versions (obsidian_vault/art.py).

const WorldView := preload("res://world/world_view.gd")
const TestRoom := preload("res://ui/testroom.gd")


func _tex(c: Color) -> Texture2D:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


func test_files_come_from_their_paths_and_a_cheek_borrows() -> void:
	var v = WorldView.new()
	v.world = {"assets": ["fireplace.png", "fireplace_side.png", "fireplace_f1.png"],
		"asset_paths": {"fireplace.png": "assets/candidates/fireplace/joined/fireplace.png",
			"fireplace_f1.png": "assets/candidates/fireplace/joined/fireplace_f1.png"},
		"tiles": {"fireplace_side_e": {"iso": {"assetFrom": "fireplace_side"}}, "fireplace_side": {"iso": {}}}}
	eq(v.asset_path("fireplace.png"), "assets/candidates/fireplace/joined/fireplace.png", "a chosen version's file")
	eq(v.asset_path("fireplace_side.png"), "assets/fireplace_side.png", "art/assets/ otherwise")
	var mid := _tex(Color.RED)
	var f1 := _tex(Color.GREEN)
	var side := _tex(Color.BLUE)
	v._tex = {"assets/candidates/fireplace/joined/fireplace.png": mid, "assets/candidates/fireplace/joined/fireplace_f1.png": f1,
		"assets/fireplace_side.png": side}
	eq(v.asset("fireplace"), mid, "loaded from the version's folder")
	eq(v.frames_of("fireplace")["loop"], [mid, f1], "its frames too")
	eq(v.asset_id("fireplace_side_e"), "fireplace_side", "the right cheek has no file of its own")
	eq(v.asset("fireplace_side_e"), side, "so it draws the left one's")
	v.world["assets"].append("fireplace_side_e.png")
	v._tex["assets/fireplace_side_e.png"] = mid
	eq(v.asset("fireplace_side_e"), mid, "its own file wins when there is one")
	v.free()


func test_the_test_room_offers_each_version() -> void:
	var pieces := {"fireplace": {"chosen": "joined", "versions": [
			{"id": "joined", "title": "Joined, moving fire", "tiles": ["fireplace", "fireplace_side", "fireplace_side_e"]},
			{"id": "single-a", "title": "Single cells A", "tiles": ["fireplace", "fireplace_side", "fireplace_side_e"]}]},
		"bell": {"chosen": "", "versions": [{"id": "brass", "title": "Brass bell", "tiles": ["bell"]}]}}
	eq(TestRoom.piece_for(pieces, "fireplace_side_e"), "fireplace", "a cheek belongs to the fireplace")
	eq(TestRoom.piece_for(pieces, "bell"), "bell")
	eq(TestRoom.piece_for(pieces, "floor"), "", "no versions")
	eq(TestRoom.version_buttons(pieces, "fireplace"), [["installed", "", false], ["Joined, moving fire", "joined", true],
		["Single cells A", "single-a", false], ["drawn", "drawn", false]])
	eq(TestRoom.version_buttons(pieces, "bell")[0], ["installed", "", true], "nothing chosen: the installed art shows")


## The desk's ends hide while the desk has a sprite (the old one-image desk), but an art version cut
## into cells gives them their own files, and then they draw.
func test_the_desk_ends_draw_their_own_slices() -> void:
	var v = WorldView.new()
	v.world = {"assets": ["desk.png"], "tiles": {"desk": {"iso": {}}, "desk_side": {"iso": {"hideWhenSprite": "desk"}},
		"desk_side_e": {"iso": {"hideWhenSprite": "desk", "assetFrom": "desk_side"}}}}
	v._tex = {"assets/desk.png": _tex(Color.RED)}
	check(v.hidden_by_sprite("desk_side"), "one desk image: the ends hide")
	v.world["assets"] = ["desk.png", "desk_side.png", "desk_side_e.png"]
	v._tex["assets/desk_side.png"] = _tex(Color.GREEN)
	v._tex["assets/desk_side_e.png"] = _tex(Color.BLUE)
	check(not v.hidden_by_sprite("desk_side") and not v.hidden_by_sprite("desk_side_e"), "sliced: the ends draw")
	v.free()
