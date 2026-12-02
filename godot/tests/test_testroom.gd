extends "res://tests/test_case.gd"
## The test room: ui/testroom.gd's list and world_view.gd's samples (the old browser client's testroom.js, iso.js).

const WorldView := preload("res://world/world_view.gd")
const TestRoom := preload("res://ui/testroom.gd")


func view() -> Node2D:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var v = WorldView.new()
	v.set_world(ex["body"], repo().path_join("art"))
	return v


func test_tiles_with_a_file_come_first() -> void:
	var v := view()
	var list: Array = TestRoom.choices(v.world)
	var with_file: Array = list.filter(func(c): return "(file:" in c[1])
	check(not with_file.is_empty(), "the floor has files")
	eq(list.slice(0, with_file.size()), with_file, "files first")
	check(list.any(func(c): return c[0] == "floor_glint" and c[1].ends_with("+ floor_glint_glow.png)")), "the glint's mask is named")
	v.free()


func test_four_lights_and_a_third_column_for_a_mask() -> void:
	var v := view()
	var lights: Array = v.sample_lights()
	eq(lights.map(func(l): return l[0]), ["dark", "bright", "dark, by a fire", "bright, by a fire"])
	check(lights[2][1].x > lights[0][1].x, "a fire warms the dark")
	eq(v.sample_columns("floor_glint").size(), 3, "file, file without glow, current")
	eq(v.sample_columns("bell").size(), 2, "no file: file and current")
	v.free()


func test_the_picture_holds_every_zoom() -> void:
	var v := view()
	var size: Vector2 = v.sample_size("floor_glint")
	var cell: Vector2 = v.sample_cell("floor_glint")
	eq(size.x, 4 * 3 * cell.x * 4)
	check(size.y > cell.y * 10, str(size))
	v.free()
