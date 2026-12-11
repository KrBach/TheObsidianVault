extends RefCounted
## Talk with a scripted person: a sentence is parsed (parser.gd), the person's rules pick a line and
## its effects, and quests and reputation move. A portable module (ADR 0002): the person's lines are
## data (a persona file), and it works on the quest and reputation modules through their public calls.
##
## say("got any work, old man?") -> {reply, parse, deeds: [deed ids recorded], events: [quest events]}
##
## A persona file (content/ghost/personas/<id>.json):
##   person:    the person id in people.json (who gives quests and holds regard)
##   offer:     {quest: [lines]}  said when a quest is offered
##   accept:    {quest: [lines]}  said when it is taken
##   done:      {"quest:outcome" or quest: [lines]}  said once, when the quest ends
##   rules:     [{intent, item?, topic?, negated?, tone?: [..], state?: {...}, if?: condition,
##                do?: [effects], say: [lines], fail?: [lines]}]  the first matching rule speaks
##   fallback:  [lines]  for a sentence the parser didn't understand
##   ask_back:  "Did you mean {a} or {b}?", with intent_names: {intent: words}
##
## state keys: offered, available, active (true/false, about this person's quests), carrying (the
## player has the item named in the sentence), familiar_at_least (0..1).
## Effects: offer_next, accept, refuse, hand_over, "deed:<id>".
## Lines may use {title}, {hearsay}, {quest}, {stage}, {item}, {need}, {have}. Variants are taken in
## turn, so a line doesn't repeat until the others have been said.

const Parser := preload("res://systems/talk/parser.gd")

var parser
var persona: Dictionary = {}
var quests  # quests.gd
var facts  # facts.gd
var rep  # reputation.gd
var person := ""

# The state (to_dict / from_dict).
var turns: Dictionary = {}  # rule or line-set key -> how many times said (picks the next variant)
var announced: Dictionary = {}  # quest -> the outcome already spoken about


func _init(word_parser, persona_data: Dictionary, quest_module, fact_store, reputation) -> void:
	parser = word_parser
	persona = persona_data
	quests = quest_module
	facts = fact_store
	rep = reputation
	person = str(persona.get("person", ""))
	# Quests that ended before this talk began (a loaded save) were already spoken about.
	for q in quests.defs:
		if quests.defs[q].get("giver", "") == person and quests.state[q] in ["done", "failed"]:
			announced[q] = quests.outcome.get(q, "")


static func load_persona(path: String) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary else {}


## `parsed`: a reading from elsewhere (the model tier) in the parser's shape; empty: parse it here.
func say(text: String, parsed: Dictionary = {}) -> Dictionary:
	var p: Dictionary = parsed if not parsed.is_empty() else parser.parse(text)
	var ctx := {"parse": p, "lines": [], "deeds": [], "quest": "", "need": 0, "have": 0}
	quests.refresh()
	_announce(ctx)  # quests that ended since we last spoke (a flag set elsewhere)
	if p["status"] == "not_understood":
		ctx["lines"].append(_pick("fallback", persona.get("fallback", ["I don't follow."]), ctx))
	elif p["status"] == "ask_back":
		var names: Dictionary = persona.get("intent_names", {})
		ctx["lines"].append(str(persona.get("ask_back", "Did you mean {a} or {b}?")).format({
			"a": names.get(p["candidates"][0], p["candidates"][0]), "b": names.get(p["candidates"][1], p["candidates"][1])}))
	else:
		var rules: Array = persona.get("rules", [])
		for i in rules.size():
			if _matches(rules[i], p):
				_run(i, rules[i], ctx)
				break
	_tone_deed(p, ctx)
	var events: Array = quests.refresh()
	_announce(ctx)
	return {"reply": " ".join(ctx["lines"]).strip_edges(), "parse": p, "deeds": ctx["deeds"], "events": events}


# --- Rules ---------------------------------------------------------------------------------------

func _matches(rule: Dictionary, p: Dictionary) -> bool:
	if rule.has("intent") and rule["intent"] != p["intent"]:
		return false
	if rule.has("item") and rule["item"] != p["item"]:
		return false
	if rule.has("topic") and rule["topic"] != p["topic"]:
		return false
	if rule.has("negated") and bool(rule["negated"]) != bool(p["negated"]):
		return false
	if rule.has("tone") and not p["tone"] in rule["tone"]:
		return false
	var st: Dictionary = rule.get("state", {})
	if st.has("offered") and bool(st["offered"]) != (quests.offered_by(person) != ""):
		return false
	if st.has("available") and bool(st["available"]) != (not quests.available_from(person).is_empty()):
		return false
	if st.has("active") and bool(st["active"]) != (not quests.active_from(person).is_empty()):
		return false
	if st.has("carrying") and bool(st["carrying"]) != (p["item"] != "" and facts.count(p["item"]) > 0):
		return false
	if st.has("familiar_at_least") and rep.familiarity(person) < float(st["familiar_at_least"]):
		return false
	if rule.has("if") and not quests.check(rule["if"]):
		return false
	return true


