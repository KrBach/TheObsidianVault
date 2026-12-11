extends "res://tests/test_case.gd"
## The quest module (godot/systems/quests): goals not methods, gates, outcomes, and the mason's three
## quests wired to reputation (OWNER's mason slice, 10 Dec).

const Quests := preload("res://systems/quests/quests.gd")
const Facts := preload("res://systems/quests/facts.gd")
const Reputation := preload("res://systems/reputation/reputation.gd")


## The mason's quests over real reputation, as the ghost will run them.
func mason() -> Dictionary:
	var rep := Reputation.new(Reputation.load_content("res://content/ghost"))
	var facts := Facts.new()
	var q := Quests.new(Quests.load_definitions("res://content/ghost/quests.json"), facts, rep.view, rep.record)
	return {"rep": rep, "facts": facts, "q": q}


func bricks_done(m: Dictionary) -> void:
	var q: Quests = m["q"]
	q.offer("mason.bricks")
	q.accept("mason.bricks")
	m["facts"].add_item("bricks", 4)
	m["facts"].hand_over("bricks", "mason", 4)
	q.refresh()


func test_the_first_quest_is_available_at_once_and_ends_when_the_bricks_are_handed_over() -> void:
	var m := mason()
	var q: Quests = m["q"]
	eq(q.available_from("mason"), ["mason.bricks"], "only the first quest")
	check(q.offer("mason.bricks"))
	eq(q.offered_by("mason"), "mason.bricks")
	q.accept("mason.bricks")
	eq(q.state["mason.bricks"], "active")
	m["facts"].add_item("bricks", 3)
	check(not m["facts"].hand_over("bricks", "mason", 4), "three bricks aren't four")
	m["facts"].add_item("bricks", 1)
	check(m["facts"].hand_over("bricks", "mason", 4))
	var ev := q.refresh()
	eq(q.state["mason.bricks"], "done")
	check(ev.any(func(e): return e["event"] == "done" and e["quest"] == "mason.bricks"), "a done event")
	check(ev.any(func(e): return e["event"] == "available" and e["quest"] == "mason.kobold"), "and the kobold opens")
	check(m["rep"].regard["mason"] > 0, "the deed reached reputation")


func test_refusing_leaves_the_quest_on_offer_another_time() -> void:
	var m := mason()
	var q: Quests = m["q"]
	q.offer("mason.bricks")
	q.refuse("mason.bricks")
	eq(q.state["mason.bricks"], "available")
	eq(q.accept("mason.bricks"), [], "nothing to accept once refused")


func test_the_kobold_ends_by_its_flag_with_the_matching_outcome() -> void:
	for how in ["killed", "spared"]:
		var m := mason()
		var q: Quests = m["q"]
		bricks_done(m)
		q.offer("mason.kobold")
		q.accept("mason.kobold")
		eq(q.state["mason.kobold"], "active", how)
		m["facts"].set_flag("kobold", how)
		q.refresh()
		eq(q.outcome.get("mason.kobold", ""), how)
		eq(m["rep"].history.back()["deed"], "kobold_" + how, "the route is the deed")


## The kind path opens the hammer; the merciful one doesn't, until the guild is helped.
func test_the_hammer_is_gated_on_how_the_mason_regards_you() -> void:
	var kind := mason()
	bricks_done(kind)
	kind["q"].offer("mason.kobold")
	kind["q"].accept("mason.kobold")
	kind["facts"].set_flag("kobold", "killed")
	kind["q"].refresh()
	eq(kind["q"].state["mason.hammer"], "available", "kind path: %.1f" % kind["rep"].view("mason"))

	var merciful := mason()
	bricks_done(merciful)
	merciful["q"].offer("mason.kobold")
	merciful["q"].accept("mason.kobold")
	merciful["facts"].set_flag("kobold", "spared")
	merciful["q"].refresh()
	eq(merciful["q"].state["mason.hammer"], "locked", "merciful path: %.1f" % merciful["rep"].view("mason"))
	var why: Dictionary = merciful["q"].why("mason.hammer")
	check(not why["offer_if"]["ok"])
	check(Quests.why_lines(why["offer_if"]).any(func(l): return "✗ mason regards you at least 10" in l), "why says which gate: %s" % [Quests.why_lines(why["offer_if"])])
	for i in 2:
		merciful["rep"].record("help_guild")
	merciful["q"].refresh()
	eq(merciful["q"].state["mason.hammer"], "available", "recovered by helping the guild: %.1f" % merciful["rep"].view("mason"))


