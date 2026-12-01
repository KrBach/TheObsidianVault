extends "res://tests/test_case.gd"
## The cat on laps (world/residents.gd; denizens.js laps, cat.py lap_odds and stays_on_lap).

const Residents := preload("res://world/residents.gd")
const CLOCK := 1_800_000_000_000.0

var said := []
var tally := {"x": 22, "y": 3, "moving": false, "pose": {"how": "sit", "h": 9.0, "floor": false}}  # the chair by the pool
var player := {"x": 26, "y": 13, "moving": false, "pose": {}}


func make() -> RefCounted:
	var w: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]
	var r = Residents.new(w, {"player": player, "tally": tally}, 0.0, CLOCK, 5)
	said = []
	r.on_log = func(t: String): said.append(t)
	r.set_affinity({"affinity": {"owner": 0.1, "tally": 0.9}, "lap_odds": {"owner": 0.0, "tally": 1.0}, "hop_down_text": "Vellum hops down, offended."})
	r.cat["mood"] = "sleepy"
	return r


func test_a_sleepy_fond_cat_takes_the_lap_of_someone_sitting() -> void:
	var r := make()
	eq(r.lap_target(), {"at": Vector2i(22, 3), "lap": "tally", "sleep": true}, "Tally sits, and it is fond of them")
	r.cat.merge({"x": 22, "y": 3, "goal": {"at": Vector2i(22, 3), "lap": "tally", "sleep": true}}, true)
	r.arrive(0.0)
	eq(r.cat["lap"], "tally")
	check(r.cat["sleeping"], "asleep on the lap")
	eq(r.cat["lift"], 9 + Residents.LAP_LIFT, "on the knees, above the seat")
	eq(r.where_word(), "on Tally's lap")
	eq(r.snapshot()["lap"], "tally")
	check(r.cat_text(Vector2i(22, 3), CLOCK).contains("asleep on your lap"), r.cat_text(Vector2i(22, 3), CLOCK))


func test_standing_up_tips_it_off_offended() -> void:
	var r := make()
	r.cat.merge({"x": 22, "y": 3, "goal": {"at": Vector2i(22, 3), "lap": "tally", "sleep": true}}, true)
	r.arrive(0.0)
	player.merge({"x": 23, "y": 5}, true)  # in the same room: the huff is heard (only then, or on OWNER's lap)
	tally["pose"] = {}
	r.cat_step(150.0, CLOCK, false)
	eq(r.cat["lap"], "")
	check(r.cat_cell() != Vector2i(22, 3), "off Tally's cell")
	eq(said, ["Vellum hops down, offended."])
	tally["pose"] = {"how": "sit", "h": 9.0, "floor": false}
	player.merge({"x": 26, "y": 13}, true)


func test_nobody_standing_gets_a_cat_on_them() -> void:
	var r := make()
	tally["pose"] = {}
	eq(r.lap_target(), null)
	tally["pose"] = {"how": "sit", "h": 9.0, "floor": false}
	r.set_affinity({"affinity": {"owner": 0.0, "tally": 0.0}, "lap_odds": {"owner": 0.0, "tally": 0.0}})
	eq(r.lap_target(), null, "never when the odds are nil")


func test_a_saved_lap_wakes_beside_it() -> void:
	var r := make()
	check(r.restore({"x": 22, "y": 3, "mood": "sleepy", "asleep": true, "lap": "tally"}, 0.0), "restored")
	check(r.cat_cell() != Vector2i(22, 3), "beside, not on, where the lap was")
	check(not r.cat["sleeping"], "awake")
