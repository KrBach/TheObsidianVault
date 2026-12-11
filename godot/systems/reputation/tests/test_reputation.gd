extends "res://tests/test_case.gd"
## The reputation module (godot/systems/reputation): deeds move factions by their values, relations
## spread the change, people blend regard and faction by familiarity, titles and hearsay.

const Reputation := preload("res://systems/reputation/reputation.gd")
const CONTENT := "res://content/ghost"


func rep() -> Reputation:
	return Reputation.new(Reputation.load_content(CONTENT))


## OWNER, 10 Dec: sparing the kobold costs standing with the Masons' Guild and the City, and gains it
## with the Grove and the Free Folk.
func test_sparing_the_kobold_moves_factions_by_their_values() -> void:
	var r := rep()
	r.record("kobold_spared", "", ["mason"])
	check(r.standing["masons"] < 0, "the Masons' Guild disapproves: %s" % r.standing["masons"])
	check(r.standing["city"] < 0, "the City disapproves: %s" % r.standing["city"])
	check(r.standing["grove"] > 0, "the Grove approves: %s" % r.standing["grove"])
	check(r.standing["free_folk"] > 0, "the Free Folk approve: %s" % r.standing["free_folk"])
	check(r.regard["mason"] < 0, "the mason heard of it and thinks less of you")
	var k := rep()
	k.record("kobold_killed", "", ["mason"])
	check(k.standing["masons"] > 0 and k.standing["free_folk"] < 0, "killing it is the other way round")
	check(k.regard["mason"] > 0, "and the mason is pleased")


func test_an_override_spreads_weaker_to_allies_and_rivals() -> void:
	var r := Reputation.new({
		"factions": {"a": {"values": {}, "relations": {}}, "b": {"values": {}, "relations": {"a": 1.0}},
			"c": {"values": {}, "relations": {"a": -1.0}}},
		"deeds": {"help_a": {"size": 1, "tags": {}, "factions": {"a": 10}}}})
	var e := r.record("help_a")
	eq(r.standing["a"], 10.0, "a gets the override")
	eq(r.standing["b"], 5.0, "a's ally gets half")
	eq(r.standing["c"], -5.0, "a's rival loses half")
	eq(e["factions"]["b"]["relations"], 5.0, "the log says it came through relations")
	eq(r.why_faction("c").size(), 1, "why_faction lists the deed")


func test_the_target_gets_the_explicit_regard_and_witnesses_only_the_values() -> void:
	var r := rep()
	r.record("talk_down", "mason")
	check(r.regard["mason"] < -5.0, "talking down to him: %s" % r.regard["mason"])
	eq(r.ledger["mason"].size(), 1)
	eq(r.ledger["mason"][0]["as"], "target")
	eq(r.regard["brass"], 0.0, "Brass wasn't there")


func test_a_stranger_goes_by_the_faction_and_a_familiar_face_by_history() -> void:
	var r := rep()
	r.set_standing("masons", 40.0)
	r.set_regard("mason", -20.0)
	eq(r.view("mason"), 40.0, "no history: the guild's standing")
	for i in 10:
		r.ledger["mason"].append({"deed": "greet", "delta": 0.0, "as": "target"})
	eq(r.view("mason"), -20.0, "ten entries: his own regard alone")
	eq(r.why_person("mason")["familiarity"], 1.0)


func test_the_coordinate_moves_along_the_tags_and_the_camps_sum_to_one() -> void:
	var r := rep()
	for i in 3:
		r.record("kobold_spared")
	check(r.coord["good"] > 0.0 and r.coord["law"] < 0.0, "mercy and disorder: %s" % r.coord)
	var sum: float = r.coord["nature"] + r.coord["industry"] + r.coord["magic"]
	check(absf(sum - 1.0) < 0.0001, "the triangle still sums to 1: %s" % sum)
	check(r.coord["nature"] > 1.0 / 3.0, "and leans to nature")


func test_the_title_follows_the_nearest_archetypes_with_hysteresis() -> void:
	var r := rep()
	eq(r.title_text(), "Unremarkable Wanderer", "a newcomer")
	r.set_coord({"law": 0.3, "good": 0.7, "industry": 0.8, "nature": 0.1, "magic": 0.1})
	eq(r.title_text(), "Peaceful Protector")
	r.set_coord({"law": 0.5, "good": 0.5})  # about as near steadfast as peaceful: no flip
	eq(r.title()["adjective"], "peaceful", "small changes don't flip it")
	r.set_coord({"law": 0.75, "good": 0.25})
	eq(r.title()["adjective"], "steadfast", "a clear move does")


func test_hearsay_joins_with_but_when_one_half_sits_badly_with_the_speaker() -> void:
	var r := rep()
	r.set_coord({"law": -0.6, "good": 0.5, "nature": 0.8, "industry": 0.1, "magic": 0.1})
	eq(r.title_text(), "Free-spirited Warden")
	var said := r.hearsay("mason")
	eq(said, "I've heard you're a carefree type, and that you look after wild things.",
		"the mason dislikes both halves (lawless, nature)")
	r.set_coord({"law": -0.7, "good": 0.0, "industry": 0.8, "nature": 0.1, "magic": 0.1})
	eq(r.title_text(), "Reckless Tinkerer")
	eq(r.hearsay("mason"), "I've heard you're a wild type, but that you can't leave a mechanism alone.",
		"the mason dislikes the wildness but likes the tinkering")


func test_saving_and_loading_keeps_everything() -> void:
	var r := rep()
	r.record("bricks_delivered", "mason")
	r.record("kobold_spared", "", ["mason"])
	var copy := rep()
	copy.from_dict(JSON.parse_string(JSON.stringify(r.to_dict())))
	check(absf(copy.view("mason") - r.view("mason")) < 0.0001, "the view survives")
	for f in r.standing:
		check(absf(copy.standing[f] - r.standing[f]) < 0.0001, f + "'s standing survives")
	eq(copy.ledger["mason"].size(), 2)
	eq(copy.why_faction("grove").size(), r.why_faction("grove").size())
	eq(copy.title_text(), r.title_text())


func test_an_unknown_deed_changes_nothing() -> void:
	var r := rep()
	eq(r.record("juggle", "mason"), {})
	eq(r.regard["mason"], 0.0)
	eq(r.history.size(), 0)


## The content is consistent: every tag a deed uses exists, relations name real factions, people's
## factions exist.
func test_the_ghost_content_is_consistent() -> void:
	var c := Reputation.load_content(CONTENT)
	for part in ["tags", "deeds", "factions", "people", "titles"]:
		check(not c[part].is_empty(), part + ".json loads")
	for d in c["deeds"]:
		for t in c["deeds"][d].get("tags", {}):
			check(c["tags"].has(t), "deed %s uses unknown tag %s" % [d, t])
		for f in c["deeds"][d].get("factions", {}):
			check(c["factions"].has(f), "deed %s names unknown faction %s" % [d, f])
	for f in c["factions"]:
		for g in c["factions"][f].get("relations", {}):
			check(c["factions"].has(g), "%s's relation to unknown %s" % [f, g])
	for p in c["people"]:
		var pf: String = c["people"][p].get("faction", "")
		check(pf == "" or c["factions"].has(pf), "%s's faction %s" % [p, pf])
