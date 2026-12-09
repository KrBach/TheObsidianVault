extends "res://tests/test_case.gd"
## world/tally_mind.gd against the recorded world, with time passed in by hand.

const TallyMind := preload("res://world/tally_mind.gd")


func mind(ticks_on: bool = false) -> RefCounted:
	var w: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]
	w["status"]["tick_minutes"] = 6.0 if ticks_on else 0.0
	var t := {"x": 44, "y": 4, "rx": 44.0, "ry": 4.0}
	var p := {"x": 44, "y": 34, "rx": 44.0, "ry": 34.0}  # the front door, far from Tally
	return TallyMind.new(w, t, p, 7)


func walk(m: RefCounted, from_ms: float, steps: int) -> float:
	var now := from_ms
	for i in steps:
		now += TallyMind.STEP_MS
		m.tick(now)
	return now


func test_with_ticks_off_tally_walks_the_round() -> void:
	var m := mind(false)
	m.wait_until = 0
	walk(m, 1000, 3)
	check(not m.path.is_empty() or m.cell() != Vector2i(44, 4), "set off on the round")
	eq(m.doing["why"], TallyMind.DEFAULT_ROUND, "and says it is not their choice")


func test_with_ticks_on_tally_stays_until_they_choose() -> void:
	var m := mind(true)
	walk(m, 1000, 40)
	eq(m.cell(), Vector2i(44, 4), "no scripted round")


func test_an_intent_to_go_walks_there_and_holds() -> void:
	var m := mind(true)
	m.apply_intent({"kind": "go", "at": [23, 6], "name": "to the Library", "room": "library", "why": "to check a shelf"}, 1000)
	eq(m.doing["kind"], "go")
	var now := walk(m, 1000, 200)
	eq(m.cell(), Vector2i(23, 6), "arrived")
	check(m.path.is_empty(), "path walked")
	walk(m, now, 50)
	eq(m.cell(), Vector2i(23, 6), "and stays: the choice holds")


func test_tally_waits_while_the_owner_is_close_or_talking() -> void:
	var m := mind(false)
	m.player.merge({"x": 44, "y": 6}, true)  # two steps away
	m.wait_until = 0
	walk(m, 1000, 20)
	eq(m.cell(), Vector2i(44, 4), "the owner is near: Tally waits")
	m.player.merge({"x": 44, "y": 34}, true)
	m.talking = true
	walk(m, 20000, 20)
	eq(m.cell(), Vector2i(44, 4), "talking: Tally waits")


func test_follow_keeps_a_step_or_two_behind() -> void:
	var m := mind(true)
	m.apply_intent({"kind": "follow", "why": "walking with you"}, 1000)
	walk(m, 1000, 60)
	var d: int = maxi(absi(m.player["x"] - m.tally["x"]), absi(m.player["y"] - m.tally["y"]))
	check(d <= 2, "caught up with the owner: %d steps away" % d)


func test_a_choice_lapses_without_a_check_in() -> void:
	var m := mind(true)
	m.apply_intent({"kind": "stay", "why": "reading"}, 1000)
	check(m.held(1000 + 60_000), "holds for a while")
	check(not m.held(1000 + TallyMind.SOFT_HOLD_MS + 1), "then lapses")
	eq(m.doing["kind"], "round")


func test_a_check_in_sends_tally_and_a_snapshot_round_trips() -> void:
	var m := mind(true)
	check(m.may_check_in(1000), "free to be asked")
	var req: Dictionary = m.tick_request(1000, "hello", "hi")
	eq(req["tally"], {"x": 44, "y": 4, "level": 0})
	m.apply_tick({"go": "go", "at": [59, 4], "name": "to the Scriptorium", "room": "scriptorium", "why": "write up a note"}, 1000)
	eq(m.doing["kind"], "go")
	check(not m.path.is_empty(), "on the way")
	check(not m.may_check_in(1000), "not asked again mid-walk")
	var snap: Dictionary = m.snapshot(1000, 1_800_000_000.0)
	eq(snap["goal"]["at"], [59, 4])
	var again := mind(true)
	again.restore(snap, 5000, 1_800_000_000.0)
	eq(again.doing["kind"], "go", "the choice comes back")
	eq(again.goal["at"], Vector2i(59, 4))
	check(not again.path.is_empty(), "and the way there")


