extends "res://tests/test_case.gd"
## Tally's paintings on the walls (atelier.py): known by their wall cell, and named when inspected.

const WorldView := preload("res://world/world_view.gd")
const Menu := preload("res://world/context_menu.gd")
const PaintingView := preload("res://ui/painting_view.gd")
const View := preload("res://world/view.gd")


func test_a_painting_on_a_wall_is_known_and_named() -> void:
	var v = WorldView.new()
	v.set_world({"level": 0, "map": ["#####", "#...#", "#####"], "legend": {"#": "wall", ".": "floor"},
		"tiles": {"wall": {"name": "obsidian wall", "desc": "Black glass.", "solid": true, "iso": {"shape": "block", "h": 56}},
			"floor": {"iso": {"shape": "floor"}}},
		"paintings": [{"id": "p1", "caption": "The first night shift", "date": "2026-12-02", "at": [2, 0], "level": 0, "face": "south"},
			{"id": "p2", "caption": "Elsewhere", "date": "2026-12-02", "at": [1, 0], "level": -1, "face": "south"}]}, "")
	eq(v.painting_at(Vector2i(2, 0)).get("id"), "p1")
	check(v.painting_at(Vector2i(1, 0)).is_empty(), "another level's is not on this wall")
	eq(Menu.describe(v, Vector2i(2, 0)), "A painting: 'The first night shift', painted 2026-12-02.")
	eq(Menu.describe(v, Vector2i(3, 0)), "Obsidian wall. Black glass.", "a bare wall as before")
	var labels: Array = Menu.options(v, Vector2i(2, 0))["opts"].map(func(o): return o[0])
	check("Look at the painting" in labels, str(labels))
	check(not "Look at the painting" in Menu.options(v, Vector2i(3, 0))["opts"].map(func(o): return o[0]), "not on a bare wall")
	v.free()


func test_a_painting_opens_large_in_whole_steps() -> void:
	eq(PaintingView.scale_for(Vector2(64, 64)), 6, "64 px: six times, 384 px")
	eq(PaintingView.scale_for(Vector2(128, 96)), 3)
	eq(PaintingView.scale_for(Vector2(800, 600)), 1, "never smaller than itself")


## Found live 2 Dec: in the Atelier (level 1) a right-click on Tally's painting offered only the wall.
## A painting is drawn up its wall's face, so the click lands on the cell behind; thing_at knows the frame.
func test_a_painting_on_an_upper_or_lower_floor_heads_the_menu() -> void:
	var v = WorldView.new()
	var map := ["#####", "#...#", "#...#", "#####"]
	v.set_world({"level": 0, "map": map, "legend": {"#": "wall", ".": "floor"},
		"tiles": {"wall": {"name": "obsidian wall", "desc": "Black glass.", "solid": true, "iso": {"shape": "block", "h": 56}},
			"floor": {"iso": {"shape": "floor"}}},
		"levels": [{"level": 1, "name": "The Atelier", "map": map}, {"level": -1, "name": "The Cellar", "map": map}],
		"paintings": [{"id": "up", "caption": "The day the Atelier opened", "date": "2026-12-02", "at": [0, 1], "level": 1, "face": "east"},
			{"id": "down", "caption": "Below", "date": "2026-12-02", "at": [2, 0], "level": -1, "face": "south"}]}, "")
	check(v.painting_at(Vector2i(0, 1)).is_empty(), "the ground floor has neither")
	for want in [[1, Vector2i(0, 1), "up", "The day the Atelier opened"], [-1, Vector2i(2, 0), "down", "Below"]]:
		v.show_level(want[0])
		var cell: Vector2i = want[1]
		eq(v.painting_at(cell).get("id"), want[2], "level %d" % want[0])
		var frame: PackedVector2Array = v.painting_frame(cell)
		var mid := Vector2.ZERO
		for pt in frame:
			mid += pt / frame.size()
		check(View.pick_cell(mid) != cell, "the plain pick lands behind the painting: %s" % View.pick_cell(mid))
		eq(v.thing_at(mid), cell, "a click on the painting means it, level %d" % want[0])
		var m: Dictionary = Menu.options(v, v.thing_at(mid))
		eq(m["head"], "A painting: '%s'" % want[3])
		var labels: Array = m["opts"].map(func(o): return o[0])
		check("Look at the painting" in labels and "Inspect the painting" in labels, str(labels))
	v.show_level(1)
	check(v.thing_at(v.painting_frame(Vector2i(0, 1))[0] + Vector2(0, 200)) != Vector2i(0, 1), "a click far below is not the painting")
	v.free()
