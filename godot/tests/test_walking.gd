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
