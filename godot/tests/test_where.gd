extends "res://tests/test_case.gd"
## The owner's exact tile and level in Tally's game-state line (Tally's wishlist: "Owner's tile in game_state").

const Main := preload("res://main.gd")


func test_a_tile_names_its_cell_and_level() -> void:
	eq(Main.tile_text({"x": 29, "y": 11}), "at (29,11), level 0 (the ground floor)")
	eq(Main.tile_text({"x": 3, "y": 4, "level": -1}), "at (3,4), level -1", "no ground-floor name off the ground floor")


func test_distance_is_counted_in_eight_way_steps() -> void:
	eq(Main.apart_text({"x": 5, "y": 5}, {"x": 6, "y": 6}), "next to you", "a diagonal neighbour")
	eq(Main.apart_text({"x": 5, "y": 5}, {"x": 5, "y": 5}), "next to you")
	eq(Main.apart_text({"x": 29, "y": 11}, {"x": 26, "y": 3}), "8 steps from you")
