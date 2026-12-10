extends "res://tests/test_case.gd"
## world/world_view.gd against the recorded world (tests/api_examples/world_owner.json).

const WorldView := preload("res://world/world_view.gd")
const Lighting := preload("res://world/lighting.gd")
const Walking := preload("res://world/walking.gd")


func view() -> Node2D:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var v = WorldView.new()
	v.set_world(ex["body"], repo().path_join("art"))
	return v


func test_standing_order_holds_each_piece_once_and_nothing_flat() -> void:
	var v := view()
	var cells := {}
	for item in v._order:
		for c in item["cells"]:
			check(not cells.has(c), "cell %s drawn twice" % c)
			cells[c] = true
			var shape: String = str(v.iso_of(v.id_at(c.x, c.y)).get("shape", ""))
			check(shape not in WorldView.FLAT, "flat %s at %s in the standing order" % [shape, c])
	check(cells.size() > 50, "standing things: %d" % cells.size())
	v.free()


func test_the_desk_is_one_group_drawn_from_its_sprite() -> void:
	var v := view()
	var groups: Array = v._order.filter(func(i): return i.get("group", false) and v.id_at(i["cells"][0].x, i["cells"][0].y) in ["desk", "desk_side"])
	eq(groups.size(), 1, "one desk group")
	eq(groups[0]["cells"].size(), 3, "desk cells")
	check(v.sprite_for("desk")[0] != null, "desk sprite loads from art/sprites/")
	v.free()


func test_floor_art_comes_from_the_drop_in_files() -> void:
	var v := view()
	var base: Texture2D = v.asset("floor")
	check(base != null, "art/assets/floor.png loads")
	var seen := {}
	for y in 12:
		for x in 12:
			seen[v.floor_at(x, y)] = true
	check(seen.size() >= 2, "floor variety: %d different textures" % seen.size())
	check(seen.has(base), "the plain floor is among them")
	v.free()


func test_the_owner_walks_round_walls_and_beside_furniture() -> void:
	var v := view()
	var spawn := Vector2i(v.spawn_cell())
	v.place_player(spawn)
	eq(Vector2i(v.player["x"], v.player["y"]), spawn, "placed on the spawn point")
	# somewhere well inside the Hearth, by the shortest way
	check(v.walk_to(Vector2i(44, 9)), "a way to the middle of the Hearth")
	var path: Array = v.player["path"]
	check(path.size() >= 8, "it takes a while: %d steps" % path.size())
	eq(path[-1], Vector2i(44, 9), "ends where asked")
	for c in path:
		check(Walking.walkable(v.world, c.x, c.y), "every step walkable: %s" % c)
	# a key press drops the path; a wall stops the step
	v.place_player(Vector2i(17, 1))
	check(not v.step(-1, 0), "the Library's west wall")
	eq(Vector2i(v.player["x"], v.player["y"]), Vector2i(17, 1), "stayed put")
	v.free()


func test_clicking_furniture_walks_beside_it() -> void:
	var v := view()
	v.place_player(Vector2i(v.spawn_cell()))
	var desk := Vector2i(-1, -1)
	for y in v.world["map"].size():
		for x in String(v.world["map"][y]).length():
			if v.id_at(x, y) == "desk":
				desk = Vector2i(x, y)
	check(desk.x >= 0, "the desk is on the map")
	check(v.walk_to(desk), "a way to the desk")
	var end: Vector2i = v.player["path"][-1]
	eq(absi(end.x - desk.x) + absi(end.y - desk.y), 1, "ends beside the desk, not on it")
	v.free()


func test_tally_stands_at_their_desk_and_in_the_way() -> void:
	var v := view()
	eq(Vector2i(v.tally["x"], v.tally["y"]), Vector2i(44, 4), "no save yet: at world.tally")
	v.place_player(Vector2i(43, 4))
	check(not v.step(1, 0), "cannot walk through Tally")
	check(v.walk_to(Vector2i(44, 4)), "clicking Tally walks to beside them")
	var end = v.player["path"][-1] if not v.player["path"].is_empty() else Vector2i(v.player["x"], v.player["y"])
	eq(absi(end.x - 44) + absi(end.y - 4), 1, "ends next to Tally")
	v.free()


