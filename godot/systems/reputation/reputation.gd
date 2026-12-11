extends RefCounted
## Reputation: where the player stands, what each person thinks of them, and each faction's standing.
## A portable module (ADR 0002): plain data in and out, no scene, no server. The content (factions,
## tags, deeds, people, titles) comes from a dictionary, usually the JSON files of a content folder
## (godot/content/ghost/ for the ghost test). See README.md beside this file.
##
## How a deed moves things (godot-plan.md "Reputation test bench", OWNER 10 Dec):
## - A deed is tagged once: {"tags": {"mercy": 1, "chaos": 0.5}}. Each tag is a vector over keys
##   (the axes law, good, nature, industry, magic, and any named interest such as "guild_trade").
## - A faction has values over the same keys. Its reaction is the deed's size times the dot product
##   of tags and values, plus the deed's explicit overrides; then the change spreads, weaker, to the
##   factions that are allied with or opposed to it.
## - People react the same way from their own values (their faction's, unless they have their own):
##   the deed's target and its witnesses. A deed can add an explicit regard change for its target.
## - The player's coordinate moves along the tags' axes.

const AXES := ["law", "good"]
const CAMPS := ["nature", "industry", "magic"]
const LIMIT := 100.0  # standings and regard run from -100 to 100
const SPREAD := 0.5  # how much of a change reaches related factions
const STEP := 0.01  # how far one point of deed size moves the coordinate
const FAMILIAR_AFTER := 10.0  # entries in a personal ledger until the person goes by history alone
const HYSTERESIS := 0.1  # how much nearer a new archetype must be before the title changes

var tags: Dictionary = {}  # tag -> {key: weight}
var deeds: Dictionary = {}  # deed id -> {size, tags, regard?, factions?}
var factions: Dictionary = {}  # faction id -> {name, values: {key: v}, relations: {other: -1..1}}
var people: Dictionary = {}  # person id -> {name, faction, values?}
var titles: Dictionary = {}  # {adjectives: [...], nouns: [...]}

# The state (to_dict / from_dict).
var coord := {"law": 0.0, "good": 0.0, "nature": 1.0 / 3.0, "industry": 1.0 / 3.0, "magic": 1.0 / 3.0}
var standing: Dictionary = {}  # faction id -> float
var regard: Dictionary = {}  # person id -> float
var ledger: Dictionary = {}  # person id -> [{deed, delta, as}]
var history: Array = []  # every deed: {deed, target, witnesses, factions: {f: {tags, override, relations}}, people: {p: d}}
var title_now := {"adjective": "", "noun": ""}


func _init(content: Dictionary = {}) -> void:
	tags = content.get("tags", {})
	deeds = content.get("deeds", {})
	factions = content.get("factions", {})
	people = content.get("people", {})
	titles = content.get("titles", {})
	for f in factions:
		standing[f] = 0.0
	for p in people:
		regard[p] = 0.0
		ledger[p] = []


## Reads a content folder's JSON files (tags, deeds, factions, people, titles); missing files are empty.
static func load_content(dir: String) -> Dictionary:
	var out := {}
	for part in ["tags", "deeds", "factions", "people", "titles"]:
		var path := dir.path_join(part + ".json")
		var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		out[part] = data if data is Dictionary else {}
	return out


# --- Deeds ---------------------------------------------------------------------------------------

