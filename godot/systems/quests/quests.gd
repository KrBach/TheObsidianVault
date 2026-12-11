extends RefCounted
## Quests (a portable module, ADR 0002): a quest states a goal, not a method. Its stages check
## conditions on the world (facts.gd: flags, items, what was handed to whom; and how people regard the
## player), never how they came true; the route the player took is a deed, which the game hands to the
## reputation module. See README.md beside this file.
##
## States: locked -> available (its offer_if holds) -> offered -> active -> done or failed. Every end
## has an outcome ("done", "spared", "failed" ...), and other quests and lines can gate on it.
##
## Conditions (data, as in quests.json):
##   {"flag": "kobold"}                         the flag is set at all
##   {"flag": "kobold", "is": "spared"}         the flag has that value
##   {"flag": "kobold", "in": ["killed", "spared"]}
##   {"has": "bricks", "count": 4}              the player carries at least 4
##   {"given": "bricks", "to": "mason", "count": 4}
##   {"quest": "mason.bricks", "state": "done"} or {"quest": ..., "outcome": "spared"}
##   {"view": "mason", "at_least": 10}          or "below"; what the person thinks of the player
##   {"all": [...]}, {"any": [...]}, {"not": {...}}, {"x_of": 2, "of": [...]}

const STATES := ["locked", "available", "offered", "active", "done", "failed"]

var defs: Dictionary = {}  # quest id -> definition
var facts  # facts.gd
var view_of: Callable  # person -> float; how a person regards the player (reputation.view)
var on_deed: Callable  # (deed, target, witnesses) -> void; the route taken, for reputation

# The state (to_dict / from_dict).
var state: Dictionary = {}  # quest id -> one of STATES
var stage: Dictionary = {}  # quest id -> index of the active stage
var outcome: Dictionary = {}  # quest id -> outcome id, once done or failed


func _init(definitions: Dictionary, facts_store, view: Callable = Callable(), deed: Callable = Callable()) -> void:
	defs = definitions
	facts = facts_store
	view_of = view
	on_deed = deed
	for q in defs:
		state[q] = "locked"
		stage[q] = 0
	refresh()


static func load_definitions(path: String) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary else {}


# --- Moving quests along -------------------------------------------------------------------------

## Re-checks every quest: locked ones whose gate opened become available (and back, if it closed),
## active ones advance their stages, finish or fail. Returns what happened, in order:
## [{quest, event: "available" | "stage" | "done" | "failed", outcome?}].
func refresh() -> Array:
	var events := []
	for q in defs:
		var d: Dictionary = defs[q]
		match state[q]:
			"locked":
				if check(d.get("offer_if", {})):
					state[q] = "available"
					events.append({"quest": q, "event": "available"})
			"available":
				if not check(d.get("offer_if", {})):
					state[q] = "locked"
			"active":
				events.append_array(_advance(q))
	return events


func _advance(q: String) -> Array:
	var d: Dictionary = defs[q]
	var events := []
	if d.has("fail_if") and check(d["fail_if"]):
		_finish(q, "failed", "failed", {})
		return [{"quest": q, "event": "failed", "outcome": "failed"}]
	var stages: Array = d.get("stages", [])
	while stage[q] < stages.size() and check(stages[stage[q]].get("goal", {})):
		stage[q] += 1
		if stage[q] < stages.size():
			events.append({"quest": q, "event": "stage", "stage": stage[q]})
	if stage[q] >= stages.size():
		var end := _pick_outcome(q)
		_finish(q, "done", end.get("id", "done"), end)
		events.append({"quest": q, "event": "done", "outcome": outcome[q]})
	return events


func _pick_outcome(q: String) -> Dictionary:
	for o in defs[q].get("outcomes", []):
		if check(o.get("when", {})):
			return o
	return {"id": "done"}


func _finish(q: String, new_state: String, end: String, o: Dictionary) -> void:
	state[q] = new_state
	outcome[q] = end
	for item in o.get("take", {}):
		facts.add_item(item, -int(o["take"][item]))
	for f in o.get("set", {}):
		facts.set_flag(f, o["set"][f])
	if o.has("deed") and on_deed.is_valid():
		on_deed.call(o["deed"], o.get("target", ""), o.get("witnesses", []))


## The quests a person can offer now, in the order they are defined.
func available_from(giver: String) -> Array:
	var out := []
	for q in defs:
		if defs[q].get("giver", "") == giver and state[q] == "available":
			out.append(q)
	return out


## The quest a person has offered and not yet had an answer to, or "".
func offered_by(giver: String) -> String:
	for q in defs:
		if defs[q].get("giver", "") == giver and state[q] == "offered":
			return q
	return ""


func active_from(giver: String) -> Array:
	var out := []
	for q in defs:
		if defs[q].get("giver", "") == giver and state[q] == "active":
			out.append(q)
	return out


func offer(q: String) -> bool:
	if state.get(q, "") != "available":
		return false
	state[q] = "offered"
	return true


func accept(q: String) -> Array:
	if state.get(q, "") != "offered":
		return []
	state[q] = "active"
	stage[q] = 0
	return refresh()


func refuse(q: String) -> void:
	if state.get(q, "") == "offered":
		state[q] = "available"


