extends RefCounted
## The ghost test bench (godot-plan.md "Reputation test bench"): the demo's glue between the portable
## modules (systems/reputation, quests, talk, console) and the ghost's content (content/ghost/). It
## owns the state, saves it in a Godot file (no server, ADR 0002), and gives the debug console its
## commands. The ghost in the cellar talks through say().

const Reputation := preload("res://systems/reputation/reputation.gd")
const Quests := preload("res://systems/quests/quests.gd")
const Facts := preload("res://systems/quests/facts.gd")
const Parser := preload("res://systems/talk/parser.gd")
const Talk := preload("res://systems/talk/talk.gd")
const Console := preload("res://systems/console/console.gd")

const CONTENT := "res://content/ghost"
const SAVE := "user://ghost.json"

var content_dir := CONTENT
var save_path := SAVE  # "" never saves (tests)
var rep
var facts
var quests
var parser
var talks: Dictionary = {}  # persona id -> Talk
var personas: Dictionary = {}  # persona id -> its file's data
var persona := ""  # who the ghost is now
var console


func _init(content: String = CONTENT, save_to: String = SAVE) -> void:
	content_dir = content
	save_path = save_to
	_build()
	load_state()
	console = Console.new()
	_register_commands()


func _build() -> void:
	rep = Reputation.new(Reputation.load_content(content_dir))
	facts = Facts.new()
	quests = Quests.new(Quests.load_definitions(content_dir.path_join("quests.json")), facts, rep.view, rep.record)
	parser = Parser.new(Parser.load_words(content_dir.path_join("words.json")))
	personas = {}
	talks = {}
	var dir := content_dir.path_join("personas")
	var files := Array(DirAccess.get_files_at(dir)) if DirAccess.dir_exists_absolute(dir) else []
	files.sort()
	for f in files:
		if f.ends_with(".json"):
			var id: String = f.get_basename()
			personas[id] = Talk.load_persona(dir.path_join(f))
			talks[id] = Talk.new(parser, personas[id], quests, facts, rep)
	if persona == "" or not personas.has(persona):
		persona = personas.keys()[0] if not personas.is_empty() else ""


## The ghost's answer to a line typed at it, as the current persona.
func say(text: String) -> Dictionary:
	if not talks.has(persona):
		return {"reply": "...", "parse": {}, "deeds": [], "events": []}
	var r: Dictionary = talks[persona].say(text)
	save_state()
	return r


func persona_name() -> String:
	return str(personas.get(persona, {}).get("name", persona))


## What the ghost would answer to a line now, changing nothing (the panel's preview).
func dry_say(text: String) -> Dictionary:
	if not talks.has(persona):
		return {"reply": "...", "parse": {}, "deeds": [], "events": []}
	var keep := {"rep": rep.to_dict(), "facts": facts.to_dict(), "quests": quests.to_dict(), "talk": talks[persona].to_dict()}
	var r: Dictionary = talks[persona].say(text)
	rep.from_dict(keep["rep"])
	facts.from_dict(keep["facts"])
	quests.from_dict(keep["quests"])
	talks[persona].from_dict(keep["talk"])
	talks[persona].announced = keep["talk"]["announced"].duplicate()
	return r


## The person the ghost is now (in people.json), e.g. "mason".
func person() -> String:
	return talks[persona].person if talks.has(persona) else ""


## Sets how well a person knows you: their ledger padded (or cut) to n entries. Padding entries are
## marked "preset" and change no regard.
func set_familiar(who: String, n: int) -> void:
	if not rep.ledger.has(who):
		return
	var l: Array = rep.ledger[who]
	while l.size() > n:
		l.pop_back()
	while l.size() < n:
		l.append({"deed": "known", "delta": 0.0, "as": "preset"})


## A preset from presets.json: the coordinate, standings, regard and familiarity at once.
func apply_preset(name: String) -> bool:
	var all = JSON.parse_string(FileAccess.get_file_as_string(content_dir.path_join("presets.json"))) if FileAccess.file_exists(content_dir.path_join("presets.json")) else null
	if not all is Dictionary or not all.has(name):
		return false
	var p: Dictionary = all[name]
	rep.set_coord(p.get("coord", {}))
	for f in p.get("standing", {}):
		rep.set_standing(f, float(p["standing"][f]))
	for who in p.get("regard", {}):
		rep.set_regard(who, float(p["regard"][who]))
	for who in p.get("familiar", {}):
		set_familiar(who, int(p["familiar"][who]))
	quests.refresh()
	save_state()
	return true


