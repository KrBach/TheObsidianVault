extends "res://tests/test_case.gd"
## world_view.gd _cut_at: only what really hides the owner is cut away (Kristian, 8 Dec).

const WorldView := preload("res://world/world_view.gd")


func test_only_tall_things_overlapping_the_owner_are_cut() -> void:
	var v = WorldView.new()
	v.player.merge({"x": 10, "y": 10, "rx": 10.0, "ry": 10.0}, true)
	check(v._cut_at(11, 11, 56), "a wall straight in front")
	check(v._cut_at(12, 11, 56), "a wall in front, half a cell to the side")
	check(v._cut_at(12, 12, 56), "two cells straight down the screen its top still reaches over the feet")
	check(not v._cut_at(13, 13, 56), "three cells down its top is below the feet")
	check(not v._cut_at(14, 11, 56), "two cells to the side it covers nothing (the old cone cut it)")
	check(not v._cut_at(11, 11, 14), "low things never")
	check(not v._cut_at(9, 9, 56), "nor anything behind")
	v.free()
