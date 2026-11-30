extends "res://tests/test_case.gd"
## world/world_view.gd against the recorded world (tests/api_examples/world_owner.json).

const WorldView := preload("res://world/world_view.gd")


func view() -> Node2D:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var v = WorldView.new()
	v.set_world(ex["body"], repo().path_join("web"))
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
	check(v.sprite_for("desk")[0] != null, "desk sprite loads from web/sprites/")
	v.free()


func test_floor_art_comes_from_the_drop_in_files() -> void:
	var v := view()
	var base: Texture2D = v.asset("floor")
	check(base != null, "web/assets/floor.png loads")
	var seen := {}
	for y in 12:
		for x in 12:
			seen[v.floor_at(x, y)] = true
	check(seen.size() >= 2, "floor variety: %d different textures" % seen.size())
	check(seen.has(base), "the plain floor is among them")
	v.free()
