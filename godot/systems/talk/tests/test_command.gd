extends "res://tests/test_case.gd"
## Commands at things (godot/systems/talk/command.gd): verbs, objects, second objects, manner,
## amounts, negation, "you can't", and asking back.

const Parser := preload("res://systems/talk/parser.gd")
const Command := preload("res://systems/talk/command.gd")


func c() -> Command:
	var things = JSON.parse_string(FileAccess.get_file_as_string("res://content/ghost/things.json"))
	return Command.new(Parser.new(Parser.load_words("res://content/ghost/words.json")), things)


func test_verb_and_object() -> void:
	var r := c().parse("kick the barrel")
	eq([r["status"], r["verb"], r["object"]], ["ok", "kick", "barrel"])
	eq(c().parse("examine the stone column")["object"], "column", "a two-word name")
	eq(c().parse("look at the candle")["verb"], "look")
	eq(c().parse("rummage through the crates")["verb"], "search")
	eq(c().parse("I kicked the keg")["verb"], "kick", "past tense")


func test_two_word_verbs_hold_their_object() -> void:
	var r := c().parse("pick the four old bricks up")
	eq([r["verb"], r["object"], r["quantity"]], ["take", "brick_heap", 4])
	eq(c().parse("blow the candle out")["verb"], "snuff", "blow ... out")
	eq(c().parse("put out the candle")["verb"], "snuff", "put out beats put")
	eq(c().parse("put the candle out")["verb"], "snuff")
	check(c().parse("pick the bricks up")["confidence"] < 1.0, "a split verb is a little less sure")


func test_amounts_and_all() -> void:
	eq(c().parse("pick up four bricks")["quantity"], 4)
	eq(c().parse("grab a couple of bricks")["quantity"], 2)
	eq(c().parse("take all the bricks")["quantity"], "all")
	eq(c().parse("take a brick")["quantity"], 1)


func test_second_objects() -> void:
	var r := c().parse("take three bricks from the heap")
	eq([r["object"], r["object2"], r["prep"]], ["brick_heap", "brick_heap", "from"])
	r = c().parse("put the brick on the crate")
	eq([r["status"], r["verb"], r["item"], r["object"], r["object2"], r["prep"]], ["ok", "put", "bricks", "", "crate", "on"])
	r = c().parse("throw a brick at the ghost")
	eq([r["verb"], r["item"], r["object2"], r["quantity"]], ["throw", "bricks", "ghost", 1])


func test_manner() -> void:
	eq(c().parse("gently touch the ghost")["manner"], "gentle")
	eq(c().parse("kick the heap hard")["manner"], "rough")
	eq(c().parse("quietly open the crate")["manner"], "quiet")
	eq(c().parse("kick the heap")["manner"], "")


func test_negation() -> void:
	check(c().parse("don't touch the candle")["negated"])
	check(c().parse("I will never kick the wall")["negated"])
	check(not c().parse("kick the wall, never mind the cost")["negated"], "a negator after the verb is not this verb's")


func test_cannot_and_ask_back() -> void:
	eq(c().parse("open the column")["status"], "cannot", "columns don't open")
	eq(c().parse("eat the barrel")["status"], "cannot")
	var r := c().parse("kick")
	eq(r["status"], "ask_back")
	eq(r["question"], "What do you want to kick?")
	r = c().parse("the barrel")
	eq(r["status"], "ask_back")
	eq(r["question"], "What do you want to do with the barrel?")
	eq(c().parse("look around")["status"], "ok", "look needs no thing")
	eq(c().parse("what a lovely day")["status"], "not_understood")


func test_typos_in_names_and_verbs() -> void:
	var r := c().parse("kick the barel")
	eq(r["object"], "barrel", "barel -> barrel (a name learnt from the things in view)")
	eq(c().parse("exmaine the crate")["verb"], "look", "exmaine -> examine")
	check(r["confidence"] < 1.0)