func _run(index: int, rule: Dictionary, ctx: Dictionary) -> void:
	for effect in rule.get("do", []):
		if not _effect(str(effect), ctx):
			ctx["lines"].append(_pick("fail%d" % index, rule.get("fail", ["That won't do."]), ctx))
			return
	if rule.has("say"):
		ctx["lines"].append(_pick("rule%d" % index, rule["say"], ctx))


## Runs one effect; false when it can't be done (the rule's fail lines are said instead).
func _effect(effect: String, ctx: Dictionary) -> bool:
	if effect.begins_with("deed:"):
		_deed(effect.substr(5), ctx)
		return true
	match effect:
		"offer_next":
			var avail: Array = quests.available_from(person)
			if avail.is_empty():
				return false
			ctx["quest"] = avail[0]
			quests.offer(avail[0])
			ctx["lines"].append(_pick("offer:" + avail[0], persona.get("offer", {}).get(avail[0], ["I've a job for you: {quest}."]), ctx))
		"accept":
			var q: String = quests.offered_by(person)
			if q == "":
				return false
			ctx["quest"] = q
			quests.accept(q)
			ctx["lines"].append(_pick("accept:" + q, persona.get("accept", {}).get(q, ["Good."]), ctx))
		"refuse":
			var q: String = quests.offered_by(person)
			if q == "":
				return false
			ctx["quest"] = q
			quests.refuse(q)
		"hand_over":
			var p: Dictionary = ctx["parse"]
			var item: String = p["item"]
			if item == "":
				return false
			var n := _amount(item, p["quantity"])
			ctx["need"] = n
			ctx["have"] = facts.count(item)
			if not facts.hand_over(item, person, n):
				return false
		_:
			return false
	return true


## How many to hand over: what was said, or else what this person's active quest still needs, or 1.
func _amount(item: String, said) -> int:
	if said is int:
		return said
	if str(said) == "all":
		return facts.count(item)
	for q in quests.active_from(person):
		var stages: Array = quests.defs[q].get("stages", [])
		var s: int = quests.stage[q]
		if s < stages.size():
			var goal: Dictionary = stages[s].get("goal", {})
			if goal.get("given", "") == item:
				return maxi(1, int(goal.get("count", 1)) - facts.given_count(item, person))
	return 1


func _deed(deed: String, ctx: Dictionary) -> void:
	if rep and not rep.record(deed, person).is_empty():
		ctx["deeds"].append(deed)


## Rudeness is a deed even when the words are about something else; so is effusive warmth. Tone is a
## weak signal (ADR 0001): the deeds are small, and insults and threats already carry their own.
func _tone_deed(p: Dictionary, ctx: Dictionary) -> void:
	if p["tone"] in ["curt", "hostile"] and not p["intent"] in ["insult", "threaten"]:
		_deed("talk_down", ctx)
	elif p["tone"] == "effusive" and p["intent"] != "praise":
		_deed("praise", ctx)


func _announce(ctx: Dictionary) -> void:
	for q in quests.defs:
		if quests.defs[q].get("giver", "") != person or not quests.state[q] in ["done", "failed"]:
			continue
		var end: String = quests.outcome.get(q, "")
		if announced.get(q, null) == end:
			continue
		announced[q] = end
		ctx["quest"] = q
		var done: Dictionary = persona.get("done", {})
		var lines = done.get(q + ":" + end, done.get(q, null))
		if lines != null:
			ctx["lines"].append(_pick("done:" + q + ":" + end, lines, ctx))


# --- Lines ---------------------------------------------------------------------------------------

func _pick(key: String, lines: Array, ctx: Dictionary) -> String:
	if lines.is_empty():
		return ""
	var n := int(turns.get(key, 0))
	turns[key] = n + 1
	return _fill(str(lines[n % lines.size()]), ctx)


func _fill(line: String, ctx: Dictionary) -> String:
	var q: String = ctx["quest"]
	if q == "" and not quests.active_from(person).is_empty():
		q = quests.active_from(person)[0]
	var stage_text := ""
	if q != "" and quests.defs.has(q):
		var stages: Array = quests.defs[q].get("stages", [])
		var s: int = mini(quests.stage.get(q, 0), stages.size() - 1)
		stage_text = str(stages[s].get("text", "")).trim_suffix(".").to_lower() if s >= 0 else ""
	return line.format({
		"title": rep.title_text() if rep else "",
		"hearsay": rep.hearsay(person) if rep else "",
		"quest": str(quests.defs.get(q, {}).get("title", "")) if q != "" else "",
		"stage": stage_text,
		"item": str(ctx["parse"].get("item", "")),
		"need": ctx["need"], "have": ctx["have"]})


func to_dict() -> Dictionary:
	return {"turns": turns.duplicate(), "announced": announced.duplicate()}


func from_dict(d: Dictionary) -> void:
	turns = {}
	for k in d.get("turns", {}):
		turns[k] = int(d["turns"][k])  # JSON brings numbers back as floats
	for q in d.get("announced", {}):
		announced[q] = str(d["announced"][q])
