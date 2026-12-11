extends "res://tests/test_case.gd"
## The debug console (godot/systems/console) and the ghost bench's commands (godot/ghost/ghost_bench.gd).

const Console := preload("res://systems/console/console.gd")
const Bench := preload("res://ghost/ghost_bench.gd")


func bench() -> Bench:
	return Bench.new("res://content/ghost", "")  # no save file in tests


func test_commands_help_and_typos() -> void:
	var c := Console.new()
	c.register("flag", func(args, _rest): return ["set " + " ".join(args)], "flag <name>", "Set a flag.")
	eq(c.run("flag kobold spared"), ["set kobold spared"])
	eq(c.run("flg kobold"), ["Unknown command 'flg'. Did you mean flag? Type help."])
	check(c.run("help").size() == 2, "help lists both commands")
	eq(c.run("help flag"), ["flag <name>", "  Set a flag."])
	eq(c.run("   "), [])
	eq(c.history, ["flag kobold spared", "flg kobold", "help", "help flag"])


func test_numbers_set_or_nudge() -> void:
	eq(Console.number("7", 3.0), 7.0)
	eq(Console.number("+2", 3.0), 5.0)
	eq(Console.number("-3", 3.0), 0.0)
	eq(Console.number("=-3", 3.0), -3.0)
	eq(Console.number("lots", 3.0), null)


## The mason slice played from the console alone (flags only, as OWNER asked).
func test_the_mason_slice_from_the_console() -> void:
	var b := bench()
	check("four more bricks" in b.run("say any work for me?")[0], "the offer")
	b.run("say yes")
	b.run("give bricks 4")
	var done := b.run("say here are the bricks")
	check("That'll do nicely" in done[0], done[0])
	check(done.any(func(l): return "mason.bricks is now done" in l), "the console notes the quest ending: %s" % [done])
	b.run("say any more work?")
	b.run("say sure")
	b.run("flag kobold spared")
	check("Thanks for nothing" in b.run("say hello")[0])
	var why := b.run("why mason.hammer")
	check(why.any(func(l): return "✗ mason regards you at least 10" in l), "why: %s" % [why])
	b.run("faction masons 40")
	check(b.run("quest mason.hammer")[0].begins_with("mason.hammer: available"), "a nudge opens it")


func test_setting_numbers() -> void:
	var b := bench()
	eq(b.run("regard mason 12")[0].begins_with("mason's regard: 12.0"), true)
	check(b.run("regard mason +3")[0].begins_with("mason's regard: 15.0"))
	eq(b.run("faction grove =-20"), ["the Grove: -20.0"])
	check("Peaceful Protector" in b.run("coord law=0.3 good=0.7 industry=0.8 nature=0.1 magic=0.1")[0])
	check(b.run("deed kobold_spared mason")[0].begins_with("kobold_spared: "), "a deed lists who moved")
	check(b.run("ledger mason")[0].begins_with("kobold_spared"))
	check(b.run("why grove").size() >= 2, "why a faction lists the deeds")
	eq(b.run("quest mason.kobold done killed"), ["mason.kobold is done (killed)."])
	eq(b.run("reset"), ["Everything forgotten. The ghost is the mason."])
	eq(b.rep.regard["mason"], 0.0)


func test_saving_to_a_file_and_back() -> void:
	var path := "user://test_ghost_save.json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var b := Bench.new("res://content/ghost", path)
	b.run("say any work?")
	b.run("say yes")
	b.run("flag kobold spared")
	var again := Bench.new("res://content/ghost", path)
	eq(again.quests.state["mason.bricks"], "active")
	eq(again.facts.flag("kobold"), "spared")
	eq(again.talks["mason"].turns, b.talks["mason"].turns, "the lines go on where they left off")
	DirAccess.remove_absolute(path)


func test_the_view_sends_lines_and_walks_the_history() -> void:
	var v = preload("res://systems/console/console_view.gd").new()
	var sent := []
	v.submitted.connect(func(l): sent.append(l))
	v._on_submit("flag kobold spared")
	v._on_submit("   ")
	eq(sent, ["flag kobold spared"], "blank lines aren't sent")
	check("flag kobold spared" in v.output.get_parsed_text(), "the line is echoed")
	v.print_lines(["[not markup]"])
	check("[not markup]" in v.output.get_parsed_text(), "brackets are shown as typed")
	var up := InputEventKey.new()
	up.keycode = KEY_UP
	up.pressed = true
	v._on_key(up)
	eq(v.input.text, "flag kobold spared")
	v.free()
