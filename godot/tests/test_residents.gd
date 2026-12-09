extends "res://tests/test_case.gd"
## world/residents.gd on the recorded world, time passed in by hand.

const Residents := preload("res://world/residents.gd")
const CLOCK := 1_800_000_000_000.0  # a wall-clock time in milliseconds


func make(seed_value: int = 3) -> RefCounted:
	var w: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]
	var ppl := {"player": {"x": 44, "y": 34}, "tally": {"x": 44, "y": 4}}
	return Residents.new(w, ppl, 0.0, CLOCK, seed_value)


func run(r: RefCounted, from_ms: float, ms: float, busy: bool = false) -> float:
	var t := from_ms
	while t < from_ms + ms:
		t += 150.0
		r.cat_step(t, CLOCK + t, busy)
	return t


func test_the_cat_starts_somewhere_warm_and_allowed() -> void:
	var r := make()
	check(r.can_settle(r.cat_cell()), "allowed: %s" % r.cat_cell())
	check(r.by(r.cat_cell(), Residents.WARM), "by something warm")


func test_over_an_hour_it_moves_and_never_settles_where_it_must_not() -> void:
	var r := make()
	var t := 0.0
	var places := {}
	for i in 600:  # an hour, in 6-second slices
		t = run(r, t, 6000)
		if r.cat["path"].is_empty() and r.cat["perch"] == "":
			check(not r.forbidden(r.cat_cell()), "settled where it must not: %s (%s)" % [r.cat_cell(), r.id_at(r.cat_cell())])
			places[r.cat_cell()] = true
	check(places.size() >= 3, "it got about: %d places" % places.size())


func test_a_busy_ledger_sends_it_to_the_desk() -> void:
	var r := make()
	r.cat["rest_until"] = 0.0
	run(r, 0, 60_000, true)
	eq(r.cat["perch"], "desk", "sitting on the ledger")
	eq(r.where_word(), "on the desk, sitting squarely on the open ledger")


func test_called_it_comes_over_slowly_and_fed_it_follows() -> void:
	var r := make()
	r.apply({"ok": true, "effect": "come"}, "tally", 0.0, CLOCK)
	run(r, 0, 25_000)  # it comes over in its own time (about 15 s), stays a while, then has its own ideas
	check(Residents.dist(r.cat_cell(), Vector2i(44, 4)) <= 1, "came to Tally: %s" % r.cat_cell())
	r.apply({"ok": true, "effect": "fed", "cat": {"fed_at": CLOCK / 1000.0}}, "tally", 60_000.0, CLOCK)
	eq(r.cat["follow"]["who"], "tally", "fed: it follows")
	eq(r.cat["mood"], "playful")


func test_hunger_after_three_hours() -> void:
	var r := make()
	r.cat["fed_at"] = CLOCK - Residents.HUNGRY_MS - 1
	r.cat["rest_until"] = 0.0
	r.cat_step(150.0, CLOCK, false)
	eq(r.cat["mood"], "hungry")


func test_tallys_game_state_line_for_the_cat() -> void:
	var r := make()
	r.cat.merge({"x": 43, "y": 4, "mood": "sleepy", "sleeping": true, "path": []}, true)
	var text: String = r.cat_text(Vector2i(44, 4), CLOCK)
	check(text.begins_with(" %s, the vault cat, is asleep, curled up nose to tail" % r.cat_name), text)
	check("in The Hearth at (43,4)" in text, text)
	check("right next to you (you can tend it with tend_cat)." in text, text)
	r.cat.merge({"x": 38, "y": 4}, true)
	check("6 steps from you." in r.cat_text(Vector2i(44, 4), CLOCK), r.cat_text(Vector2i(44, 4), CLOCK))
	eq(r.snapshot().keys(), ["x", "y", "level", "mood", "asleep", "on", "lap"])


func test_brass_potters_and_goes_to_work() -> void:
	var r := make()
	r.brass_set({"present": false})
	r.brass_step(0.0)
	check(not r.brass["hidden"], "Brass is in the vault")
	check(r.brass_text().begins_with("Brass is between jobs, pottering about"), r.brass_text())
	var fetched := []
	r.on_brass_fetched = func(e): fetched.append(e)
	r.brass_set({"present": true, "stage": "fetching", "errand": "e1", "title": "Fix a thing", "goes": "outbox",
			"say": "Brass is at the Outbox table, working on \"Fix a thing\".", "going": "Brass is on his way."})
	var t := 0.0
	for i in 400:
		t += 150.0
		r.brass_step(t)
	eq(fetched, ["e1"], "the server hears he was fetched (no imp yet)")
	eq(r.brass["goal"], "outbox")
	check(r.brass["arrived"] and r.brass["tinker"], "at the Outbox table, tinkering")
	eq(r.brass_text(), "Brass is at the Outbox table, working on \"Fix a thing\".")


## Tally's test notes (1 Dec late): Vellum "jumped" from the Scriptorium (57,2) to its cushion (24,1) in
## about a minute. It walked (520 ms a step: about 17 s for those 32 steps); Tally only saw "on its
## way somewhere". Now the line says where it is going.
func test_on_its_way_it_says_where() -> void:
	var r = make()
	var cushion: Vector2i = r.cells_where(func(c): return r.id_at(c) == "cushion")[0]
	r.cat.merge({"x": 57, "y": 2, "rx": 57.0, "ry": 2.0, "sleeping": false, "mood": "sleepy", "follow": {}, "come": {}}, true)
	check(r.go({"at": cushion}, 0.0), "a path to the cushion")
	check(r.cat["path"].size() > 20, "a long walk: %d steps" % r.cat["path"].size())
	var word: String = r.doing_word()
	check(word.begins_with("on its way to its cushion, in "), word)
	r.cat["path"] = []
	check(not r.doing_word().begins_with("on its way"), "arrived: no longer on its way")


func test_the_cat_fidgets_only_sitting_awake_and_untended() -> void:
	var r := make()
	r.cat.merge({"sleeping": false, "lap": "", "moving": false, "path": [], "batting": false, "come": {}, "follow": {}, "purr_until": 0.0, "pounce_until": 0.0}, true)
	check(r.quiet(1000.0), "sitting awake, left alone: it may wash or flick its tail")
	for state in [{"sleeping": true}, {"lap": "tally"}, {"moving": true}, {"path": [Vector2i(1, 1)]}, {"batting": true},
			{"purr_until": 5000.0}, {"pounce_until": 5000.0}, {"come": {"who": "player", "at": 2000.0}}, {"follow": {"who": "tally", "until": 9000.0}}]:
		var was: Dictionary = r.cat.duplicate(true)
		r.cat.merge(state, true)
		check(not r.quiet(1000.0), "no fidget while %s" % state)
		r.cat = was
	r.cat["purr_until"] = 500.0
	check(r.quiet(1000.0), "after the purr is over, it may again")


func test_held_in_a_conversation_it_takes_no_steps() -> void:
	var r := make()
	r.go({"at": Vector2i(30, 20), "level": 0}, 0.0)
	check(not r.cat["path"].is_empty(), "on its way")
	var start: Vector2i = r.cat_cell()
	r.cat_held = true  # OWNER is talking with it (Interact)
	var t := run(r, 0.0, 30000.0)
	eq(r.cat_cell(), start, "it stays put while the talk is open")
	r.cat_held = false
	run(r, t, 30000.0)
	check(r.cat_cell() != start, "and goes on once it closes")
