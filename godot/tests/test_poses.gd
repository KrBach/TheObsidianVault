extends "res://tests/test_case.gd"
## world/poses.gd and Tally's settling in world/tally_mind.gd, against the recorded world.

const Poses := preload("res://world/poses.gd")
const TallyMind := preload("res://world/tally_mind.gd")


func world() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]


func mind() -> RefCounted:
	var w := world()
	w["status"]["tick_minutes"] = 6.0  # no scripted round
	return TallyMind.new(w, {"x": 44, "y": 4, "rx": 44.0, "ry": 4.0}, {"x": 44, "y": 34, "rx": 44.0, "ry": 34.0}, 7)


func walk(m: RefCounted, from_ms: float, steps: int) -> float:
	var now := from_ms
	for i in steps:
		now += TallyMind.STEP_MS
		m.tick(now)
	return now


func test_furniture_says_what_fits_on_it() -> void:
	var w := world()
	check(Poses.can_pose(w, 49, 14, "sit"), "sit on a chair")
	check(not Poses.can_pose(w, 49, 14, "lie"), "but not lie on it")
	check(Poses.can_pose(w, 39, 14, "lie"), "lie on the couch")
	check(not Poses.can_pose(w, 39, 14, "walk"), "no walking on a couch")
	check(Vector2i(14, 8) in Poses.rest_tiles(w, "lie", "hammock"), "the hammock by kind")
	check(not Poses.rest_tiles(w, "sit", "floor").is_empty(), "bare floor takes sitting")
	eq(Poses.pose_on(w, 39, 14, "lie"), {"how": "lie", "h": 7.0, "floor": false})


func test_a_place_is_named_as_in_the_browser() -> void:
	var w := world()
	eq(Poses.pose_text(w, {"x": 49, "y": 14, "pose": {"how": "sit"}}), "sitting in the chair by the still pool")
	eq(Poses.pose_text(w, {"x": 39, "y": 14, "pose": {"how": "lie"}}), "lying on the couch by the still pool")
	eq(Poses.pose_text(w, {"x": 39, "y": 14, "pose": {}}), "", "standing")


func test_settle_walks_to_a_seat_and_sits() -> void:
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "sit", "why": "to read"}, 1000)
	walk(m, 1000, 60)
	eq(m.pose_how(), "sit", "seated on arrival")
	check(Poses.can_pose(m.world, m.cell().x, m.cell().y, "sit") and m.cell() != Vector2i(44, 4), "on a seat: %s" % m.cell())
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
	m.apply_intent({"kind": "settle", "how": "lie", "at": [39, 14], "name": "on the couch by the still pool"}, 1000)
	var now := walk(m, 1000, 80)
	eq(m.cell(), Vector2i(39, 14))
	eq(m.pose_how(), "lie")
	m.apply_intent({"kind": "go", "at": [23, 6], "name": "to the Library"}, now)
	walk(m, now, 2)
	eq(m.pose_how(), "", "up and walking")


func test_lying_where_only_sitting_fits_sits_instead() -> void:
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "lie", "at": [49, 14]}, 1000)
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


## Tally's request (8 Dec): Tally stood at the desk, placed a chair there and settled (sit, item chair, no
## place), and sat in the chair by the pool: the settle came before the new map. With the chair on the
## map (main.gd now holds an intent until the changed room is loaded), the chair underfoot is the nearest.
func test_a_chair_placed_underfoot_is_the_one_settled_in() -> void:
	var m := mind()
	var w := world()
	w["status"]["tick_minutes"] = 6.0
	var row: String = w["map"][4]
	w["map"][4] = row.substr(0, 44) + "H" + row.substr(45)  # a chair_ne where Tally stands
	eq(w["legend"]["H"], "chair_ne")
	m.set_world(w)
	m.apply_intent({"kind": "settle", "how": "sit", "item": "chair", "why": "trying the new chair"}, 1000)
	walk(m, 1000, 20)
	eq(m.cell(), Vector2i(44, 4), "in the chair underfoot")
	eq(m.pose_how(), "sit")


## Tally's 8 Dec item 14: Tally sat in a chair, cleared it, and was drawn half there, still "sitting";
## walk_with_owner did not stand them up. Now a cleared seat stands them, and a follow ends a settle.
func test_clearing_the_seat_stands_tally_and_follow_ends_a_settle() -> void:
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "sit", "item": "chair", "why": "to read"}, 1000)
	var now := walk(m, 1000, 60)
	eq(m.pose_how(), "sit", "seated")
	var c: Vector2i = m.cell()
	var w: Dictionary = m.world.duplicate(true)
	var row: String = w["map"][c.y]
	w["map"][c.y] = row.substr(0, c.x) + "." + row.substr(c.x + 1)  # clear_furniture on the chair
	m.set_world(w)
	eq(m.pose_how(), "", "the chair went, so Tally stands")
	m.set_pose("sit")  # sat on the bare floor where the chair was
	eq(m.pose_how(), "sit")
	m.player.merge({"x": c.x + 1, "y": c.y, "rx": float(c.x + 1), "ry": float(c.y)}, true)  # the owner right beside
	m.apply_intent({"kind": "follow", "why": "walk with me"}, now)
	eq(m.pose_how(), "", "walk_with_owner stands Tally up even with no step to take")


func test_a_change_elsewhere_leaves_a_sitter_seated() -> void:
	var m := mind()
	m.apply_intent({"kind": "settle", "how": "sit", "item": "chair", "why": "to read"}, 1000)
	walk(m, 1000, 60)
	var w: Dictionary = m.world.duplicate(true)
	var row: String = w["map"][10]
	w["map"][10] = row.substr(0, 37) + "r" + row.substr(38)  # a rug laid across the room
	m.set_world(w)
	eq(m.pose_how(), "sit", "still seated")
	check(TallyMind.still_posed(m.world, m.tally), "the pose still fits")
