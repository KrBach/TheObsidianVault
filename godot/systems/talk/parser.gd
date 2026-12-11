extends RefCounted
## The talk parser: a sentence to a person becomes an intent, with negation, an item and quantity, a
## topic and a tone. Tiers 1 and 2 of ADR 0001 (rules, then tables); no model. A portable module (ADR
## 0002): the words are data (words.json), so a new game or language brings its own.
##
## parse("please, here are the four bricks") ->
##   {status: "ok", intent: "give", item: "bricks", quantity: 4, negated: false, topic: "",
##    tone: "warm", confidence: 1.0, candidates: [], words: [...]}
## status is "ok", "ask_back" (two intents fit about equally; candidates holds them) or
## "not_understood".
##
## words.json:
##   intents:   {intent: ["phrase", ...]}  a phrase matches when its words appear in order (gaps allowed)
##   negators:  ["not", "never", ...]      a negator just before a matched phrase negates it
##   flip:      {intent: intent}           what a negated intent means instead (not accept -> refuse)
##   items:     {item: ["word", ...]}
##   topics:    {topic: ["word", ...]}
##   numbers:   {"one": 1, ...}
##   tone:      {"phrase": weight}          warm +, rude -; summed and bucketed
##   contractions: {"don't": "do not", ...}
##   ignore:    ["the", "a", ...]          dropped before matching phrases

const TONES := ["hostile", "curt", "neutral", "warm", "effusive"]
const NEGATION_REACH := 3  # a negator negates a phrase starting at most this many words later
const ASK_BACK_MARGIN := 0.15  # top two intents closer than this (as a share of the best) -> ask back

var words: Dictionary = {}


func _init(word_tables: Dictionary) -> void:
	words = word_tables


static func load_words(path: String) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary else {}


## Lower case, contractions expanded, punctuation dropped; the words in order.
func tokens(text: String) -> PackedStringArray:
	var clean := " "
	for ch in text.to_lower().replace("’", "'"):
		clean += ch if (ch.is_valid_identifier() or ch.is_valid_int() or ch == "'") else " "
	clean += " "
	for c in words.get("contractions", {}):
		clean = clean.replace(" " + c + " ", " " + str(words["contractions"][c]) + " ")
	var out := PackedStringArray()
	for w in clean.split(" ", false):
		out.append(w.trim_suffix("'s").replace("'", ""))
	return out


func parse(text: String) -> Dictionary:
	var all := tokens(text)
	var res := {"status": "not_understood", "intent": "", "item": "", "quantity": null, "negated": false,
		"topic": "", "tone": tone_of(all), "confidence": 0.0, "candidates": [], "words": Array(all)}
	if all.is_empty():
		return res
	var ignore: Array = words.get("ignore", [])
	var kept := PackedStringArray()
	for w in all:
		if not w in ignore:
			kept.append(w)
	# Negators that are part of a phrase of their own ("no worries", "not interested") negate nothing.
	var neg: Array = words.get("negators", [])
	var masked := {}
	for intent in words.get("intents", {}):
		for phrase in words["intents"][intent]:
			var pw := _phrase_words(phrase, ignore)
			if pw.size() > 1 and Array(pw).any(func(w): return w in neg):
				for at in _contiguous(kept, pw):
					for k in pw.size():
						masked[at + k] = true
	# Score every intent: its best phrase, by how many words it matched.
	var scored := []  # [score, intent, match]
	for intent in words.get("intents", {}):
		var best := {"score": 0.0}
		for phrase in words["intents"][intent]:
			var m := _match(kept, _phrase_words(phrase, ignore))
			m["masked"] = masked
			if m["score"] > best["score"]:
				best = m
		if best["score"] > 0.0:
			scored.append([best["score"], intent, best])
	if scored.is_empty():
		_details(res, kept)
		return res
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var top: Array = scored[0]
	res["intent"] = top[1]
	res["negated"] = _negated(kept, top[2])
	if res["negated"] and words.get("flip", {}).has(top[1]):
		res["intent"] = words["flip"][top[1]]
		res["negated"] = false
	var second: float = scored[1][0] if scored.size() > 1 else 0.0
	res["confidence"] = clampf((top[0] - second) / top[0], 0.0, 1.0) if scored.size() > 1 else 1.0
	res["status"] = "ok"
	if scored.size() > 1 and (top[0] - second) < ASK_BACK_MARGIN * top[0]:
		res["status"] = "ask_back"
		res["candidates"] = [top[1], scored[1][1]]
	_details(res, kept)
	return res


