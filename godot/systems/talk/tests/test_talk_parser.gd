extends "res://tests/test_case.gd"
## The talk parser (godot/systems/talk/parser.gd): intents, negation, items, quantities, topics, tone.

const Parser := preload("res://systems/talk/parser.gd")


func p() -> Parser:
	return Parser.new(Parser.load_words("res://content/ghost/words.json"))


func intent_of(text: String) -> String:
	return p().parse(text)["intent"]


func test_many_ways_to_ask_for_work() -> void:
	for s in ["Do you have any work for me?", "need a hand?", "Anything I can do?", "got any jobs",
			"I'm looking for work", "Can I help?"]:
		eq(intent_of(s), "ask_for_work", s)


func test_yes_and_no_in_their_many_forms() -> void:
	for s in ["Yes.", "Sure, I'll do it", "aye", "Consider it done!", "okay"]:
		eq(intent_of(s), "accept", s)
	for s in ["No thanks", "not interested", "Maybe later.", "Find someone else."]:
		eq(intent_of(s), "refuse", s)


## The main danger (ADR 0001): a negated yes must never read as yes.
func test_a_negated_yes_is_a_no() -> void:
	for s in ["I won't do it", "I will not do it.", "I can't do that", "I will never do it", "I will not do that",
			"Of course not!"]:
		eq(intent_of(s), "refuse", s)
	for s in ["Yes, no problem.", "no worries, I'll do it", "why not", "sure, not a problem"]:
		eq(intent_of(s), "accept", s + " (a negator inside a yes phrase)")


func test_giving_with_items_and_quantities() -> void:
	var r := p().parse("Here are the four bricks")
	eq(r["intent"], "give")
	eq(r["item"], "bricks")
	eq(r["quantity"], 4)
	eq(p().parse("take these 2 stones")["quantity"], 2)
	eq(p().parse("give you all the bricks")["quantity"], "all")
	eq(p().parse("I brought your hammer")["item"], "hammer")


func test_dont_give_is_negated() -> void:
	var r := p().parse("Don't give him the bricks")
	eq(r["intent"], "give")
	check(r["negated"], "negated")
	check(not p().parse("give him the bricks")["negated"], "plain give isn't")


func test_topics_and_reputation_questions() -> void:
	var r := p().parse("What do you know about the kobold?")
	eq(r["intent"], "ask_about")
	eq(r["topic"], "kobold")
	eq(intent_of("What have you heard about me?"), "ask_reputation", "the longer phrase wins over 'about'")
	eq(p().parse("who is Tally?")["topic"], "strangers")


func test_tone_is_a_weak_bucketed_signal() -> void:
	eq(p().parse("got any work, old man? hurry up")["tone"], "hostile")
	eq(p().parse("got any work, old man?")["tone"], "curt")
	eq(p().parse("Do you have any work, please?")["tone"], "warm")
	eq(p().parse("Well done, that's magnificent work")["tone"], "effusive")
	eq(p().parse("any work")["tone"], "neutral")
	eq(p().parse("Do you have any work for me?")["intent"], p().parse("Got any work, old man?")["intent"],
		"tone doesn't change what is asked")


func test_gibberish_is_not_understood_and_close_calls_ask_back() -> void:
	eq(p().parse("flibber the jabberwock")["status"], "not_understood")
	eq(p().parse("")["status"], "not_understood")
	var r := p().parse("thanks, idiot")  # praise and insult, one word each
	eq(r["status"], "ask_back")
	eq(r["candidates"].size(), 2)


## Word forms (step 9): inflections reach the words the tables know.
func test_word_forms_reach_the_tables() -> void:
	var r := p().parse("I'm giving you the bricks")
	eq(r["intent"], "give", "giving -> give")
	eq(r["item"], "bricks")
	eq(intent_of("I gave him the stones"), "give", "gave (irregular) -> give")
	eq(p().lemma("jobs"), "jobs", "a word the tables have stays as it is")
	eq(p().lemma("tasks"), "task", "tasks -> task")
	eq(p().lemma("helping"), "help")
	eq(p().lemma("threatened"), "threaten")
	eq(p().lemma("stole"), "steal")


func test_typos_are_mended_but_ordinary_words_are_left_alone() -> void:
	var r := p().parse("helo")
	eq(r["intent"], "greet", "helo -> hello")
	eq(r["corrected"], [["helo", "hello"]])
	eq(p().parse("what about the kobld?")["topic"], "kobold", "kobld -> kobold (a transposition)")
	eq(p().parse("any wrok?")["intent"], "ask_for_work", "wrok -> work")
	eq(p().parse("never mind")["corrected"], [], "mind is a word, not a typo of find")
	check(p().parse("helo")["confidence"] < 1.0, "a mended typo lowers confidence a little")
	eq(Parser.edit_distance("kobld", "kobold"), 1)
	eq(Parser.edit_distance("brikc", "brick"), 1, "a swap is one edit")


func test_amounts_in_words() -> void:
	eq(p().parse("give him both bricks")["quantity"], 2)
	eq(p().parse("here are a couple of bricks")["quantity"], 2)
	eq(p().parse("take a few bricks")["quantity"], 3)
	eq(p().parse("give him a brick")["quantity"], 1, "a brick is one")
	eq(p().parse("give him every brick")["quantity"], "all")
	eq(p().parse("hand over 7 bricks")["quantity"], 7)


func test_questions_and_politeness_are_noticed() -> void:
	check(p().parse("Do you have any work")["question"], "starts with do")
	check(p().parse("any work?")["question"], "ends with ?")
	check(not p().parse("I will do it")["question"])
	check(p().parse("could you give me some work please")["polite"])
	check(not p().parse("give me work")["polite"])