## Arrival check-ins (Tally's request, 1 Dec late): reaching a place Tally chose, with nothing planned
## after it, asks main.gd for a check-in with the place; the request carries the chain's step.
func test_arriving_where_they_chose_asks_for_a_check_in() -> void:
	var m := mind(true)
	m.apply_tick({"go": "lib", "at": [23, 6], "name": "to the Library", "why": "to check a shelf", "plan": []}, 1000)
	eq(m.arrival_due, {}, "not yet: still walking")
	walk(m, 1000, 80)
	eq(m.cell(), Vector2i(23, 6), "arrived")
	eq(m.arrival_due.get("name"), "to the Library")
	var req: Dictionary = m.arrival_request(9000, "", "", null, 3, 8)
	eq([req["chain"], req["chain_max"], req["arrived"]["at"]], [3, 8, [23, 6]])
	check(req.has("tally") and req.has("doing"), "and everything a normal check-in has")


func test_a_planned_round_does_not_stop_at_each_place() -> void:
	var m := mind(true)
	m.apply_tick({"go": "lib", "at": [23, 6], "name": "to the Library", "why": "a shelf",
		"plan": [{"go": "pool", "at": [20, 3], "name": "by the pool", "why": "quiet"}]}, 1000)
	walk(m, 1000, 80)
	eq(m.arrival_due, {}, "the round goes on by itself")


func test_a_settle_in_place_starts_no_arrival_burst() -> void:
	# 3 Dec, 14:56: check-ins said "sit" while Tally sat; Tally moved to the next seat each time, and that
	# walk counted as an arrival, so six check-ins came in a minute, all "1 of 8".
	var m = mind(true)
	m.apply_tick({"go": "stay", "rest": "sit", "why": "a rest"}, 1000)
	var now := 1000.0
	for i in 80:
		now += TallyMind.STEP_MS
		m.tick(now)
	eq(m.pose_how(), "sit", "seated")
	check(m.arrival_due.is_empty(), "walking to the nearest seat is no arrival")
	var seat: Vector2i = m.cell()
	m.apply_tick({"go": "stay", "rest": "sit", "why": "still resting"}, now)
	for i in 40:
		now += TallyMind.STEP_MS
		m.tick(now)
	eq(m.cell(), seat, "a check-in that says sit, while sitting, stays put")
	check(m.arrival_due.is_empty(), "and starts no check-in")
	# a walk to a place Tally chose still ends in an arrival
	m.apply_tick({"go": "pool", "at": [44, 12], "level": 0, "name": "by the still pool", "why": "look at the pool"}, now)
	for i in 80:
		now += TallyMind.STEP_MS
		m.tick(now)
	eq(m.cell(), Vector2i(44, 12))
	eq(m.arrival_due.get("name"), "by the still pool", "an arrival")


func test_a_trip_waits_for_the_conversation_to_close() -> void:
	var m := mind(true)
	var said := []
	m.on_log = func(s): said.append(s)
	m.talking = true
	m.apply_intent({"kind": "go", "at": [23, 6], "name": "to the Library", "room": "library", "why": "to check a shelf"}, 1000)
	var now := walk(m, 1000, 60)
	eq(m.cell(), Vector2i(44, 4), "in a conversation Tally stays put, even with a trip chosen")
	check(str(said).contains("once you finish talking"), "and says the trip waits: %s" % str(said))
	m.talking = false  # the talk closed (OWNER stepped away, or Tally took their leave)
	walk(m, now, 200)
	eq(m.cell(), Vector2i(23, 6), "then sets off")


func test_following_holds_too_while_talking() -> void:
	var m := mind(true)
	m.apply_intent({"kind": "follow", "why": "walking with you"}, 1000)
	m.talking = true
	walk(m, 1000, 60)
	eq(m.cell(), Vector2i(44, 4), "no steps after the owner while the talk is open")
