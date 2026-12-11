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
##   forms:     {"gave": "give", ...}      irregular word forms; regular ones (gives, giving, bricks,
##                                         tried) are found by rule
##   known:     ["mind", ...]              ordinary words never "corrected" into table words
##
## Each word is first brought to a form the tables know (lemma), then, if still unknown and long
## enough, corrected to the one table word a typo away ("helo" -> "hello", "kobld" -> "kobold"). The
## result lists the corrections, says whether it was a question, and whether it was polite.

const TONES := ["hostile", "curt", "neutral", "warm", "effusive"]
const NEGATION_REACH := 3  # a negator negates a phrase starting at most this many words later
const ASK_BACK_MARGIN := 0.15  # top two intents closer than this (as a share of the best) -> ask back
const QUESTION_WORDS := ["what", "who", "where", "when", "why", "how", "which", "do", "does", "can", "could",
	"will", "would", "is", "are", "have", "has", "may", "shall", "should"]
const QUANTITY_WORDS := {"both": 2, "few": 3, "several": 3, "couple": 2, "pair": 2, "dozen": 12}
const ALL_WORDS := ["all", "every", "everything", "each"]
const POLITE := ["please", "thank", "thanks", "kindly", "sir", "madam", "friend"]
## Each meaningful word the reading leaves unexplained costs this much confidence ("I'll knock your
## wall down" read as "i will" = accept leaves knock and down unexplained: not sure at all).
const UNEXPLAINED_COST := 0.7
## Words that never need explaining (they add colour, not meaning).
const HARMLESS := ["there", "then", "now", "just", "so", "well", "oh", "ok", "okay", "please", "thanks", "thank",
	"sir", "old", "man", "mate", "friend", "really", "very", "here", "right", "too", "also", "again", "yeah",
	"some", "any", "all", "more", "one", "bit", "little", "good", "today"]
## Words that carry no meaning of their own: a partial phrase match made only of these counts for nothing
## ("i am" from "i am off" says nothing about leaving).
const FILLER := ["i", "you", "me", "am", "is", "are", "will", "do", "can", "have", "it", "to", "for", "of",
	"my", "your", "we", "us", "be", "that", "this", "what"]

var words: Dictionary = {}
var vocab: Dictionary = {}  # every word the tables use -> true (lemmas and typos are matched to these)
var content: Dictionary = {}  # the words worth correcting a typo into (not "a", "to", ...)
var names: Dictionary = {}  # words learnt from the things in view: they never need explaining


func _init(word_tables: Dictionary) -> void:
	words = word_tables
	_build_vocab()


func _build_vocab() -> void:
	var add := func(text: String, is_content: bool):
		for w in text.split(" ", false):
			vocab[w] = true
			if is_content and w.length() >= 4:
				content[w] = true
	for intent in words.get("intents", {}):
		for phrase in words["intents"][intent]:
			add.call(phrase, true)
	for table in ["items", "topics"]:
		for k in words.get(table, {}):
			for w in words[table][k]:
				add.call(str(w), true)
	for w in words.get("tone", {}):
		add.call(w, true)
	for w in words.get("numbers", {}):
		add.call(w, true)
	for list_name in ["negators", "ignore", "known"]:
		for w in words.get(list_name, []):
			add.call(str(w), false)
	for w in words.get("forms", {}).values():
		add.call(str(w), false)
	for w in QUESTION_WORDS + QUANTITY_WORDS.keys():
		add.call(w, false)
	for verb in words.get("verbs", {}):
		add.call(verb, true)
		for phrase in words["verbs"][verb]:
			add.call(str(phrase), true)
	for m in words.get("manners", {}):
		for w in words["manners"][m]:
			add.call(str(w), true)
	for w in words.get("preps", []):
		add.call(str(w), false)


## Teaches the parser words from outside its tables (the names of things in view). Content words may
## become the target of a mended typo.
func learn(text: String, is_content: bool = true) -> void:
	for w in text.split(" ", false):
		vocab[w] = true
		names[w] = true
		if is_content and w.length() >= 4:
			content[w] = true


static func load_words(path: String) -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary else {}


## The words as the tables know them: each brought to its lemma, then a typo mended. `fixes` collects
## [typed, read as] for every typo mended.
func normalise(raw: PackedStringArray, fixes: Array = []) -> PackedStringArray:
	var out := PackedStringArray()
	for w in raw:
		var l := lemma(w)
		if not vocab.has(l) and not l.is_valid_int():
			var fixed := typo(l)
			if fixed != "":
				fixes.append([w, fixed])
				l = fixed
		out.append(l)
	return out


## A word's form in the tables: itself if known, an irregular form's base, or the first regular base
## the tables know (bricks -> brick only if "brick" is known and "bricks" isn't; giving -> give).
func lemma(w: String) -> String:
	if vocab.has(w) or w.length() < 3:
		return w
	var forms: Dictionary = words.get("forms", {})
	if forms.has(w):
		return str(forms[w])
	var tries := []
	if w.ends_with("ies"):
		tries.append(w.left(-3) + "y")
	if w.ends_with("es"):
		tries.append(w.left(-2))
	if w.ends_with("s") and not w.ends_with("ss"):
		tries.append(w.left(-1))
	if w.ends_with("ing") and w.length() > 4:
		var base := w.left(-3)
		tries.append_array([base, base + "e"])
		if base.length() > 2 and base[-1] == base[-2]:
			tries.append(base.left(-1))  # putting -> put
	if w.ends_with("ed") and w.length() > 3:
		var base := w.left(-2)
		tries.append_array([base, base + "e", w.left(-1)])
		if base.length() > 2 and base[-1] == base[-2]:
			tries.append(base.left(-1))
		if w.ends_with("ied"):
			tries.append(w.left(-3) + "y")
	if w.ends_with("ly") and w.length() > 4:
		tries.append(w.left(-2))
	for t in tries:
		if vocab.has(t):
			return t
	return w