func test_the_hammer_outcome_is_the_route_taken() -> void:
	var m := mason()
	var q: Quests = m["q"]
	q.set_state("mason.hammer", "active")
	m["facts"].set_flag("hammer", "replica")
	m["facts"].add_item("hammer")
	m["facts"].hand_over("hammer", "mason")
	q.refresh()
	eq(q.outcome["mason.hammer"], "replica")


func test_conditions_any_not_and_x_of() -> void:
	var f := Facts.new()
	var q := Quests.new({}, f)
	f.set_flag("bandit.1", "killed")
	f.set_flag("bandit.2", "negotiated")
	var three_bandits := {"x_of": 2, "of": [{"flag": "bandit.1"}, {"flag": "bandit.2"}, {"flag": "bandit.3"}]}
	check(q.check(three_bandits), "two of three")
	three_bandits["x_of"] = 3
	check(not q.check(three_bandits), "not three of three")
	check(q.check({"any": [{"flag": "x"}, {"flag": "bandit.1", "is": "killed"}]}))
	check(q.check({"not": {"flag": "bandit.3"}}))
	check(not q.check({"flag": "bandit.2", "in": ["killed", "spared"]}))
	check(not q.check({"weird": 1}), "unknown conditions never pass")


func test_stages_run_in_order_and_fail_if_ends_it() -> void:
	var f := Facts.new()
	var q := Quests.new({"escort": {"giver": "x", "stages": [{"goal": {"flag": "met"}}, {"goal": {"flag": "arrived"}}],
		"fail_if": {"flag": "escort_hurt"}}}, f)
	q.set_state("escort", "active")
	f.set_flag("arrived")
	q.refresh()
	eq(q.stage["escort"], 0, "arriving first doesn't skip meeting")
	f.set_flag("met")
	var ev := q.refresh()
	eq(q.state["escort"], "done", "both stages, in order")
	eq(ev.back()["event"], "done")
	f.clear_flag("arrived")
	q.set_state("escort", "active")
	f.set_flag("escort_hurt")
	q.refresh()
	eq(q.state["escort"], "failed")
	eq(q.outcome["escort"], "failed")


func test_saving_and_loading() -> void:
	var m := mason()
	bricks_done(m)
	var copy := Quests.new(Quests.load_definitions("res://content/ghost/quests.json"), Facts.new())
	copy.from_dict(JSON.parse_string(JSON.stringify(m["q"].to_dict())))
	eq(copy.state, m["q"].state)
	var f2 := Facts.new()
	f2.from_dict(JSON.parse_string(JSON.stringify(m["facts"].to_dict())))
	eq(f2.given_count("bricks", "mason"), 4)


func test_the_mason_quests_use_known_deeds_people_and_quests() -> void:
	var defs := Quests.load_definitions("res://content/ghost/quests.json")
	var c := Reputation.load_content("res://content/ghost")
	eq(defs.size(), 3)
	for qid in defs:
		var d: Dictionary = defs[qid]
		check(c["people"].has(d["giver"]), qid + "'s giver")
		check(not d.get("stages", []).is_empty(), qid + " has stages")
		for o in d.get("outcomes", []):
			if o.has("deed"):
				check(c["deeds"].has(o["deed"]), "%s's deed %s" % [qid, o["deed"]])