func test_tallys_portrait_clips_load_as_sprite_sheets() -> void:
	var Card = load("res://ui/portrait_card.gd")
	var clip: Dictionary = Card.load_clip(ProjectSettings.globalize_path("res://portraits/tally-talk-1.jpg"),
			ProjectSettings.globalize_path("res://portraits/tally-talk-1.json"))
	check(not clip.is_empty(), "the sheet and its notes load")
	eq(clip["frame"], Vector2(192, 240))
	var rows := int(ceil(clip["count"] / float(clip["cols"])))
	eq(clip["texture"].get_size(), Vector2(192 * clip["cols"], 240 * rows), "the sheet holds every frame")
	eq(Card.load_clip("/nonexistent.jpg", "/nonexistent.json"), {}, "a missing clip is skipped")


## The glow layering (OWNER's first look: "a flame glow on the wall in front of it makes no sense"): the
## standing scene is drawn in slices, and each glow comes right after the piece that gives it, so
## what stands in front of the fire is drawn after its glow and covers it.
func test_a_glow_is_drawn_between_its_fire_and_what_stands_in_front() -> void:
	var v = WorldView.new()
	v.set_world({"level": 0, "map": ["#####", "#b..#", "#.#.#", "#####"], "legend": {"#": "wall", ".": "floor", "b": "brazier"},
		"tiles": {"wall": {"solid": true, "iso": {"shape": "block", "h": 56}}, "floor": {"iso": {"shape": "floor"}},
			"brazier": {"solid": true, "iso": {"shape": "flame", "h": 14,
				"light": {"color": "#ff9a3c", "radius": 6, "strength": 1.5, "flicker": true}}}}}, "")
	v.build_slices(v._order)
	var kinds: Array = v._slices.map(func(s): return "glow" if s["glow"] else "run")
	var glow_at: int = kinds.find("glow")
	check(glow_at > 0, "a glow slice: %s" % [kinds])
	var before: Array = v._slices[glow_at - 1]["items"].map(func(i): return i["cells"][0])
	var after: Array = []
	for s in v._slices.slice(glow_at + 1):
		if not s["glow"]:
			after.append_array(s["items"].map(func(i): return i["cells"][0]))
	check(Vector2i(1, 1) in before, "the brazier is drawn before its glow")
	check(Vector2i(2, 2) in after, "the wall in front of it after: %s" % [after])
	eq(v._glows.size(), 1)
	v.free()


func test_a_shaded_slice_draws_again_only_when_it_changes() -> void:
	var v := view()
	var still: Dictionary = {}
	for it in v._order:
		if not it.get("group", false) and v.iso_of(v.id_at(it["cells"][0].x, it["cells"][0].y)).get("light") is Dictionary:
			still = it  # a lit piece: its light flickers, its picture does not
			break
	check(not still.is_empty(), "a lit piece on the map")
	var sl := {"glow": false, "shaded": true, "items": [still]}
	var before: String = v._slice_sig(sl)
	v.time += 5.0
	Lighting.flicker(v._lights, v.time)
	eq(v._slice_sig(sl), before, "a flicker is the shader's: nothing to draw again")
	check(v._is_shaded(still), "a piece is lit on the graphics card")
	check(not v._is_shaded({"e": v.player, "cells": []}), "a figure keeps script light")
	v.free()


func test_the_front_door_asks_and_no_steps_back_onto_the_mat() -> void:
	var v := view()
	var mat := Vector2i(v.spawn_cell())
	var door := Vector2i(int(v.full["exit"][0]), int(v.full["exit"][1]))
	eq(door - mat, Vector2i(0, 1), "the mat is just inside the door")
	v.place_player(mat)
	var asked := []
	var said := []
	v.on_exit = func(from: Vector2i): asked.append(from)
	v.on_log = func(t: String): said.append(t)
	check(v.step(0, 1), "onto the front door")
	eq(asked, [mat], "asked once, from the mat")
	v.step_back_from_door(asked[0])
	eq(Vector2i(v.player["x"], v.player["y"]), mat, "back on the mat")
	eq(said, ["You step back onto the mat."])
	v.free()