## Records a deed. `target` is the person it was done to ("" for none); `witnesses` are people who saw
## it or hear of it at once. Returns the log entry (what changed, and why). Unknown deeds change
## nothing and return {}.
func record(deed_id: String, target: String = "", witnesses: Array = []) -> Dictionary:
	if not deeds.has(deed_id):
		return {}
	var deed: Dictionary = deeds[deed_id]
	var size := float(deed.get("size", 10))
	var vec := deed_vector(deed_id)
	var entry := {"deed": deed_id, "target": target, "witnesses": witnesses.duplicate(), "factions": {}, "people": {}}
	# Factions: direct reaction from values, plus overrides.
	var direct := {}
	for f in factions:
		var from_tags := size * _dot(vec, factions[f].get("values", {}))
		var override := float(deed.get("factions", {}).get(f, 0.0))
		direct[f] = from_tags + override
		entry["factions"][f] = {"tags": from_tags, "override": override, "relations": 0.0}
	# Relations spread each direct change, once and weaker.
	for g in factions:
		var spread := 0.0
		for f in direct:
			if f != g:
				spread += float(direct[f]) * float(factions[g].get("relations", {}).get(f, 0.0)) * SPREAD
		entry["factions"][g]["relations"] = spread
	for f in factions:
		var e: Dictionary = entry["factions"][f]
		standing[f] = clampf(float(standing[f]) + e["tags"] + e["override"] + e["relations"], -LIMIT, LIMIT)
	# People: the target and the witnesses.
	var who := witnesses.duplicate()
	if target != "" and not who.has(target):
		who.push_front(target)
	for p in who:
		if not people.has(p):
			continue
		var d := size * _dot(vec, values_of(p))
		if p == target:
			d += float(deed.get("regard", 0.0))
		regard[p] = clampf(float(regard[p]) + d, -LIMIT, LIMIT)
		ledger[p].append({"deed": deed_id, "delta": d, "as": "target" if p == target else "witness"})
		entry["people"][p] = d
	# The coordinate.
	for k in AXES:
		coord[k] = clampf(float(coord[k]) + float(vec.get(k, 0.0)) * size * STEP, -1.0, 1.0)
	var camp_moved := false
	for k in CAMPS:
		if vec.has(k):
			coord[k] = maxf(0.0, float(coord[k]) + float(vec[k]) * size * STEP)
			camp_moved = true
	if camp_moved:
		_normalise_camps()
	history.append(entry)
	_update_title()
	return entry


## A deed's tags summed into one vector over keys.
func deed_vector(deed_id: String) -> Dictionary:
	var out := {}
	for t in deeds.get(deed_id, {}).get("tags", {}):
		var w := float(deeds[deed_id]["tags"][t])
		for k in tags.get(t, {}):
			out[k] = float(out.get(k, 0.0)) + w * float(tags[t][k])
	return out


## A person's values: their own, or their faction's.
func values_of(person: String) -> Dictionary:
	var p: Dictionary = people.get(person, {})
	if p.has("values"):
		return p["values"]
	return factions.get(p.get("faction", ""), {}).get("values", {})


# --- Views ---------------------------------------------------------------------------------------

## 0 for a stranger, 1 once the personal ledger is long enough to go by history alone.
func familiarity(person: String) -> float:
	return clampf(ledger.get(person, []).size() / FAMILIAR_AFTER, 0.0, 1.0)


## What a person thinks of the player: personal regard and their faction's standing, blended by
## familiarity. This is the number quests gate on.
func view(person: String) -> float:
	var fam := familiarity(person)
	var faction := str(people.get(person, {}).get("faction", ""))
	return fam * float(regard.get(person, 0.0)) + (1.0 - fam) * float(standing.get(faction, 0.0))


## Why a person thinks what they do: the parts of view() and the deeds behind their regard.
func why_person(person: String) -> Dictionary:
	var faction := str(people.get(person, {}).get("faction", ""))
	return {"view": view(person), "regard": float(regard.get(person, 0.0)), "faction": faction,
		"standing": float(standing.get(faction, 0.0)), "familiarity": familiarity(person),
		"ledger": ledger.get(person, []).duplicate(true)}


## Why a faction stands where it does: per deed, how much came from tags, overrides and relations.
func why_faction(faction: String) -> Array:
	var out := []
	for e in history:
		if e["factions"].has(faction):
			var part: Dictionary = e["factions"][faction]
			if absf(part["tags"]) + absf(part["override"]) + absf(part["relations"]) > 0.0001:
				out.append({"deed": e["deed"], "tags": part["tags"], "override": part["override"], "relations": part["relations"]})
	return out


# --- Setting numbers (the console and the panel) -------------------------------------------------

func set_regard(person: String, value: float) -> void:
	if people.has(person):
		regard[person] = clampf(value, -LIMIT, LIMIT)


func set_standing(faction: String, value: float) -> void:
	if factions.has(faction):
		standing[faction] = clampf(value, -LIMIT, LIMIT)


