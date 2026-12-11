extends RefCounted
## Commands at things: "pick up four bricks", "kick the barrel hard", "put the brick on the crate",
## "don't touch the candle", "gently touch the ghost". A portable module (ADR 0002) next to the talk
## parser, sharing its words (words.json: verbs, manners, preps) and its word handling (lemmas, typos,
## amounts). What is in view comes from the game, as a things table:
##
##   {id: {names: ["brick heap", "bricks", ...], affordances: ["look", "take", ...], person: "mason"?}}
##
## parse("pick four bricks up from the heap") ->
##   {status: "ok", verb: "take", object: "brick_heap", object2: "brick_heap", prep: "from",
##    item: "bricks", item_word: "bricks", manner: "", quantity: 4, negated: false,
##    confidence: 1.0, question: "", corrected: [], words: [...]}
##
## status: "ok"; "cannot" (the thing doesn't take that verb); "ask_back" (a verb but no thing, or a
## thing but no verb: `question` holds what to ask); "not_understood" (neither). This module only
## understands: what happens is the game's business.

const NEGATION_REACH := 3  # "don't ever kick": a negator at most this many words before the verb
const PARTICLE_GAP := 4  # "pick the four old bricks up": words allowed inside a two-word verb
const ITEM_VERBS := ["put", "throw"]  # verbs whose first object is something you carry
const OBJECTLESS := ["look", "listen", "smell", "sit"]  # fine without a thing: look around, listen

var parser
var things: Dictionary = {}
var _names: Array = []  # [words: PackedStringArray, thing id, name] longest first


func _init(talk_parser, things_in_view: Dictionary = {}) -> void:
	parser = talk_parser
	set_things(things_in_view)


## What is in view now; their names become words the parser knows (so "barels" mends to "barrels").
func set_things(things_in_view: Dictionary) -> void:
	things = {}
	_names = []
	for id in things_in_view:
		if str(id).begins_with("_"):
			continue
		things[id] = things_in_view[id]
		for name in things_in_view[id].get("names", []):
			parser.learn(str(name), true)
			_names.append([str(name).split(" ", false), id, str(name)])
	_names.sort_custom(func(a, b): return a[0].size() > b[0].size())


func parse(text: String) -> Dictionary:
	var fixes := []
	var w: PackedStringArray = parser.normalise(parser.tokens(text), fixes)
	var res := {"status": "not_understood", "verb": "", "object": "", "object2": "", "prep": "", "item": "",
		"item_word": "", "manner": "", "quantity": null, "negated": false, "confidence": 0.0, "question": "",
		"corrected": fixes, "words": Array(w), "unexplained": []}
	var used := {}
	var v := _verb(w)
	if not v.is_empty():
		res["verb"] = v["verb"]
		for k in v["at"]:
			used[k] = true
	var found := _things(w, used)
	var items: Dictionary = parser.words.get("items", {})
	for i in w.size():  # something you carry, named by its item word
		if res["item"] == "":
			for item in items:
				if w[i] in items[item]:
					res["item"] = item
					res["item_word"] = w[i]
	res["manner"] = _manner(w)
	res["quantity"] = parser.quantity_of(w)
	# The first thing named is the object; a later one after a preposition is the second object. With
	# put and throw, a carried item named in the sentence is what moves, so the things are where it goes.
	var preps: Array = parser.words.get("preps", [])
	var moving: bool = res["verb"] in ITEM_VERBS and res["item"] != ""
	var rest := found
	var lo := 0
	if moving:
		rest = found.filter(func(f): return not w[f["end"]] in items[res["item"]])
	elif not found.is_empty():
		res["object"] = found[0]["id"]
		if res["item_word"] == "":
			res["item_word"] = found[0]["word"]
		rest = found.slice(1)
		lo = found[0]["end"] + 1
	for g in rest:
		for k in range(g["start"] - 1, lo - 1, -1):
			if w[k] in preps:
				res["object2"] = g["id"]
				res["prep"] = w[k]
				break
		if res["object2"] != "":
			break
	if moving and res["object2"] == "" and not rest.is_empty():
		res["object2"] = rest[0]["id"]
	if not v.is_empty():
		res["negated"] = _negated(w, v["at"][0])
	res["confidence"] = (1.0 if v.get("tight", true) else 0.9) * pow(0.9, fixes.size())
	var named := used.duplicate()
	for f in found:
		for k in range(f["start"], f["end"] + 1):
			named[k] = true
	var loose := []
	for k in w.size():
		if not named.has(k) and not w[k] in preps and parser.unexplained(PackedStringArray([w[k]]), {}).size() > 0 \
				and _manner(PackedStringArray([w[k]])) == "":
			loose.append(w[k])
	res["unexplained"] = loose
	res["confidence"] *= pow(parser.UNEXPLAINED_COST, loose.size())
	# What it comes to.
	if res["verb"] == "":
		if res["object"] != "":
			res["status"] = "ask_back"
			res["question"] = "What do you want to do with the %s?" % name_of(res["object"])
		return res
	if res["object"] == "" and not (res["verb"] in ITEM_VERBS and res["item"] != ""):
		if res["verb"] in OBJECTLESS:
			res["status"] = "ok"
		else:
			res["status"] = "ask_back"
			res["question"] = "What do you want to %s?" % res["verb"]
		return res
	var target: String = res["object"] if res["object"] != "" else res["object2"]
	if target != "" and res["object"] != "" and not res["verb"] in things[target].get("affordances", []):
		res["status"] = "cannot"
		return res
	res["status"] = "ok"
	return res