## The one table word a typo away: one edit for words of 4 to 7 letters, two from 8. "" when none, when
## two are equally near, or when the word is an ordinary one listed as known.
func typo(w: String) -> String:
	if w.length() < 4 or w in words.get("known", []):
		return ""
	var limit := 1 if w.length() < 8 else 2
	var near := {}  # distance -> [words]
	for c in content:
		if absi(c.length() - w.length()) > limit:
			continue
		var d := edit_distance(w, c, limit)
		if d <= limit:
			near[d] = near.get(d, []) + [c]
	for d in range(1, limit + 1):
		var at: Array = near.get(d, [])
		if at.size() == 1:
			return at[0]
		if at.size() > 1:  # a tie: a dropped letter is the likeliest typo (helo: hello, not help)
			var dropped := at.filter(func(c): return _subsequence(w, c))
			return dropped[0] if dropped.size() == 1 else ""
	return ""


## Whether every letter of a appears in b, in order (b is a with letters added).
static func _subsequence(a: String, b: String) -> bool:
	var i := 0
	for ch in b:
		if i < a.length() and a[i] == ch:
			i += 1
	return i == a.length()


## Levenshtein distance with transpositions counted as one edit (kobld/kobold, brikc/brick); stops
## early past `limit`.
static func edit_distance(a: String, b: String, limit: int = 99) -> int:
	var prev2 := []
	var prev := range(b.length() + 1)
	for i in a.length():
		var cur := [i + 1]
		var row_min := i + 1
		for j in b.length():
			var cost := 0 if a[i] == b[j] else 1
			var v := mini(mini(prev[j + 1] + 1, cur[j] + 1), prev[j] + cost)
			if i > 0 and j > 0 and a[i] == b[j - 1] and a[i - 1] == b[j]:
				v = mini(v, prev2[j - 1] + 1)
			cur.append(v)
			row_min = mini(row_min, v)
		if row_min > limit:
			return limit + 1
		prev2 = prev
		prev = cur
	return prev[b.length()]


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
	var fixes := []
	var raw := tokens(text)
	var all := normalise(raw, fixes)
	var res := {"status": "not_understood", "intent": "", "item": "", "quantity": null, "negated": false,
		"topic": "", "tone": tone_of(all), "confidence": 0.0, "candidates": [], "words": Array(all),
		"corrected": fixes, "question": _is_question(text, all), "polite": Array(all).any(func(w): return w in POLITE)}
	if all.is_empty():
		return res
	res["quantity"] = quantity_of(all)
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
	res["confidence"] *= pow(0.9, fixes.size())  # each mended typo is a small doubt
	res["unexplained"] = unexplained(kept, top[2])
	res["confidence"] *= pow(UNEXPLAINED_COST, res["unexplained"].size())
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
	if res["topic"] == "" and res["item"] != "" and words.get("topics", {}).has(res["item"]):
		res["topic"] = res["item"]


## How many: a number (4, four), a word for an amount (both, a couple, a few, a dozen), all, or "a" /
## "an" / "one" straight before an item (one brick). The first found counts.
func quantity_of(all: PackedStringArray):
	var items := {}
	for item in words.get("items", {}):
		for w in words["items"][item]:
			items[str(w)] = true
	for i in all.size():
		var w := all[i]
		if w.is_valid_int():
			return int(w)
		if words.get("numbers", {}).has(w):
			return int(words["numbers"][w])
		if QUANTITY_WORDS.has(w):
			return QUANTITY_WORDS[w]
		if w in ALL_WORDS:
			return "all"
		if w in ["a", "an"] and i + 1 < all.size() and items.has(all[i + 1]):
			return 1
	return null


## A question: it ends with "?" or starts with a question word ("do you have", "what about").
func _is_question(text: String, all: PackedStringArray) -> bool:
	return text.strip_edges().ends_with("?") or (not all.is_empty() and all[0] in QUESTION_WORDS)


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
	if phrase.size() >= 3 and found * 3 >= phrase.size() * 2 and _content_found(input, phrase):
		return {"score": float(found) * 0.5, "start": start, "end": end, "phrase": phrase}
	return {"score": 0.0, "start": -1}


## The meaningful words a reading leaves unexplained: not in its phrase, not filler, not harmless, and
## not an item, topic, number, negator, question or tone word.
func unexplained(kept: PackedStringArray, m: Dictionary) -> Array:
	var phrase: PackedStringArray = m.get("phrase", PackedStringArray())
	var explained := {}
	for table in ["items", "topics"]:
		for k in words.get(table, {}):
			for w in words[table][k]:
				explained[str(w)] = true
	for w in words.get("numbers", {}):
		explained[w] = true
	for w in words.get("negators", []) + words.get("ignore", []) + QUESTION_WORDS + POLITE + FILLER + HARMLESS + ALL_WORDS + QUANTITY_WORDS.keys():
		explained[w] = true
	for t in words.get("tone", {}):
		for w in str(t).split(" ", false):
			explained[w] = true
	var out := []
	for w in kept:
		if not w in phrase and not explained.has(w) and not names.has(w) and not w.is_valid_int():
			out.append(w)
	return out


## Whether a partial match found any of the phrase's meaningful words (a negator alone doesn't count:
## "don't give" is not most of "do not want").
func _content_found(input: PackedStringArray, phrase: PackedStringArray) -> bool:
	var neg: Array = words.get("negators", [])
	for w in phrase:
		if not w in FILLER and not w in neg and w in input:
			return true
	return false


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
