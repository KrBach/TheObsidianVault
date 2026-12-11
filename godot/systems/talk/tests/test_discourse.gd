extends "res://tests/test_case.gd"
## Discourse (godot/systems/talk/discourse.gd), and through the ghost bench: several actions in a line,
## pronouns, answers to ask-backs, "again".

const Parser := preload("res://systems/talk/parser.gd")
const Discourse := preload("res://systems/talk/discourse.gd")
const Bench := preload("res://ghost/ghost_bench.gd")


func d() -> Discourse:
	return Discourse.new(Parser.new(Parser.load_words("res://content/ghost/words.json")))


func test_a_line_splits_into_its_actions() -> void:
	eq(d().split("pick up four bricks and give them to the mason"), ["pick up four bricks", "give them to the mason"])
	eq(d().split("kick the barrel, then open the crate"), ["kick the barrel", "open the crate"])
	eq(d().split("look around; listen"), ["look around", "listen"])
	eq(d().split("take the bricks and the candle"), ["take the bricks and the candle"], "and between things stays")
	eq(d().split("hello and good day"), ["hello and good day"], "and between greetings stays")


func test_pronouns_stand_for_what_was_named() -> void:
	var x := d()
	x.last_thing = "barrel"
	x.last_many = "bricks"
	eq(x.resolve("open it"), "open barrel")
	eq(x.resolve("give them to the mason"), "give bricks to the mason")
	eq(x.resolve("kick it hard"), "kick barrel hard")
	eq(x.resolve("take these bricks"), "take these bricks", "these before a noun is not a pronoun")
	eq(x.resolve("what is that"), "what is barrel")
	eq(x.resolve("that is fine"), "that is fine", "that before a word is not the thing")


func bench() -> Bench:
	return Bench.new("res://content/ghost", "")


func test_through_the_bench() -> void:
	var b := bench()
	b.say("any work?")
	b.say("yes")
	var r: Dictionary = b.say("pick up four bricks and give them to the mason")
	check("You pick 4 bricks" in r["reply"], r["reply"])
	check("That'll do nicely" in r["reply"], r["reply"])
	eq(b.quests.state["mason.bricks"], "done")
	eq(r["parts"], ["pick up four bricks", "give bricks to the mason"])


func test_answering_an_ask_back() -> void:
	var b := bench()
	check("What do you want to kick?" in b.say("kick")["reply"])
	check("booms hollowly" in b.say("the barrel")["reply"], "the answer completes the command")
	check("booms hollowly" in b.say("again")["reply"], "again repeats it")
	check("booms hollowly" in b.say("kick it")["reply"], "it is the barrel")
	b.say("kick")
	eq(b.say("hello")["parse"].get("intent", ""), "greet", "an answer without a thing is just talk")
