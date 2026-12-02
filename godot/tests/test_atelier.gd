extends "res://tests/test_case.gd"
## Tally's paintings on the walls (atelier.py): known by their wall cell, and named when inspected.

const WorldView := preload("res://world/world_view.gd")
const Menu := preload("res://world/context_menu.gd")
const PaintingView := preload("res://ui/painting_view.gd")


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
