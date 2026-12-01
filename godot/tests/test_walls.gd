extends "res://tests/test_case.gd"
## world/walls.gd: each wall cell's piece by its neighbours (sprites.js wallVariant).

const Walls := preload("res://world/walls.gd")
const LEGEND := {"#": "wall", "+": "door", ".": "floor"}


func v(rows: Array) -> String:
	return Walls.variant(rows, LEGEND, 1, 1)  # the middle cell of a 3 × 3


func test_runs_corners_and_ends() -> void:
	eq(v([".#.", ".#.", ".#."]), "wall_left", "N and S: along y")
	eq(v(["...", "###", "..."]), "wall_right", "E and W: along x")
	eq(v(["...", ".##", ".#."]), "wall_corner_inner", "S and E")
	eq(v([".#.", "##.", "..."]), "wall_corner_outer", "N and W")
	eq(v([".#.", ".##", "..."]), "wall_corner_left", "N and E")
	eq(v(["...", "##.", ".#."]), "wall_corner_right", "S and W")
	eq(v(["...", ".#.", "..."]), "wall_pillar")
	eq(v(["...", ".##", "..."]), "wall_end")


func test_doors_tees_and_crosses() -> void:
	eq(v(["...", "+##", "..."]), "wall_right_door", "a door on one side: the jamb")
	eq(v([".+.", ".#.", ".#."]), "wall_left_door")
	eq(v([".#.", "###", "..."]), "wall_tee_ne", "the arm opposite the missing S points up-right")
	eq(v([".#.", "###", ".#."]), "wall_cross")


func test_a_jamb_falls_back_to_its_run_then_the_wall() -> void:
	eq(Walls.chain("wall_left_door"), ["wall_left_door", "wall_left", "wall"])
	eq(Walls.chain("wall_corner_inner"), ["wall_corner_inner", "wall"])
	eq(Walls.chain("wall"), ["wall"])


func test_the_recorded_world_has_every_wall_named() -> void:
	var w = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]
	var all := Walls.all(w)
	check(all.size() > 100, "many walls: %d" % all.size())
	check(all.values().all(func(n): return n in Walls.VARIANTS), "only known pieces")
