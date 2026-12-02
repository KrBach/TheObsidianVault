extends "res://tests/test_case.gd"
## Things standing on furniture (world.on): drawn on the piece's top, lit, and said when inspected.

const WorldView := preload("res://world/world_view.gd")
const Menu := preload("res://world/context_menu.gd")
const View := preload("res://world/view.gd")


func view() -> Node2D:
	var v = WorldView.new()
	v.set_world({"level": 0, "map": ["#####", "#.t.#", "#####"], "legend": {"#": "wall", ".": "floor", "t": "table"},
		"tiles": {"wall": {"solid": true, "iso": {"shape": "block", "h": 56}}, "floor": {"iso": {"shape": "floor"}},
			"table": {"name": "table", "desc": "A plain table.", "solid": true, "surface": {"top": 13}, "iso": {"shape": "box", "h": 13}},
			"small_orb": {"name": "small scrying orb", "desc": "Blue glass.", "place": "surface",
				"iso": {"h": 10, "light": {"color": "#4a8cff", "radius": 2.5, "strength": 0.55, "kind": "pulse", "halo": {"at": 14}}}}},
		"on": [{"x": 2, "y": 1, "level": 0, "item": "small_orb"}, {"x": 1, "y": 1, "level": 3, "item": "small_orb"}]}, "")
	return v


func test_what_stands_on_furniture_is_known_and_lit() -> void:
	var v := view()
	eq(v.on_at(Vector2i(2, 1)), "small_orb")
	eq(v.on_at(Vector2i(1, 1)), "", "another level's is not here")
	eq(v.surface_top(Vector2i(2, 1)), 13.0, "the table's top")
	eq(v.surface_top(Vector2i(1, 1)), -1.0, "the floor has none")
	check(v._lights.any(func(l): return l["kind"] == "pulse" and int(l["x"]) == 2), "the orb's light is a light of the room")
	v.free()


func test_inspecting_the_table_says_what_is_on_it() -> void:
	var v := view()
	eq(Menu.describe(v, Vector2i(2, 1)), "Table. A plain table. On it: a small scrying orb. Blue glass.")
	v.free()


## OWNER's inspect on any cell of a long table names what stands on another of its cells (Tally's test
## report, 1 Dec: the small orb on the map table did not show).
func test_inspecting_any_cell_of_a_long_table_names_what_is_on_it() -> void:
	var v = WorldView.new()
	v.set_world({"level": 0, "map": ["######", "#mmmm#", "#mmmm#", "######"], "legend": {"#": "wall", "m": "map_table"},
		"tiles": {"wall": {"solid": true, "iso": {"shape": "block", "h": 56}},
			"map_table": {"name": "map table", "desc": "Maps.", "solid": true, "surface": {"top": 12},
				"iso": {"shape": "box", "h": 12, "footprint": "map_table"}},
			"small_orb": {"name": "small scrying orb", "desc": "Blue glass.", "place": "surface", "iso": {"h": 10}}},
		"on": [{"x": 4, "y": 2, "level": 0, "item": "small_orb"}]}, "")
	eq(v.piece_cells(Vector2i(1, 1)).size(), 8, "the whole table")
	eq(Menu.describe(v, Vector2i(1, 1)), "Map table. Maps. On it: a small scrying orb.")
	check(Menu.options(v, Vector2i(1, 1))["opts"].any(func(o): return o[1] == "inspect"), "Inspect is offered")
	v.free()


func test_a_right_click_on_the_orb_finds_its_table() -> void:
	var v := view()
	var orb := View.to_screen(2, 1) - Vector2(0, 13 + 6)  # the middle of the orb, drawn on the table's top
	check(View.pick_cell(orb) != Vector2i(2, 1), "the plain pick lands behind the table: %s" % View.pick_cell(orb))
	eq(v.thing_at(orb), Vector2i(2, 1), "the orb's own cell")
	var floor_pt := View.to_screen(1, 1)
	eq(v.thing_at(floor_pt), Vector2i(1, 1), "the floor beside it as before")
	v.free()
