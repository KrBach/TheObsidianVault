extends RefCounted
## What carries from one sentence to the next: a line split into its actions ("pick up four bricks and
## give them to the mason"), pronouns resolved to what was last named (it, them, those), an ask-back
## answered ("kick" / "What do you want to kick?" / "the barrel"), and "again". A portable module (ADR
## 0002) between the player's line and the parsers; it rewrites text and keeps a little memory, nothing
## else.

const PRONOUNS_THING := ["it", "that", "this"]
const PRONOUNS_MANY := ["them", "those", "these"]
const AGAIN := ["again", "once more", "do it again", "same again"]
const SPLITTERS := [";", ". ", ", then ", " and then ", " then ", " and "]
const TALK_STARTS := ["give", "hand", "tell", "ask", "say"]  # a part starting so is talk, not a command

var parser
var last_thing := ""  # a name for the last thing acted on ("barrel")
var last_many := ""  # a plural for the last things or items named ("bricks")
var pending_verb := ""  # the verb of an open ask-back ("kick")
var last_line := ""  # the last whole action, for "again"


func _init(talk_parser) -> void:
	parser = talk_parser


## The actions in a line. " and " splits only when what follows starts with a verb ("pick up a brick and
## the crate" stays whole); the other splitters always do.
func split(text: String) -> Array:
	var parts := [text.strip_edges()]
	for sp in SPLITTERS:
		var next := []
		for part in parts:
			var pieces: PackedStringArray = (" " + part + " ").split(sp) if sp.begins_with(" ") else part.split(sp)
			var acc := ""
			for i in pieces.size():
				var piece := pieces[i].strip_edges()
				if i == 0:
					acc = piece
				elif sp == " and " and not _starts_with_verb(piece):
					acc += " and " + piece
				else:
					if acc != "":
						next.append(acc)
					acc = piece
			if acc != "":
				next.append(acc)
		parts = next
	return parts.filter(func(p): return str(p).strip_edges().trim_suffix(".") != "")


func _starts_with_verb(text: String) -> bool:
	var w: PackedStringArray = parser.normalise(parser.tokens(text))
	for word in w:
		if word in ["then", "also", "please", "now", "i", "you", "will", "can", "quickly", "gently"]:
			continue
		if word in TALK_STARTS:
			return true
		for verb in parser.words.get("verbs", {}):
			for phrase in parser.words["verbs"][verb]:
				if str(phrase).split(" ", false)[0] == word:
					return true
		return false
	return false


## The text with pronouns swapped for what they stand for, and "again" replaced by the last action.
func resolve(text: String) -> String:
	var low := text.strip_edges().to_lower().trim_suffix(".").trim_suffix("!")
	if low in AGAIN and last_line != "":
		return last_line
	var out := PackedStringArray()
	var words := text.strip_edges().split(" ", false)
	for i in words.size():
		var raw: String = words[i]
		var bare := raw.to_lower().rstrip(".,!?;")
		var tail: String = raw.substr(bare.length()) if raw.to_lower().begins_with(bare) else ""
		var next_word: String = words[i + 1].to_lower() if i + 1 < words.size() else ""
		var stands_alone: bool = next_word == "" or next_word in parser.words.get("preps", []) or \
				next_word in ["and", "then", "too", "again", "gently", "hard", "please"] or tail != ""
		var many: bool = bare in PRONOUNS_MANY and last_many != "" and stands_alone
		var one: bool = last_thing != "" and ((bare in ["it", "this"] and stands_alone) or (bare == "that" and next_word == ""))
		if many:
			out.append(last_many + tail)
		elif one:
			out.append(last_thing + tail)
		else:
			out.append(raw)
	return " ".join(out)


## An answer to an open ask-back: "the barrel" after "What do you want to kick?" becomes "kick the
## barrel". Only when the answer has no verb of its own and names something (the caller knows both).
func answer_ask_back(text: String, has_verb: bool, names_something: bool) -> String:
	if pending_verb != "" and not has_verb and names_something:
		return pending_verb + " " + text
	return text


## Remembers what a command or a talk turn named, and whether it asked back.
func note(command: Dictionary, talk: Dictionary, line: String, thing_name: String) -> void:
	pending_verb = ""
	if not command.is_empty():
		if command.get("status", "") == "ask_back" and command.get("verb", "") != "":
			pending_verb = _verb_phrase(command)
			return
		if command.get("status", "") in ["ok", "cannot"]:
			last_line = line
		if thing_name != "":
			last_thing = thing_name
		var word: String = command.get("item_word", "")
		if command.get("item", "") != "" or (word.ends_with("s") and word != ""):
			last_many = word if word.ends_with("s") else word + "s"
		elif thing_name != "" and thing_name.ends_with("s"):
			last_many = thing_name
	if not talk.is_empty() and talk.get("item", "") != "":
		last_many = str(talk["item"])


## The words the player would use for a command's verb: its first phrase ("take" -> "take").
func _verb_phrase(command: Dictionary) -> String:
	var phrases: Array = parser.words.get("verbs", {}).get(command["verb"], [command["verb"]])
	return str(phrases[0]) if not phrases.is_empty() else str(command["verb"])


func to_dict() -> Dictionary:
	return {"last_thing": last_thing, "last_many": last_many, "pending_verb": pending_verb, "last_line": last_line}


func from_dict(d: Dictionary) -> void:
	last_thing = str(d.get("last_thing", ""))
	last_many = str(d.get("last_many", ""))
	pending_verb = str(d.get("pending_verb", ""))
	last_line = str(d.get("last_line", ""))