## Tally's request (8 Dec): walls and floor per room. The Hearth gets a marble floor, the Library stone
## walls; everything else keeps the vault-wide art, and changing one room leaves the other alone.
func test_two_rooms_show_their_own_walls_and_floor() -> void:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var w: Dictionary = ex["body"]
	var base: Dictionary = w["asset_paths"]
	var hearth := base.duplicate()
	for n in ["floor.png", "floor_v1.png", "floor_v2.png"]:
		hearth[n] = "assets/candidates/floor/marble-cream/" + n
	var library := base.duplicate()
	for n in ["wall.png", "wall_left.png", "wall_right.png", "wall_left_door.png", "wall_right_door.png"]:
		library[n] = "assets/candidates/walls/dressed-stone/" + n
	w["room_art"] = {"hearth": hearth, "library": library}
	var v = WorldView.new()
	v.set_world(w, repo().path_join("art"))
	var marble := ["floor", "floor_v1", "floor_v2"].map(func(n): return v.texture("assets/candidates/floor/marble-cream/%s.png" % n))
	check(v.floor_at(39, 3) in marble, "the Hearth's floor is marble")
	eq(v.art_room_at(39, 3), "hearth")
	check(v.floor_at(20, 1) not in marble, "the Library keeps the vault-wide floor")
	eq(v.art_room_at(20, 0), "library", "the Library's far wall looks into the Library")
	check(v.wall_name_at(20, 0).begins_with("library|wall"), v.wall_name_at(20, 0))
	eq(v.art_room_at(16, 5), "library", "the west wall looks east into the Library, not into the wall below it (the Graph Room's rect)")
	check(v.wall_asset_at(20, 0) == v.texture(library[v.wall_name_at(20, 0).get_slice("|", 1) + ".png"]), "stone walls in the Library")
	eq(v.wall_name_at(39, 2), "", "the Hearth's walls stay the vault-wide (drawn) ones")
	w["room_art"] = {"hearth": hearth}
	v.set_world(w, repo().path_join("art"))
	eq(v.wall_name_at(20, 0), "", "the Library back to the vault-wide walls")
	marble = ["floor", "floor_v1", "floor_v2"].map(func(n): return v.texture("assets/candidates/floor/marble-cream/%s.png" % n))  # the art was loaded afresh
	check(v.floor_at(39, 3) in marble, "the Hearth keeps its marble")
	v.free()


## Tally's request (8 Dec): a jamb is drawn as its plain run while its wall is faded (the owner just
## behind it), so the door frame never shows through the wall.
func test_a_faded_wall_draws_no_jamb() -> void:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var w: Dictionary = ex["body"]
	for n in ["wall", "wall_left", "wall_right", "wall_left_door", "wall_right_door"]:
		w["asset_paths"][n + ".png"] = "assets/candidates/walls/dressed-stone/%s.png" % n
	w["assets"] = w["asset_paths"].keys()
	var v = WorldView.new()
	v.set_world(w, repo().path_join("art"))
	var jamb := Vector2i(-1, -1)
	for key in v._wall_variants:
		if str(v._wall_variants[key]).ends_with("_door"):
			var xy: PackedStringArray = key.split(",")
			jamb = Vector2i(int(xy[0]), int(xy[1]))
			break
	check(jamb.x >= 0, "the vault has a jamb")
	check(str(v.wall_drawn_at(jamb.x, jamb.y, false)[0]).ends_with("_door"), "solid: the jamb file")
	var faded: String = v.wall_drawn_at(jamb.x, jamb.y, true)[0]
	check(not faded.ends_with("_door") and faded.begins_with("wall"), "faded: the plain run, %s" % faded)
	eq(v.wall_drawn_at(jamb.x, jamb.y, true)[1], false, "the plain run is never mirrored")
	check(not v._jambs_mirrored.is_empty(), "some doors are on a jamb's left end")
	for key in v._jambs_mirrored:
		var xy: PackedStringArray = key.split(",")
		eq(v.wall_drawn_at(int(xy[0]), int(xy[1]), false)[1], true, "mirrored at %s" % key)
	v.free()