## Sets the coordinate: law and good from -1 to 1; the camps are renormalised to sum to 1.
func set_coord(values: Dictionary) -> void:
	for k in values:
		if k in AXES:
			coord[k] = clampf(float(values[k]), -1.0, 1.0)
		elif k in CAMPS:
			coord[k] = maxf(0.0, float(values[k]))
	_normalise_camps()
	_update_title()


# --- Words ---------------------------------------------------------------------------------------

## The player's title, adjective and noun, from the nearest archetypes (with hysteresis).
func title() -> Dictionary:
	if title_now["adjective"] == "":
		_update_title()
	return title_now.duplicate()


func title_text() -> String:
	var t := title()
	return ("%s %s" % [_word(t["adjective"]), _word(t["noun"])]).strip_edges()


## Hearsay: how someone who only knows the faction's view would put it. Joined with "and" when both
## halves sit well with the speaker, or both badly; with "but" when one does and the other doesn't.
func hearsay(person: String) -> String:
	var t := title()
	var adj := _entry("adjectives", t["adjective"])
	var noun := _entry("nouns", t["noun"])
	if adj.is_empty() or noun.is_empty():
		return ""
	var vals := values_of(person)
	var like_adj := _dot({"law": adj.get("law", 0.0), "good": adj.get("good", 0.0)}, vals) >= 0.0
	var like_noun := _dot({"good": noun.get("good", 0.0), noun.get("camp", ""): 0.5}, vals) >= 0.0
	var join := "and" if like_adj == like_noun else "but"
	return "I've heard you're a %s type, %s that you %s." % [adj.get("hearsay", adj["word"]), join, noun.get("hearsay", noun["word"])]


func _update_title() -> void:
	for kind in ["adjectives", "nouns"]:
		var key := "adjective" if kind == "adjectives" else "noun"
		var best := ""
		var best_d := INF
		for a in titles.get(kind, []):
			var d := _distance(kind, a)
			if d < best_d:
				best_d = d
				best = a["word"]
		var now: String = title_now[key]
		if now != "" and now != best:
			var cur := _entry(kind, now)
			if not cur.is_empty() and _distance(kind, cur) - best_d < HYSTERESIS:
				continue
		title_now[key] = best


func _distance(kind: String, a: Dictionary) -> float:
	if kind == "adjectives":
		return Vector2(float(a.get("law", 0.0)) - coord["law"], float(a.get("good", 0.0)) - coord["good"]).length()
	var camp := str(a.get("camp", ""))
	var camp_gap := (1.0 - float(coord.get(camp, 1.0 / 3.0))) if camp != "" else 0.5
	return absf(float(a.get("good", 0.0)) - coord["good"]) + camp_gap


func _entry(kind: String, word: String) -> Dictionary:
	for a in titles.get(kind, []):
		if a["word"] == word:
			return a
	return {}


func _word(w: String) -> String:
	return w.substr(0, 1).to_upper() + w.substr(1) if w != "" else ""  # keeps hyphens, unlike capitalize()


# --- Saving --------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"coord": coord.duplicate(), "standing": standing.duplicate(), "regard": regard.duplicate(),
		"ledger": ledger.duplicate(true), "log": history.duplicate(true), "title": title_now.duplicate()}


func from_dict(d: Dictionary) -> void:
	for k in d.get("coord", {}):
		coord[k] = float(d["coord"][k])
	for f in d.get("standing", {}):
		if factions.has(f):
			standing[f] = float(d["standing"][f])
	for p in d.get("regard", {}):
		if people.has(p):
			regard[p] = float(d["regard"][p])
	for p in d.get("ledger", {}):
		if people.has(p):
			ledger[p] = d["ledger"][p].duplicate(true)
	history = d.get("log", []).duplicate(true)
	title_now = d.get("title", title_now).duplicate()


# --- Helpers -------------------------------------------------------------------------------------

static func _dot(a: Dictionary, b: Dictionary) -> float:
	var s := 0.0
	for k in a:
		if b.has(k):
			s += float(a[k]) * float(b[k])
	return s


func _normalise_camps() -> void:
	var total := 0.0
	for k in CAMPS:
		total += float(coord[k])
	for k in CAMPS:
		coord[k] = float(coord[k]) / total if total > 0.0 else 1.0 / 3.0