## The item, quantity and topic, wherever they are in the sentence.
func _details(res: Dictionary, kept: PackedStringArray) -> void:
	for i in kept.size():
		var w := kept[i]
		if res["item"] == "":
			for item in words.get("items", {}):
				if w in words["items"][item]:
					res["item"] = item
		if res["topic"] == "":
			for topic in words.get("topics", {}):
				if w in words["topics"][topic]:
					res["topic"] = topic
		if res["quantity"] == null:
			if w.is_valid_int():
				res["quantity"] = int(w)
			elif words.get("numbers", {}).has(w):
				res["quantity"] = int(words["numbers"][w])
			elif w == "all":
				res["quantity"] = "all"
	if res["topic"] == "" and res["item"] != "" and words.get("topics", {}).has(res["item"]):
		res["topic"] = res["item"]


## A phrase's words, without the words the input drops too.
static func _phrase_words(phrase: String, ignore: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for w in phrase.split(" ", false):
		if not w in ignore:
			out.append(w)
	return out


## Where a phrase's words stand side by side in the input.
static func _contiguous(input: PackedStringArray, phrase: PackedStringArray) -> Array:
	var out := []
	for i in input.size() - phrase.size() + 1:
		var ok := true
		for k in phrase.size():
			if input[i + k] != phrase[k]:
				ok = false
				break
		if ok:
			out.append(i)
	return out


## How well a phrase matches: its words in order, gaps allowed. A full match scores its length (longer
## phrases are more specific); a partial match of at least two thirds scores less; otherwise 0.
func _match(input: PackedStringArray, phrase: PackedStringArray) -> Dictionary:
	if phrase.is_empty():
		return {"score": 0.0, "start": -1}
	var i := 0
	var found := 0
	var start := -1
	var end := -1
	for w in phrase:
		var j := i
		while j < input.size() and input[j] != w:
			j += 1
		if j < input.size():
			if start < 0:
				start = j
			end = j
			found += 1
			i = j + 1
	if found == phrase.size():
		return {"score": float(phrase.size()), "start": start, "end": end, "phrase": phrase}
	if phrase.size() >= 3 and found * 3 >= phrase.size() * 2:
		return {"score": float(found) * 0.5, "start": start, "end": end, "phrase": phrase}
	return {"score": 0.0, "start": -1}


## A negator just before the matched phrase, inside its span ("I will not do it"), or right after it
## ("I will not": the phrase "i will" then "not") negates it; unless the phrase itself holds the
## negator ("not interested").
func _negated(kept: PackedStringArray, m: Dictionary) -> bool:
	var start := int(m.get("start", -1))
	if start < 0:
		return false
	var neg: Array = words.get("negators", [])
	var phrase: PackedStringArray = m.get("phrase", PackedStringArray())
	for k in range(maxi(0, start - NEGATION_REACH), mini(kept.size(), int(m.get("end", start)) + 2)):
		if kept[k] in neg and not kept[k] in phrase and not m.get("masked", {}).has(k):
			return true
	return false


## The tone: tone phrases' weights summed, then bucketed and clamped. Neutral when nothing is said.
func tone_of(all: PackedStringArray) -> String:
	var text := " " + " ".join(all) + " "
	var sum := 0.0
	for phrase in words.get("tone", {}):
		if (" " + phrase + " ") in text:
			sum += float(words["tone"][phrase])
	if sum <= -2.0:
		return "hostile"
	if sum <= -1.0:
		return "curt"
	if sum >= 2.0:
		return "effusive"
	if sum >= 1.0:
		return "warm"
	return "neutral"