## Sets a quest's state directly (the console). "done" and "failed" take an outcome; no deeds are
## recorded, since nothing happened in the world.
func set_state(q: String, new_state: String, end: String = "") -> bool:
	if not defs.has(q) or not new_state in STATES:
		return false
	if state[q] != new_state:
		stage[q] = 0  # a quest set active again starts from its first stage
	state[q] = new_state
	if new_state in ["done", "failed"]:
		outcome[q] = end if end != "" else new_state
	else:
		outcome.erase(q)
	refresh()
	return true


# --- Conditions ----------------------------------------------------------------------------------

func check(cond: Dictionary) -> bool:
	return explain(cond)["ok"]


## A condition's result with the reason: {ok, text, parts?}. Powers the console's `why`.
func explain(cond: Dictionary) -> Dictionary:
	if cond.is_empty():
		return {"ok": true, "text": "always"}
	if cond.has("all") or cond.has("any") or cond.has("x_of"):
		var parts := []
		var passed := 0
		var list: Array = cond.get("all", cond.get("any", cond.get("of", [])))
		for c in list:
			var r := explain(c)
			parts.append(r)
			passed += 1 if r["ok"] else 0
		var need := list.size() if cond.has("all") else (1 if cond.has("any") else int(cond["x_of"]))
		var label := "all of" if cond.has("all") else ("any of" if cond.has("any") else "%d of" % need)
		return {"ok": passed >= need, "text": "%s (%d/%d)" % [label, passed, list.size()], "parts": parts}
	if cond.has("not"):
		var r := explain(cond["not"])
		return {"ok": not r["ok"], "text": "not: " + r["text"], "parts": [r]}
	if cond.has("flag"):
		var v = facts.flag(cond["flag"])
		var ok: bool
		var want := ""
		if cond.has("is"):
			ok = v != null and str(v) == str(cond["is"])
			want = " is %s" % cond["is"]
		elif cond.has("in"):
			ok = v != null and str(v) in cond["in"].map(func(x): return str(x))
			want = " in %s" % ", ".join(cond["in"].map(func(x): return str(x)))
		else:
			ok = v != null and not (v is bool and v == false)
		return {"ok": ok, "text": "flag %s%s (now %s)" % [cond["flag"], want, "unset" if v == null else str(v)]}
	if cond.has("has"):
		var n: int = facts.count(cond["has"])
		var need := int(cond.get("count", 1))
		return {"ok": n >= need, "text": "carry %d %s (have %d)" % [need, cond["has"], n]}
	if cond.has("given"):
		var n: int = facts.given_count(cond["given"], cond.get("to", ""))
		var need := int(cond.get("count", 1))
		return {"ok": n >= need, "text": "give %d %s to %s (given %d)" % [need, cond["given"], cond.get("to", ""), n]}
	if cond.has("quest"):
		var q: String = cond["quest"]
		var s: String = state.get(q, "unknown")
		if cond.has("outcome"):
			var o: String = outcome.get(q, "")
			return {"ok": o == str(cond["outcome"]), "text": "%s ended %s (now %s)" % [q, cond["outcome"], o if o != "" else s]}
		var want_state := str(cond.get("state", "done"))
		return {"ok": s == want_state, "text": "%s is %s (now %s)" % [q, want_state, s]}
	if cond.has("view"):
		var p: String = cond["view"]
		var v := float(view_of.call(p)) if view_of.is_valid() else 0.0
		if cond.has("at_least"):
			return {"ok": v >= float(cond["at_least"]), "text": "%s regards you at least %s (now %.1f)" % [p, cond["at_least"], v]}
		return {"ok": v < float(cond.get("below", 0)), "text": "%s regards you below %s (now %.1f)" % [p, cond.get("below", 0), v]}
	return {"ok": false, "text": "unknown condition %s" % JSON.stringify(cond)}


## Why a quest is where it is: its state, outcome, and each gate or goal explained.
func why(q: String) -> Dictionary:
	if not defs.has(q):
		return {}
	var d: Dictionary = defs[q]
	var out := {"quest": q, "state": state[q], "outcome": outcome.get(q, ""), "offer_if": explain(d.get("offer_if", {}))}
	var stages: Array = d.get("stages", [])
	if state[q] == "active" and stage[q] < stages.size():
		out["goal"] = explain(stages[stage[q]].get("goal", {}))
	return out


## why() as indented lines, for the console.
static func why_lines(r: Dictionary, indent: String = "") -> Array:
	var out := ["%s%s %s" % [indent, "✓" if r["ok"] else "✗", r["text"]]]
	for p in r.get("parts", []):
		out.append_array(why_lines(p, indent + "  "))
	return out


# --- Saving --------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"state": state.duplicate(), "stage": stage.duplicate(), "outcome": outcome.duplicate()}


func from_dict(d: Dictionary) -> void:
	for q in d.get("state", {}):
		if defs.has(q) and d["state"][q] in STATES:
			state[q] = d["state"][q]
	for q in d.get("stage", {}):
		if defs.has(q):
			stage[q] = int(d["stage"][q])
	for q in d.get("outcome", {}):
		if defs.has(q):
			outcome[q] = str(d["outcome"][q])
