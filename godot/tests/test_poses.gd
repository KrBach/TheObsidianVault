extends "res://tests/test_case.gd"
## world/poses.gd and Tally's settling in world/tally_mind.gd, against the recorded world.

const Poses := preload("res://world/poses.gd")
const TallyMind := preload("res://world/tally_mind.gd")


func world() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]


func mind() -> RefCounted:
	var w := world()
	w["status"]["tick_minutes"] = 6.0  # no scripted round
	return TallyMind.new(w, {"x": 26, "y": 3, "rx": 26.0, "ry": 3.0}, {"x": 26, "y": 13, "rx": 26.0, "ry": 13.0}, 7)


func walk(m: RefCounted, from_ms: float, steps: int) -> float:
	var now := from_ms
	for i in steps:
		now += TallyMind.STEP_MS
		m.tick(now)
	return now


func test_furniture_says_what_fits_on_it() -> void:
	var w := world()
	check(Poses.can_pose(w, 22, 3, "sit"), "sit on a chair")
	check(not Poses.can_pose(w, 22, 3, "lie"), "but not lie on it")
	check(Poses.can_pose(w, 20, 4, "lie"), "lie on the couch")
	check(not Poses.can_pose(w, 20, 4, "walk"), "no walking on a couch")
	check(Vector2i(47, 2) in Poses.rest_tiles(w, "lie", "hammock"), "the hammock by kind")
	check(not Poses.rest_tiles(w, "sit", "floor").is_empty(), "bare floor takes sitting")
	eq(Poses.pose_on(w, 20, 4, "lie"), {"how": "lie", "h": 7.0, "floor": false})


func test_a_place_is_named_as_in_the_browser() -> void:
	var w := world()
	eq(Poses.pose_text(w, {"x": 22, "y": 3, "pose": {"how": "sit"}}), "sitting in the chair by the still pool")
	eq(Poses.pose_text(w, {"x": 20, "y": 4, "pose": {"how": "lie"}}), "lying on the couch by the still pool")
	eq(Poses.pose_text(w, {"x": 20, "y": 4, "pose": {}}), "", "standing")


func test_settle_walks_to_a_seat_and_sits() -> void:
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "sit", "why": "to read"}, 1000)
	walk(m, 1000, 60)
	eq(m.pose_how(), "sit", "seated on arrival")
	check(Poses.can_pose(m.world, m.cell().x, m.cell().y, "sit") and m.cell() != Vector2i(26, 3), "on a seat: %s" % m.cell())
	check(m.doing_text().begins_with("sitting "), m.doing_text())
	eq(m.snapshot(0, 0)["pose"], "sit", "saved with the pose")


func test_settling_again_without_a_place_moves_on() -> void:
	# Tally's wishlist (2026-11-30): settle without a place while already seated did not move them.
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "sit"}, 1000)
	var now := walk(m, 1000, 60)
	var first: Vector2i = m.cell()
	m.apply_intent({"kind": "settle", "how": "sit", "why": "somewhere else"}, now)
	walk(m, now, 120)
	check(m.cell() != first, "moved from %s" % first)
	eq(m.pose_how(), "sit", "and sat again")


func test_settle_at_a_place_lies_down_there_and_a_step_clears_it() -> void:
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "lie", "at": [20, 4], "name": "on the couch by the still pool"}, 1000)
	var now := walk(m, 1000, 80)
	eq(m.cell(), Vector2i(20, 4))
	eq(m.pose_how(), "lie")
	m.apply_intent({"kind": "go", "at": [9, 4], "name": "to the Library"}, now)
	walk(m, now, 2)
	eq(m.pose_how(), "", "up and walking")


func test_lying_where_only_sitting_fits_sits_instead() -> void:
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "lie", "at": [22, 3]}, 1000)
	walk(m, 1000, 60)
	check(m.pose_how() != "", "settled somewhere near the chair: %s" % m.cell())


func test_a_check_in_rest_settles_and_a_save_restores_the_pose() -> void:
	var m := mind()
	m.apply_tick({"go": "stay", "rest": "lie", "why": "a nap"}, 1000)
	walk(m, 1000, 80)
	eq(m.pose_how(), "lie", "lying down after the check-in")
	var saved: Dictionary = m.snapshot(100000, 0)
	var again := mind()
	again.tally["x"] = saved["x"]
	again.tally["y"] = saved["y"]
	again.restore(saved, 0, 0)
	eq(again.pose_how(), "lie", "still lying after a restart")
