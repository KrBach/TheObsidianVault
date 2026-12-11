extends "res://tests/test_case.gd"
## Every scripted run in godot/content/ghost/playthroughs/ (the ghost test bench): lines said to the
## ghost and console lines, each checked against what must be true after it. A failure names the file
## and the step.

const Bench := preload("res://ghost/ghost_bench.gd")
const DIR := "res://content/ghost/playthroughs"


func test_every_playthrough() -> void:
	var files := Array(DirAccess.get_files_at(DIR)).filter(func(f): return f.ends_with(".json"))
	files.sort()
	check(files.size() >= 5, "the slice's five runs are there")
	for f in files:
		var run = JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join(f)))
		if not run is Dictionary:
			failures.append("%s: not JSON" % f)
			continue
		_play(f, run)


func _play(file: String, run: Dictionary) -> void:
	var b := Bench.new("res://content/ghost", "")
	var steps: Array = run.get("steps", [])
	for i in steps.size():
		var step: Dictionary = steps[i]
		var where := "%s step %d (%s)" % [file, i + 1, step.get("say", step.get("run", ""))]
		var reply := ""
		var parse := {}
		var deeds := []
		if step.has("say"):
			var r: Dictionary = b.say(step["say"])
			reply = r["reply"]
			parse = r["parse"]
			deeds = r["deeds"]
		elif step.has("run"):
			reply = "\n".join(b.run(step["run"]))
		_expect(b, step.get("expect", {}), reply, parse, deeds, where)
	_expect(b, run.get("end", {}), "", {}, [], file + " at the end")


func _expect(b: Bench, e: Dictionary, reply: String, parse: Dictionary, deeds: Array, where: String) -> void:
	if e.has("reply_has"):
		var any: Array = e["reply_has"] if e["reply_has"] is Array else [e["reply_has"]]
		check(any.any(func(t): return str(t) in reply), "%s: the reply '%s' should have %s" % [where, reply, any])
	if e.has("reply_not"):
		check(not str(e["reply_not"]) in reply, "%s: the reply '%s' should not have '%s'" % [where, reply, e["reply_not"]])
	if e.has("intent"):
		eq(parse.get("intent", ""), e["intent"], where + ": intent")
	if e.has("deeds"):
		eq(deeds, e["deeds"], where + ": deeds")
	for q in e.get("state", {}):
		eq(b.quests.state.get(q, ""), e["state"][q], "%s: %s's state" % [where, q])
	for q in e.get("outcome", {}):
		eq(b.quests.outcome.get(q, ""), e["outcome"][q], "%s: %s's outcome" % [where, q])
	for p in e.get("view_at_least", {}):
		check(b.rep.view(p) >= float(e["view_at_least"][p]), "%s: %s's view %.1f should be at least %s" % [where, p, b.rep.view(p), e["view_at_least"][p]])
	for p in e.get("view_below", {}):
		check(b.rep.view(p) < float(e["view_below"][p]), "%s: %s's view %.1f should be below %s" % [where, p, b.rep.view(p), e["view_below"][p]])
	for f in e.get("standing_above", {}):
		check(b.rep.standing[f] > float(e["standing_above"][f]), "%s: %s at %.1f should be above %s" % [where, f, b.rep.standing[f], e["standing_above"][f]])
	for f in e.get("standing_below", {}):
		check(b.rep.standing[f] < float(e["standing_below"][f]), "%s: %s at %.1f should be below %s" % [where, f, b.rep.standing[f], e["standing_below"][f]])
	for item in e.get("carrying", {}):
		eq(b.facts.count(item), int(e["carrying"][item]), "%s: carrying %s" % [where, item])
	if e.has("title"):
		eq(b.rep.title_text(), e["title"], where + ": title")
