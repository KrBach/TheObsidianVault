extends "res://tests/test_case.gd"
## world/view.gd, against the same cases as tests/test_view.py runs on the old browser client's view.js.

const View := preload("res://world/view.gd")

# A small room: a three-cell desk (e d e) at y=5, x=5..7, and a couch at (2, 2).
const MAP := ["##########", "#........#", "#.c......#", "#........#", "#........#",
		"#....ede.#", "#........#", "#........#", "##########"]
const LEGEND := {"#": "wall", ".": "floor", "e": "desk_side", "d": "desk", "c": "couch"}
const FP := {"desk": "desk", "desk_side": "desk", "couch": "couch"}


func groups() -> Dictionary:
	return View.footprints(MAP, LEGEND, func(id): return FP.get(id, ""))


func order() -> Array:
	var g := groups()
	var items := []
	var seen := []
	for y in MAP.size():
		for x in MAP[y].length():
			var id: String = LEGEND[MAP[y][x]]
			if id == "floor":
				continue
			var key := "%d,%d" % [x, y]
			if g.has(key):
				var box: Dictionary = g[key]
				if seen.has(box):
					continue
				seen.append(box)
				items.append({"name": "couch" if id == "couch" else "desk", "depth": box["x0"] + box["y0"], "x": box["x0"], "group": true, "box": box})
			else:
				items.append({"name": "%s@%d,%d" % [id, x, y], "depth": x + y, "x": x, "box": View.cell_box(x, y)})
	var fig := func(name, x, y): return {"name": name, "depth": x + y + 0.5, "x": x, "figure": true, "box": View.cell_box(x, y)}
	items.append_array([fig.call("behind", 7, 4), fig.call("front", 5, 6), fig.call("sitter", 2, 2)])
	return View.depth_order(items).map(func(i): return i["name"])


func test_touching_cells_of_one_footprint_are_one_box() -> void:
	var g := groups()
	var box: Dictionary = g["6,5"]
	eq([box["x0"], box["y0"], box["x1"], box["y1"]], [5, 5, 8, 6], "desk box")
	eq(box["cells"].size(), 3, "desk cells")
	check(g["5,5"] == box and g["7,5"] == box, "all three cells share the box")
	check(not g.has("1,1"), "floor has no footprint")
	eq(g["2,2"]["cells"].size(), 1, "couch cells")


func test_a_figure_behind_one_end_is_drawn_before_the_whole_desk() -> void:
	var o := order()
	check(o.find("behind") < o.find("desk"), "behind before desk: %s" % [o])


func test_a_figure_in_front_of_the_other_end_is_drawn_after_it() -> void:
	var o := order()
	check(o.find("front") > o.find("desk"), "front after desk")


func test_someone_sitting_on_furniture_is_drawn_on_top_of_it() -> void:
	var o := order()
	check(o.find("sitter") > o.find("couch"), "sitter after couch")


func test_single_tiles_keep_their_order() -> void:
	var walls := order().filter(func(n): return n.begins_with("wall@"))
	var by_depth := []
	for y in MAP.size():
		for x in MAP[y].length():
			if MAP[y][x] == "#":
				by_depth.append([x + y, x, "wall@%d,%d" % [x, y]])
	by_depth.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	eq(walls, by_depth.map(func(e): return e[2]))


func test_screen_and_pick_round_trip() -> void:
	for cell in [Vector2i(0, 0), Vector2i(3, 7), Vector2i(26, 13), Vector2i(10, 2)]:
		eq(View.pick_cell(View.to_screen(cell.x, cell.y)), cell, "cell %s" % cell)
		eq(View.pick_cell(View.to_screen(cell.x, cell.y) + Vector2(20, 4)), cell, "inside the diamond")
	eq(View.to_screen(1, 0), Vector2(32, 16))


func test_zoom_is_whole_steps() -> void:
	eq(View.default_zoom(960, 540), 1)
	eq(View.default_zoom(1920, 1080), 2)
	eq(View.default_zoom(5000, 5000), 4)
	eq(View.clamp_zoom(2.6), 3)
	eq(View.clamp_zoom(0), 1)


func test_cell_hash_matches_the_browser() -> void:
	var Palette = load("res://world/palette.gd")
	# from hash() in the old browser client's iso.js, run in macOS's JavaScript runner
	var cases := [[0, 0, 0.0], [1, 0, 0.508124460584513], [0, 1, 0.7682745563258125], [5, 7, 0.9253860057623559],
			[26, 13, 0.2567515806892774], [82, 14, 0.51400128507847], [13, 250, 0.7867130950993656],
			[3, 1001, 0.12418591839358814]]
	for c in cases:
		check(absf(Palette.cell_hash(c[0], c[1]) - c[2]) < 1e-12, "hash(%d, %d) = %s, browser %s" % [c[0], c[1], Palette.cell_hash(c[0], c[1]), c[2]])


func test_palette_names_and_hex() -> void:
	var Palette = load("res://world/palette.gd")
	eq(Palette.col("ember"), Color("#ff6a12"))
	eq(Palette.col("#141a28"), Color("#141a28"))
	eq(Palette.col("nonsense"), Color("#ff00ff"))


## A run of shelves (one footprint, x 2..7 at y 4) with an orb behind its far end (7, 3) and a candle in
## front of its near end (3, 5): the run must come after the orb and before the candle, though the
## candle's depth (8) is lower than the orb's (10). The old insertion could not do both and left the
## run first, under both (OWNER's screenshot of the Archive, 1 Dec). As tests/test_view.py.
func test_a_long_run_goes_between_things_at_its_two_ends() -> void:
	var run := {"x0": 2, "y0": 4, "x1": 8, "y1": 5}
	var items := [
		{"name": "shelves", "depth": 6, "x": 2, "group": true, "box": run},
		{"name": "orb", "depth": 10, "x": 7, "box": View.cell_box(7, 3)},
		{"name": "candle", "depth": 8, "x": 3, "box": View.cell_box(3, 5)},
		{"name": "chair", "depth": 2, "x": 1, "box": View.cell_box(1, 1)},
	]
	var o: Array = View.depth_order(items).map(func(i): return i["name"])
	check(o.find("orb") < o.find("shelves") and o.find("shelves") < o.find("candle"), "orb, shelves, candle: %s" % [o])
	eq(o[0], "chair", "the rest keeps its depth order")
