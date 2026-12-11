extends "res://tests/test_case.gd"
## Talking with the mason (godot/systems/talk/talk.gd over the quest and reputation modules).

const Parser := preload("res://systems/talk/parser.gd")
const Talk := preload("res://systems/talk/talk.gd")
const Quests := preload("res://systems/quests/quests.gd")
const Facts := preload("res://systems/quests/facts.gd")
const Reputation := preload("res://systems/reputation/reputation.gd")
const C := "res://content/ghost"


func mason() -> Dictionary:
	var rep := Reputation.new(Reputation.load_content(C))
	var facts := Facts.new()
	var q := Quests.new(Quests.load_definitions(C + "/quests.json"), facts, rep.view, rep.record)
	var t := Talk.new(Parser.new(Parser.load_words(C + "/words.json")), Talk.load_persona(C + "/personas/mason.json"), q, facts, rep)
	return {"rep": rep, "facts": facts, "q": q, "t": t}


func say(m: Dictionary, text: String) -> String:
	return m["t"].say(text)["reply"]


func test_asking_for_work_offers_the_bricks_and_yes_takes_them() -> void:
	var m := mason()
	check("four more bricks" in say(m, "Do you have any work for me?"), "the offer")
	eq(m["q"].state["mason.bricks"], "offered")
	check("I've asked you already" in say(m, "any work?"), "asking again")
	eq(say(m, "Yes, I'll do it."), "Good. Four, mind. Not three.")
	eq(m["q"].state["mason.bricks"], "active")
	check("four bricks" in say(m, "what now?"), "status names the stage")


func test_a_negated_yes_refuses_and_the_offer_stands_for_later() -> void:
	var m := mason()
	say(m, "any work?")
	check(say(m, "I won't do it") in ["Suit yourself.", "Your loss. Ask again if you change your mind."])
	eq(m["q"].state["mason.bricks"], "available")


func test_handing_over_bricks_counts_them_and_ends_the_quest() -> void:
	var m := mason()
	say(m, "any work?")
	say(m, "yes")
	m["facts"].add_item("bricks", 3)
	eq(say(m, "here are the bricks"), "You've 3. I need 4. I can count.")
	eq(m["facts"].count("bricks"), 3, "nothing was taken")
	m["facts"].add_item("bricks", 2)
	eq(say(m, "here are the bricks"), "Let's see them. Four good bricks. That'll do nicely.")
	eq(m["facts"].count("bricks"), 1, "four taken, one left")
	eq(m["q"].state["mason.bricks"], "done")
	check("kobold" in say(m, "anything else I can do?"), "the next quest is offered")


func test_dont_give_keeps_the_bricks() -> void:
	var m := mason()
	say(m, "any work?")
	say(m, "yes")
	m["facts"].add_item("bricks", 4)
	eq(say(m, "don't give him the bricks"), "Then don't.")
	eq(m["facts"].count("bricks"), 4)


## A flag set elsewhere (the console, later a scene) is spoken about the next time you talk.
func test_the_spared_kobold_is_thanks_for_nothing_next_time_you_talk() -> void:
	var m := mason()
	m["q"].set_state("mason.bricks", "done")
	say(m, "any work?")
	say(m, "yes")
	m["facts"].set_flag("kobold", "spared")
	var r := say(m, "hello")
	check(r.begins_with("That kobold you let go ran straight back"), r)
	check("Thanks for nothing" in r)
	check(not "Thanks for nothing" in say(m, "hello"), "said once")
	check("kobold" in say(m, "any work?"), "and he won't give you the hammer: " + say(m, "status"))


func test_rudeness_costs_regard_even_when_asking_for_work() -> void:
	var polite := mason()
	var rude := mason()
	say(polite, "Do you have any work for me, please?")
	var r: Dictionary = rude["t"].say("got any work, old man? hurry up")
	check("four more bricks" in r["reply"], "tone is weak: the quest is still offered")
	eq(r["deeds"], ["talk_down"])
	check(rude["rep"].regard["mason"] < polite["rep"].regard["mason"], "but it costs regard")


func test_insults_praise_and_threats_are_deeds() -> void:
	var m := mason()
	eq(m["t"].say("you useless fool")["deeds"], ["insult"])
	eq(m["t"].say("Fine wall.")["deeds"], ["praise"])
	check("trowel" in say(m, "watch your back"), "a threat gets its line")


func test_he_knows_nothing_of_tally_or_the_vault() -> void:
	var m := mason()
	for s in ["who is Tally?", "what about the owner", "tell me about the vault"]:
		eq(say(m, s), "I don't know anyone or anything by that name. I'm only the mason.", s)


func test_what_he_thinks_of_you_is_hearsay_from_a_stranger_and_a_title_from_a_friend() -> void:
	var m := mason()
	m["rep"].set_coord({"law": 0.3, "good": 0.7, "industry": 0.8, "nature": 0.1, "magic": 0.1})
	var r := say(m, "what have you heard about me?")
	check("I've heard you're a calm type" in r, r)
	for i in 4:
		say(m, "hello")
	check("Peaceful Protector" in say(m, "what do you think of me?"))


func test_unknown_words_and_close_calls() -> void:
	var m := mason()
	check(say(m, "flibber the jabberwock") in ["I don't follow.", "Say that plainer.", "Eh? I'm a mason, not a scholar."])
	eq(say(m, "thanks, idiot"), "Did you mean to praise me, or to insult me?")


func test_lines_take_turns() -> void:
	var m := mason()
	var a := say(m, "farewell")
	var b := say(m, "farewell")
	check(a != b, "two different goodbyes")
	eq(say(m, "farewell"), a, "then round again")