## Tally's bug list (9 Dec, item 1): with a wall set's `_back` files, a jamb whose door side faces
## away draws its `_back` file, never mirrored; the other jambs are as before; faded, the plain run.
func test_a_hidden_side_jamb_draws_its_back_file() -> void:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var w: Dictionary = ex["body"]
	for n in ["wall", "wall_left", "wall_right", "wall_left_door", "wall_right_door", "wall_left_door_back", "wall_right_door_back"]:
		w["asset_paths"][n + ".png"] = "assets/candidates/walls/dressed-stone/%s.png" % n
	w["assets"] = w["asset_paths"].keys()
	var v = WorldView.new()
	v.set_world(w, repo().path_join("art"))
	check(not v._jambs_hidden.is_empty(), "the vault has posts turned away")
	for key in v._jambs_hidden:
		var xy: PackedStringArray = key.split(",")
		var drawn: Array = v.wall_drawn_at(int(xy[0]), int(xy[1]), false)
		check(str(drawn[0]).ends_with("_door_back"), "turned away at %s: %s" % [key, drawn[0]])
		eq(drawn[1], false, "a _back file is never mirrored, %s" % key)
		check(not str(v.wall_drawn_at(int(xy[0]), int(xy[1]), true)[0]).contains("_door"), "faded: the plain run, %s" % key)
	for key in v._wall_variants:
		if str(v._wall_variants[key]).ends_with("_door") and not v._jambs_hidden.has(key):
			var xy: PackedStringArray = key.split(",")
			check(str(v.wall_drawn_at(int(xy[0]), int(xy[1]), false)[0]).ends_with("_door"), "in view at %s: the jamb file" % key)
	v.free()


## Tally's request (8 Dec, item 4): rugs lie flat on the floor, are walked over, draw from their own
## files, and Tally can sit or lie on one. A row of runners east-west, a column north-south.
func test_rugs_lie_flat_and_are_walked_over() -> void:
	const Poses := preload("res://world/poses.gd")
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var w: Dictionary = ex["body"]
	var letter := {}
	for ch in w["legend"]:
		letter[w["legend"][ch]] = ch
	var map: Array = w["map"]
	var put := func(x: int, y: int, id: String):
		var row: String = map[y]
		check(row[x] == ".", "floor at %d,%d for the %s" % [x, y, id])
		map[y] = row.substr(0, x) + letter[id] + row.substr(x + 1)
	var cells := {Vector2i(37, 8): "rug_round", Vector2i(37, 11): "rug_area",
		Vector2i(41, 10): "rug_runner", Vector2i(42, 10): "rug_runner", Vector2i(43, 10): "rug_runner",
		Vector2i(46, 10): "rug_runner_y", Vector2i(46, 11): "rug_runner_y"}
	for c in cells:
		put.call(c.x, c.y, cells[c])
	var v = WorldView.new()
	v.set_world(w, repo().path_join("art"))
	for c in cells:
		eq(v.id_at(c.x, c.y), cells[c])
		check(str(v.iso_of(cells[c]).get("shape", "")) in WorldView.FLAT, "%s is flat" % cells[c])
		check(Walking.walkable(v.world, c.x, c.y), "%s walked over" % cells[c])
		eq(v.asset_id(cells[c]), cells[c], "drawn from its own file")
		check(Poses.can_pose(v.world, c.x, c.y, "sit") and Poses.can_pose(v.world, c.x, c.y, "lie"), "sit or lie on the %s" % cells[c])
	for item in v._order:
		for c in item["cells"]:
			check(not cells.has(c), "a rug in the standing order at %s" % c)
	v.free()
