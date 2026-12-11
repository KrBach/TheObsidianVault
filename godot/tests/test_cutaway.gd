extends "res://tests/test_case.gd"
## world_view.gd _cut_at: only what really hides someone is cut away (OWNER, 8 Dec; everyone, 10 Dec).

const WorldView := preload("res://world/world_view.gd")
const Residents := preload("res://world/residents.gd")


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


## Tally's bug list (9 Dec, item 7): the walls cut away around Tally, Vellum and Brass too, not only
## the owner; someone on another floor cuts nothing here.
func test_walls_cut_away_around_everyone_on_the_floor() -> void:
	var v = WorldView.new()
	var w: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]
	v.residents = Residents.new(w, {"player": {"x": 44, "y": 34}, "tally": {"x": 44, "y": 4}}, 0.0, 1_800_000_000_000.0, 3)
	v.player.merge({"x": 40, "y": 40, "rx": 40.0, "ry": 40.0}, true)
	v.tally.merge({"x": 10, "y": 10, "rx": 10.0, "ry": 10.0, "level": 0}, true)
	v.residents.cat.merge({"x": 20, "y": 10, "rx": 20.0, "ry": 10.0, "level": 0}, true)
	v.residents.brass.merge({"x": 10, "y": 20, "rx": 10.0, "ry": 20.0, "hidden": false}, true)
	check(v._cut_at(11, 11, 56), "a wall in front of Tally")
	check(v._cut_at(21, 11, 56), "a wall in front of Vellum")
	check(v._cut_at(11, 21, 56), "a wall in front of Brass")
	check(not v._cut_at(30, 25, 56), "a wall in front of no one")
	v.residents.brass["hidden"] = true
	check(not v._cut_at(11, 21, 56), "Brass away: his wall stands")
	v.tally["level"] = 1
	check(not v._cut_at(11, 11, 56), "Tally upstairs: nothing cut for them here")
	v.free()


## The ghost of the vault is not hidden behind walls either (its floor only).
func test_walls_cut_away_around_the_ghost() -> void:
	var v = WorldView.new()
	v.player.merge({"x": 40, "y": 40, "rx": 40.0, "ry": 40.0}, true)
	v.tally.merge({"x": 40, "y": 30, "rx": 40.0, "ry": 30.0, "level": 0}, true)
	v.ghost = {"kind": "ghost", "x": 10, "y": 10, "rx": 10.0, "ry": 10.0, "level": 0}
	check(v._cut_at(11, 11, 56), "a wall in front of the ghost")
	v.ghost["level"] = -1
	check(not v._cut_at(11, 11, 56), "a ghost on another floor cuts nothing here")
	v.free()