static func preset_names(dir: String = CONTENT) -> Array:
	var all = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("presets.json"))) if FileAccess.file_exists(dir.path_join("presets.json")) else null
	return all.keys() if all is Dictionary else []


# --- Saving --------------------------------------------------------------------------------------

func save_state() -> void:
	if save_path == "":
		return
	var talk_state := {}
	for id in talks:
		talk_state[id] = talks[id].to_dict()
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"persona": persona, "rep": rep.to_dict(), "facts": facts.to_dict(),
			"quests": quests.to_dict(), "talks": talk_state}, " "))


func load_state() -> void:
	if save_path == "" or not FileAccess.file_exists(save_path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not d is Dictionary:
		return
	if personas.has(str(d.get("persona", ""))):
		persona = d["persona"]
	rep.from_dict(d.get("rep", {}))
	facts.from_dict(d.get("facts", {}))
	quests.from_dict(d.get("quests", {}))
	for id in d.get("talks", {}):
		if talks.has(id):
			talks[id].from_dict(d["talks"][id])
	quests.refresh()


func reset() -> void:
	var keep := persona
	persona = ""
	_build()
	if personas.has(keep):
		persona = keep
	save_state()


# --- Console commands ----------------------------------------------------------------------------

## Runs a console line; any quest whose state changed because of it is noted after the answer.
func run(line: String) -> Array:
	var before: Dictionary = quests.state.duplicate()
	var out: Array = console.run(line)
	quests.refresh()
	var word := line.strip_edges().get_slice(" ", 0).to_lower()
	for q in (quests.state if not word in ["quest", "reset"] else {}):  # those say it themselves
		if before.get(q, "") != quests.state[q] and quests.state[q] != "offered":
			out.append("  (%s is now %s%s)" % [q, quests.state[q],
				(", " + str(quests.outcome[q])) if quests.outcome.has(q) else ""])
	save_state()
	return out


func _register_commands() -> void:
	var c = console
	c.register("persona", _persona, "persona [id]", "Who the ghost is now, or switch it.")
	c.register("say", _say, "say <words>", "Talk to the ghost from here.")
	c.register("quests", _quests, "quests", "Every quest, its state and outcome.")
	c.register("quest", _quest, "quest <id> [state] [outcome]", "Show a quest, or set its state (and outcome).")
	c.register("flags", _flags, "flags", "Every flag set.")
	c.register("flag", _flag, "flag <name> [value]", "Set a flag (no value: true). flags lists them.")
	c.register("unflag", _unflag, "unflag <name>", "Clear a flag.")
	c.register("give", _give, "give <item> [n]", "Put items in your pockets (a negative n takes them).")
	c.register("items", _items, "items", "What you carry, and what you've handed over.")
	c.register("regard", _regard, "regard <person> [n|+n|-n|=-n]", "A person's own regard for you.")
	c.register("faction", _faction, "faction <id> [n|+n|-n|=-n]", "A faction's standing with you.")
	c.register("factions", _factions, "factions", "Every faction's standing.")
	c.register("coord", _coord, "coord [law=.. good=.. nature=..]", "Where you stand on the axes.")
	c.register("deed", _deed, "deed <id> [target]", "Do a deed, as if it happened.")
	c.register("ledger", _ledger, "ledger <person>", "What a person remembers of you.")
	c.register("why", _why, "why <quest|person|faction>", "Explain a quest's gates, a person's view or a faction's standing.")
	c.register("title", _title, "title", "Your title, and what the ghost has heard of you.")
	c.register("reset", _reset, "reset", "Forget everything: quests, flags, items, reputation.")
	c.register("preset", _preset, "preset [name]", "Set everything to a preset scenario, or list them.")
	c.register("panel", _panel, "panel", "Open the reputation panel (sliders and presets).")


func _persona(args: Array, _rest: String) -> Array:
	if args.is_empty():
		return ["The ghost is %s (%s). Personas: %s." % [persona, persona_name(), ", ".join(personas.keys())]]
	if not personas.has(args[0]):
		return ["No persona '%s'. Personas: %s." % [args[0], ", ".join(personas.keys())]]
	persona = args[0]
	return ["The ghost is now %s." % persona_name()]


func _say(_args: Array, rest: String) -> Array:
	return ["%s: %s" % [persona_name().capitalize(), say(rest)["reply"]]]


func _quests(_args: Array, _rest: String) -> Array:
	var out := []
	for q in quests.defs:
		out.append("%-14s %-9s %s  (%s)" % [q, quests.state[q], quests.outcome.get(q, ""), quests.defs[q].get("title", "")])
	return out


func _quest(args: Array, _rest: String) -> Array:
	if args.is_empty() or not quests.defs.has(args[0]):
		return ["Quests: %s." % ", ".join(quests.defs.keys())]
	if args.size() == 1:
		return _why_quest(args[0])
	if not quests.set_state(args[0], args[1], args[2] if args.size() > 2 else ""):
		return ["States: %s." % ", ".join(Quests.STATES)]
	return ["%s is %s%s." % [args[0], quests.state[args[0]], (" (" + quests.outcome[args[0]] + ")") if quests.outcome.has(args[0]) else ""]]


func _flags(_args: Array, _rest: String) -> Array:
	if facts.flags.is_empty():
		return ["No flags set."]
	var out := []
	for f in facts.flags:
		out.append("%s = %s" % [f, facts.flags[f]])
	return out


func _flag(args: Array, _rest: String) -> Array:
	if args.is_empty():
		return _flags(args, "")
	var value = true if args.size() < 2 else _value(args[1])
	facts.set_flag(args[0], value)
	return ["%s = %s" % [args[0], value]]


func _unflag(args: Array, _rest: String) -> Array:
	if args.is_empty():
		return ["unflag <name>"]
	facts.clear_flag(args[0])
	return ["%s cleared." % args[0]]


func _give(args: Array, _rest: String) -> Array:
	if args.is_empty():
		return ["give <item> [n]"]
	var n := int(args[1]) if args.size() > 1 and str(args[1]).is_valid_int() else 1
	facts.add_item(args[0], n)
	return ["You carry %d %s." % [facts.count(args[0]), args[0]]]


func _items(_args: Array, _rest: String) -> Array:
	var out := []
	for i in facts.items:
		out.append("carrying %d %s" % [facts.items[i], i])
	for g in facts.given:
		var parts: PackedStringArray = g.split(":")
		out.append("handed %d %s to %s" % [facts.given[g], parts[1], parts[0]])
	return out if not out.is_empty() else ["Empty pockets."]


func _regard(args: Array, _rest: String) -> Array:
	if args.is_empty() or not rep.people.has(args[0]):
		return ["People: %s." % ", ".join(rep.people.keys())]
	var p: String = args[0]
	if args.size() > 1:
		var v = Console.number(args[1], rep.regard[p])
		if v == null:
			return ["regard <person> [n|+n|-n|=-n]"]
		rep.set_regard(p, v)
	return ["%s's regard: %.1f (sees you at %.1f, familiarity %.0f%%)." % [p, rep.regard[p], rep.view(p), rep.familiarity(p) * 100]]


func _faction(args: Array, _rest: String) -> Array:
	if args.is_empty() or not rep.factions.has(args[0]):
		return ["Factions: %s." % ", ".join(rep.factions.keys())]
	var f: String = args[0]
	if args.size() > 1:
		var v = Console.number(args[1], rep.standing[f])
		if v == null:
			return ["faction <id> [n|+n|-n|=-n]"]
		rep.set_standing(f, v)
	return ["%s: %.1f" % [rep.factions[f].get("name", f), rep.standing[f]]]


func _factions(_args: Array, _rest: String) -> Array:
	var out := []
	for f in rep.factions:
		out.append("%-12s %6.1f  %s" % [f, rep.standing[f], rep.factions[f].get("name", "")])
	return out


func _coord(args: Array, _rest: String) -> Array:
	var values := {}
	for a in args:
		var kv: PackedStringArray = str(a).split("=")
		if kv.size() == 2 and kv[1].is_valid_float():
			values[kv[0]] = float(kv[1])
	if not values.is_empty():
		rep.set_coord(values)
	var c: Dictionary = rep.coord
	return ["law %.2f  good %.2f  nature %.2f  industry %.2f  magic %.2f  -> %s" % [
		c["law"], c["good"], c["nature"], c["industry"], c["magic"], rep.title_text()]]


func _deed(args: Array, _rest: String) -> Array:
	if args.is_empty() or not rep.deeds.has(args[0]):
		return ["Deeds: %s." % ", ".join(rep.deeds.keys())]
	var e: Dictionary = rep.record(args[0], args[1] if args.size() > 1 else "")
	var parts := []
	for f in e["factions"]:
		var d: Dictionary = e["factions"][f]
		var total: float = d["tags"] + d["override"] + d["relations"]
		if absf(total) > 0.05:
			parts.append("%s %+.1f" % [f, total])
	for p in e["people"]:
		parts.append("%s %+.1f" % [p, e["people"][p]])
	return ["%s: %s" % [args[0], ", ".join(parts) if not parts.is_empty() else "nobody minded"]]


func _ledger(args: Array, _rest: String) -> Array:
	if args.is_empty() or not rep.people.has(args[0]):
		return ["People: %s." % ", ".join(rep.people.keys())]
	var out := []
	for e in rep.ledger[args[0]]:
		out.append("%-18s %+.1f  (%s)" % [e["deed"], e["delta"], e["as"]])
	return out if not out.is_empty() else ["%s remembers nothing of you." % args[0]]


func _why(args: Array, _rest: String) -> Array:
	if args.is_empty():
		return ["why <quest|person|faction>"]
	var id: String = args[0]
	if quests.defs.has(id):
		return _why_quest(id)
	if rep.people.has(id):
		var w: Dictionary = rep.why_person(id)
		return ["%s sees you at %.1f: %.0f%% their own regard (%.1f), %.0f%% %s's standing (%.1f)." % [
			id, w["view"], w["familiarity"] * 100, w["regard"], (1.0 - w["familiarity"]) * 100,
			w["faction"] if w["faction"] != "" else "no faction", w["standing"]]]
	if rep.factions.has(id):
		var out := ["%s stands at %.1f:" % [rep.factions[id].get("name", id), rep.standing[id]]]
		for e in rep.why_faction(id):
			out.append("  %-18s tags %+.1f  override %+.1f  relations %+.1f" % [e["deed"], e["tags"], e["override"], e["relations"]])
		return out
	return ["Nothing called '%s'." % id]


func _why_quest(q: String) -> Array:
	var w: Dictionary = quests.why(q)
	var out := ["%s: %s%s" % [q, w["state"], (" (" + w["outcome"] + ")") if w["outcome"] != "" else ""], " offered when:"]
	out.append_array(Quests.why_lines(w["offer_if"], "  "))
	if w.has("goal"):
		out.append(" goal now:")
		out.append_array(Quests.why_lines(w["goal"], "  "))
	return out


func _title(_args: Array, _rest: String) -> Array:
	return ["You are a %s." % rep.title_text(), "%s has heard: %s" % [persona_name().capitalize(), rep.hearsay(talks[persona].person) if talks.has(persona) else ""]]


func _preset(_args: Array, rest: String) -> Array:
	if rest == "":
		return ["Presets: %s." % ", ".join(preset_names(content_dir))]
	if not apply_preset(rest):
		return ["No preset '%s'. Presets: %s." % [rest, ", ".join(preset_names(content_dir))]]
	return ["Preset '%s': you are a %s; %s sees you at %.1f." % [rest, rep.title_text(), person(), rep.view(person())]]


var on_panel := Callable()  # main.gd opens the panel


func _panel(_args: Array, _rest: String) -> Array:
	if on_panel.is_valid():
		on_panel.call()
		return ["The panel is open."]
	return ["No panel here."]


func _reset(_args: Array, _rest: String) -> Array:
	reset()
	return ["Everything forgotten. The ghost is %s." % persona_name()]


## A flag value typed at the console: true/false, a number, or the word itself.
static func _value(word: String):
	if word == "true":
		return true
	if word == "false":
		return false
	if word.is_valid_int():
		return int(word)
	return word