## The thing's everyday name (its first).
func name_of(id: String) -> String:
	var names: Array = things.get(id, {}).get("names", [id])
	return str(names[0]) if not names.is_empty() else id


## The verb: the earliest verb phrase, the longest at that place. A two-word verb may hold its object
## inside ("pick the bricks up", "blow the candle out").
func _verb(w: PackedStringArray) -> Dictionary:
	var best := {}
	var verbs: Dictionary = parser.words.get("verbs", {})
	for verb in verbs:
		for phrase in verbs[verb]:
			var pw: PackedStringArray = str(phrase).split(" ", false)
			for s in w.size():
				if w[s] != pw[0]:
					continue
				var at := [s]
				var j := s + 1
				var tight := true
				for k in range(1, pw.size()):
					var limit := j + (PARTICLE_GAP if k == pw.size() - 1 else 0)
					while j < w.size() and j <= limit and w[j] != pw[k]:
						j += 1
					if j >= w.size() or j > limit:
						at = []
						break
					tight = tight and j == at[-1] + 1
					at.append(j)
					j += 1
				if at.is_empty():
					continue
				var better: bool = best.is_empty() or s < best["at"][0] or \
						(s == best["at"][0] and (pw.size() > best["at"].size() or (pw.size() == best["at"].size() and tight and not best["tight"])))
				if better:
					best = {"verb": verb, "at": at, "tight": tight}
				break  # the first place this phrase fits is enough
	return best


## Every thing named, in order, longest names first where they overlap; words the verb used are skipped.
func _things(w: PackedStringArray, used: Dictionary) -> Array:
	var out := []
	var taken := used.duplicate()
	for n in _names:
		var nw: PackedStringArray = n[0]
		for s in w.size() - nw.size() + 1:
			var ok := true
			for k in nw.size():
				if w[s + k] != nw[k] or taken.has(s + k):
					ok = false
					break
			if ok:
				for k in nw.size():
					taken[s + k] = true
				out.append({"id": n[1], "start": s, "end": s + nw.size() - 1, "word": nw[-1]})
	out.sort_custom(func(a, b): return a["start"] < b["start"])
	return out


func _manner(w: PackedStringArray) -> String:
	var manners: Dictionary = parser.words.get("manners", {})
	for word in w:
		for m in manners:
			if word in manners[m]:
				return m
	return ""


func _negated(w: PackedStringArray, verb_at: int) -> bool:
	var neg: Array = parser.words.get("negators", [])
	for k in range(maxi(0, verb_at - NEGATION_REACH), verb_at):
		if w[k] in neg:
			return true
	return false
