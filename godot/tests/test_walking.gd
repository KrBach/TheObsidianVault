extends "res://tests/test_case.gd"
## world/walking.gd: walkable cells, the shortest path, and frame-rate-free easing.

const Walking := preload("res://world/walking.gd")

const WORLD := {
	"map": ["#####", "#...#", "#.#.#", "#...#", "#####"],
	"legend": {"#": "wall", ".": "floor"},
	"tiles": {"wall": {"solid": true}, "floor": {"solid": false}},
}


func open_cell(c: Vector2i) -> bool:
	return Walking.walkable(WORLD, c.x, c.y)


func test_walls_and_the_edge_are_not_walkable() -> void:
	check(Walking.walkable(WORLD, 1, 1), "floor")
	check(not Walking.walkable(WORLD, 0, 0), "wall")
	check(not Walking.walkable(WORLD, 2, 2), "the pillar")
	check(not Walking.walkable(WORLD, 9, 9), "off the map")
	check(not Walking.walkable(WORLD, 1, 1, [Vector2i(1, 1)]), "someone stands there")


func test_shortest_path_goes_round_the_pillar() -> void:
	var path = Walking.bfs(Vector2i(1, 1), [Vector2i(3, 3)], open_cell)
	eq(path.size(), 4, "four steps round the pillar")
	eq(path[-1], Vector2i(3, 3))
	for i in path.size():
		var from: Vector2i = Vector2i(1, 1) if i == 0 else path[i - 1]
		eq(absi(path[i].x - from.x) + absi(path[i].y - from.y), 1, "straight steps")
		check(open_cell(path[i]), "every step walkable")


func test_already_there_and_no_way() -> void:
	eq(Walking.bfs(Vector2i(1, 1), [Vector2i(1, 1)], open_cell), [])
	eq(Walking.bfs(Vector2i(1, 1), [Vector2i(2, 2)], open_cell), null, "the pillar cannot be reached")


func test_easing_does_not_depend_on_the_frame_rate() -> void:
	var at60 := 0.0
	for i in 60:
		at60 = Walking.ease(at60, 1.0, 0.35, 1.0 / 60.0)
	var at30 := 0.0
	for i in 30:
		at30 = Walking.ease(at30, 1.0, 0.35, 1.0 / 30.0)
	check(absf(at60 - at30) < 1e-6, "one second at 60 and 30 fps lands at the same place")
	check(absf(Walking.ease(0.0, 1.0, 0.35, 1.0 / 60.0) - 0.35) < 1e-6, "one frame at 60 fps is the browser's step")


## Tally's 8 Dec item 15: a figure glides between cells at a steady pace (one cell per step), not a
## quick ease and a wait, so a walk has no visible steps; far jumps snap.
func test_a_figure_glides_one_cell_per_step_at_a_steady_pace() -> void:
	var e := {"x": 1, "y": 0, "rx": 0.0, "ry": 0.0}
	var speeds := []
	var last := 0.0
	for i in 10:  # ten frames of a 380 ms step at 60 fps cover about 0.44 of the cell, evenly
		Walking.glide(e, 380.0, 1.0 / 60.0)
		speeds.append(snappedf(e["rx"] - last, 0.0001))
		last = e["rx"]
	check(speeds.all(func(v): return absf(v - speeds[0]) < 0.0002), "steady: %s" % [speeds])
	check(absf(e["rx"] - 10.0 / 60.0 * 1000.0 / 380.0) < 0.001, "one cell per step: %f" % e["rx"])
	check(e["moving"], "still on its way")
	for i in 30:
		Walking.glide(e, 380.0, 1.0 / 60.0)
	eq(e["rx"], 1.0, "arrives exactly")
	check(not e["moving"], "and stops")
	e.merge({"x": 9, "y": 4}, true)
	Walking.glide(e, 380.0, 1.0 / 60.0)
	eq(Vector2(e["rx"], e["ry"]), Vector2(9, 4), "a far jump is put there at once")


## Characters (docs/tile-spec.md): a figure turns towards each step and keeps that facing when it stops.
func test_a_figure_faces_the_way_it_steps_on_screen() -> void:
	eq(Walking.facing(Vector2(1, 0)), "south-east", "+x goes down-right on screen")
	eq(Walking.facing(Vector2(0, -1)), "north-east", "-y goes up-right")
	eq(Walking.facing(Vector2(1, 1)), "south", "both together straight down")
	eq(Walking.facing(Vector2(-1, 1)), "west", "and across to the left")
	var e := {"x": 1, "y": 0, "rx": 0.0, "ry": 0.0}
	for i in 40:
		Walking.glide(e, 300.0, 1.0 / 60.0)
	eq(e["facing"], "south-east", "turned towards the step")
	check(not e["moving"], "arrived, and still facing that way")
