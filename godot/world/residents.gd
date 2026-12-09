extends RefCounted
## The vault's other residents: a port of the old browser client's denizens.js. Scripted, no model
## calls. Time is passed in (`t`, milliseconds; `clock`, wall-clock milliseconds) and the dice seeded,
## so the tests can drive it.
##
## Vellum, the cat Tally designed. It always has a mood: sleepy about half the time, otherwise curious
## or playful, and hungry from three hours after its last meal. The mood picks where it goes. Tending it
## (pet, feed, play, call) goes through the server (cat.py), which decides how it takes it; this plays
## out what the server says happened. It never settles in or by a doorway, by the bell or on the mat.
##
## Brass, the Artificer, potters about between jobs; for a code errand he works at the Outbox table and
## pins his report to the notice board. The server says which stage he is at (brass.py).
##
## The imp is the errand runner. When an errand starts it leaves Tally's desk and runs out of the
## vault; when the errand is done it comes back in with the report and pins it to the notice board. A
## code errand is Brass's: then the imp runs to fetch him from wherever he is, and leaves by the front
## door once it has reached him.
##
## Not yet (docs/godot-plan.md): laps (they need sitting).
## A sleepy cat may pick the lap of someone sitting; on a lap it shares their cell, and if they stand it
## hops down, offended.
## Not yet (docs/godot-plan.md): the imp (Brass is told "fetched" at once).

const Walking := preload("res://world/walking.gd")
const Floors := preload("res://world/floors.gd")

const STEPS4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const STEPS8 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
const WARM := ["brazier", "fireplace", "fireplace_side", "fireplace_side_e"]
const SOFT := {"cushion": 6, "hammock": 4, "couch": 2}  # where it likes to sleep, and how much
const LAP_LIFT := 4  # a little above the seat (or the floor), onto the knees
const LIFT := {"desk": 17, "map_table": 13, "hammock": 10, "couch": 6, "cushion": 3}
const CAT_STEP_MS := 520
const BRASS_STEP_MS := 430
const IMP_STEP_MS := 190
const FLOURISH_MS := 1400  # the imp's hop and paper flutter at the notice board, once per report
const BOARD_PAUSE_MS := 5000
const HUNGRY_MS := 3 * 3600 * 1000
const S := 1000.0

var world := {}  # the map being read: the ground floor, or the cat's floor while the cat's code runs
var ground := {}  # the whole world (the ground floor, with every level and the stairs)
var floors := {}  # level -> that floor's world (floors.gd)
var people := {}  # "player" / "tally" -> their entity dictionaries (x, y)
var on_log := func(_text: String): pass
var on_brass_seen := func(_errand: String): pass
var on_brass_fetched := func(_errand: String): pass
var rng := RandomNumberGenerator.new()
var cat_name := "the cat"
var cat_held := false  # in a conversation with OWNER (main.gd): no steps until it closes

var cat := {"kind": "cat", "x": 0, "y": 0, "level": 0, "via_stairs": false, "rx": 0.0, "ry": 0.0, "moving": false, "path": [], "pace": CAT_STEP_MS,
	"next_step": 0.0, "rest_until": 0.0, "mood": "sleepy", "sleeping": false, "batting": false, "perch": "",
	"lift": 0, "on_desk": false, "goal": {}, "follow": {}, "come": {}, "hunger": "", "purr_until": 0.0,
	"pounce_until": 0.0, "fed_at": 0.0, "affinity": {"player": 0.0, "tally": 0.0},
	"stay_odds": {"player": 0.0, "tally": 0.0}, "fondness_text": "", "lap_odds": {"player": 0.0, "tally": 0.0},
	"hop_text": "", "lap": ""}  # lap: "player" or "tally" while it sleeps on their lap (it shares their cell then)
var brass := {"kind": "brass", "x": 0, "y": 0, "rx": 0.0, "ry": 0.0, "moving": false, "path": [], "hidden": true,
	"next_step": 0.0, "want": {"present": false}, "goal": "", "arrived": false, "pause_until": 0.0, "tinker": false,
	"pinned": "", "told": {}, "wander_at": null, "rest_until": 0.0, "fetched": {}, "fetch_asked": {}}
var imp := {"kind": "imp", "x": 0, "y": 0, "rx": 0.0, "ry": 0.0, "moving": false, "path": [], "hidden": true,
	"alpha": 0.0, "job": {}, "next_step": 0.0, "carrying": false, "flourish_at": -1.0}
var imp_out := []  # errands the imp is to run out with ({errand, title} or {fetch: true, …})
var imp_back := []  # reports waiting to be brought in
var brass_live := false  # the owner's game: code errands are Brass's, so the imp fetches him

var _last_room := {}
var _last_dist := {}
var _nearing_until := {}
var _last_arrived := "player"


func _init(w: Dictionary, ppl: Dictionary, t: float, clock: float, seed_value: int = 0) -> void:
	set_world(w)
	people = ppl
	rng.seed = seed_value if seed_value != 0 else Time.get_ticks_usec()
	cat_name = str(w.get("creatures", {}).get("cat", {}).get("call", "the cat"))
	var warm := cells_where(func(c): return can_settle(c) and by(c, WARM))
	var start: Vector2i = pick(warm) if not warm.is_empty() else _vec(w.get("spawn", [0, 0]))
	cat.merge({"x": start.x, "y": start.y, "rx": float(start.x), "ry": float(start.y), "rest_until": t + 15 * S, "fed_at": clock}, true)


# ---------- the map, as the residents see it ----------
# Vellum walks every floor (floors.gd), up and down the stairs; Brass and the imp keep to the ground
# floor. The cat's code runs with `world` set to the cat's floor (on_cat_floor); everything else reads
# the ground floor.

## A new world from the server: read its floors from now on.
func set_world(w: Dictionary) -> void:
	ground = w
	world = w
	floors = Floors.all(w)


func cat_level() -> int:
	return int(cat.get("level", 0))


## Run fn with `world` set to a floor (the cat's by default), then back to the ground floor.
func on_floor(fn: Callable, level: int = -999):
	world = floors.get(cat_level() if level == -999 else level, ground)
	var out = fn.call()
	world = ground
	return out


## Whether someone is on the floor the cat is on.
func with_cat(who: String) -> bool:
	return people.has(who) and int(people[who].get("level", 0)) == cat_level()

func id_at(c: Vector2i) -> String:
	var map: Array = world.get("map", [])
	if c.y < 0 or c.y >= map.size() or c.x < 0 or c.x >= String(map[c.y]).length():
		return ""
	return str(world.get("legend", {}).get(String(map[c.y])[c.x], ""))


func open_cell(c: Vector2i) -> bool:
	var t := Walking.tile_at(world, c.x, c.y)
	return not t.is_empty() and not t.get("solid", false)


func by(c: Vector2i, ids: Array, steps: Array = STEPS8) -> bool:
	return steps.any(func(d): return id_at(c + d) in ids)


func near_door(c: Vector2i) -> bool:
	return id_at(c) == "door" or STEPS4.any(func(d): return id_at(c + d) == "door")


func forbidden(c: Vector2i) -> bool:
	if near_door(c) or id_at(c) == "mat" or by(c, ["bell"]):
		return true
	for key in ["spawn", "exit", "tally"]:
		var a = world.get(key)
		if a is Array and a.size() == 2 and Vector2i(a[0], a[1]) == c:
			return true
	return false


func can_settle(c: Vector2i) -> bool:
	return open_cell(c) and not forbidden(c)


func cells_where(pred: Callable) -> Array:
	var out := []
	var map: Array = world.get("map", [])
	for y in map.size():
		for x in String(map[y]).length():
			if pred.call(Vector2i(x, y)):
				out.append(Vector2i(x, y))
	return out


func around(c: Vector2i, ok: Callable = Callable()) -> Array:
	var test := ok if ok.is_valid() else can_settle
	return STEPS8.map(func(d): return c + d).filter(func(n): return test.call(n))


static func dist(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


func pick(list: Array):
	return list[rng.randi() % list.size()] if not list.is_empty() else null


func weighted(list: Array):
	var total := 0.0
	for p in list:
		total += p["w"]
	if total <= 0:
		return null
	var r := rng.randf() * total
	for p in list:
		r -= p["w"]
		if r <= 0:
			return p
	return list[-1]


func span(a: float, b: float) -> float:
	return (a + rng.randf() * (b - a)) * S


func cat_cell() -> Vector2i:
	return Vector2i(cat["x"], cat["y"])


func person_cell(who: String) -> Vector2i:
	var p: Dictionary = people[who]
	return Vector2i(p["x"], p["y"])


func free_cell(c: Vector2i) -> bool:
	return people.keys().all(func(w): return not with_cat(w) or person_cell(w) != c)


func room_at(c: Vector2i) -> Dictionary:
	for q in world.get("rooms", []):
		var r: Array = q["rect"]
		if c.x >= r[0] and c.x < r[0] + r[2] and c.y >= r[1] and c.y < r[1] + r[3]:
			return q
	return {}


# ---------- the cat ----------

func _watch_arrivals(t: float) -> void:
	for who in ["player", "tally"]:
		if not people.has(who):
			continue
		if not with_cat(who):
			_last_room[who] = "elsewhere"
			_last_dist.erase(who)
			continue
		var r := str(room_at(person_cell(who)).get("id", ""))
		if _last_room.has(who) and _last_room[who] != r:
			_last_arrived = who
		_last_room[who] = r
		var d := dist(cat_cell(), person_cell(who))
		if _last_dist.has(who) and d < _last_dist[who] and d <= 8:
			_nearing_until[who] = t + 4 * S
		_last_dist[who] = d


## Affinity from the server (cat.py: it keeps how much the cat likes OWNER and Tally).
func set_affinity(src) -> void:
	if not (src is Dictionary) or not (src.get("affinity") is Dictionary):
		return
	var a: Dictionary = src["affinity"]
	var s: Dictionary = src.get("stay_odds", {}) if src.get("stay_odds") is Dictionary else {}
	cat["affinity"] = {"player": float(a.get("owner", 0)), "tally": float(a.get("tally", 0))}
	cat["stay_odds"] = {"player": float(s.get("owner", 0)), "tally": float(s.get("tally", 0))}
	cat["fondness_text"] = str(src.get("fondness_text", ""))
	var l: Dictionary = src.get("lap_odds", {}) if src.get("lap_odds") is Dictionary else {}
	cat["lap_odds"] = {"player": float(l.get("owner", 0)), "tally": float(l.get("tally", 0))}
	if str(src.get("hop_down_text", "")) != "":
		cat["hop_text"] = str(src["hop_down_text"])


func favourite() -> String:
	var here := ["player", "tally"].filter(func(w): return people.has(w))
	if here.is_empty():
		return ""
	var who: String = here[0]
	for w in here:
		if cat["affinity"][w] > cat["affinity"][who]:
			who = w
	return who if cat["affinity"][who] > 0.2 else ""


func hungry(clock: float) -> bool:
	return clock - cat["fed_at"] >= HUNGRY_MS


func pick_mood() -> String:
	var r := rng.randf()
	return "sleepy" if r < 0.5 else "curious" if r < 0.78 else "playful"


## Where it might go in a mood: [{at, w, sleep?, bat?, perch?, watch?, fav?}]
func places(mood: String) -> Array:
	var list := []
	var spread := func(cells: Array, w: float, extra: Dictionary) -> void:
		for at in cells:
			var p := {"at": at, "w": w / cells.size()}
			p.merge(extra)
			list.append(p)
	var fav := favourite()
	var fond: float = cat["affinity"][fav] if fav != "" else 0.0
	if mood == "sleepy":
		spread.call(cells_where(func(c): return can_settle(c) and by(c, WARM)), 5.0, {"sleep": true})
		for kind in SOFT:
			spread.call(cells_where(func(c): return id_at(c) == kind and can_settle(c)), SOFT[kind], {"sleep": true})
		if fav != "" and with_cat(fav):
			spread.call(around(person_cell(fav)), 5.0 * fond, {"sleep": true})
		var desk = world.get("tally")
		if cat["affinity"]["tally"] >= 0.6 and desk is Array:
			spread.call(around(Vector2i(desk[0], desk[1])), 3.0 * cat["affinity"]["tally"], {"sleep": true})
	elif mood == "curious":
		if fav != "" and not with_cat(fav):  # gone up or down the stairs: after them
			list.append({"at": person_cell(fav), "level": int(people[fav].get("level", 0)), "w": 5.0 * fond, "perch": true, "near_only": true, "watch": fav, "fav": true})
		elif fav != "":
			spread.call(around(person_cell(fav)), 5.0 * fond, {"watch": fav, "fav": true})
		spread.call(cells_where(func(c): return can_settle(c) and by(c, ["pool"], STEPS4)), 3.0, {})
		if with_cat(_last_arrived):
			spread.call(around(person_cell(_last_arrived)), 4.0, {"watch": _last_arrived})
		var tables := []
		for w in ["player", "tally"]:
			if with_cat(w):
				tables.append_array(around(person_cell(w), func(c): return id_at(c) == "map_table"))
		spread.call(tables, 5.0, {"perch": true})
	elif mood == "playful":
		spread.call(cells_where(func(c): return id_at(c) == "papers" and can_settle(c)), 3.0, {"bat": true})
		spread.call(cells_where(func(c): return id_at(c) == "quill_toy" and can_settle(c)), 3.0, {"bat": true})
	return list.filter(func(p): return p.get("perch", false) or (p["at"] != cat_cell() and free_cell(p["at"])))


func go(target: Dictionary, t: float, pace: float = CAT_STEP_MS) -> bool:
	var there := int(target.get("level", cat_level()))
	cat["via_stairs"] = there != cat_level()
	var goals: Array
	if cat["via_stairs"]:  # on another floor: first to the stairs that lead that way
		goals = Floors.flights_toward(ground, cat_level(), there).map(func(f): return Vector2i(int(f["at"][0]), int(f["at"][1])))
	else:
		goals = around(target["at"], open_cell) if target.get("perch", false) else [target["at"]]
	var path = Walking.bfs(cat_cell(), goals, open_cell) if not goals.is_empty() else null
	if path == null:
		cat["rest_until"] = t + 20 * S
		return false
	cat["path"] = path
	cat["goal"] = target
	cat["pace"] = pace
	if path.is_empty():
		_reached(t)
	return true


## At the end of a path: down (or up) the stairs and on toward the goal, or there.
func _reached(t: float) -> void:
	var flight := Floors.stair_at(ground, cat["x"], cat["y"], cat_level()) if cat["via_stairs"] else {}
	cat["via_stairs"] = false
	if flight.is_empty():
		arrive(t)
		return
	var was := cat_level()
	var way := Floors.land(cat, flight)
	cat["lift"] = 0
	world = floors.get(cat_level(), ground)
	var name := cat_name.substr(0, 1).to_upper() + cat_name.substr(1)
	if people.has("player") and int(people["player"].get("level", 0)) == was:  # the owner sees it go
		on_log.call("%s pads %s the stairs." % [name, way])
	elif with_cat("player"):
		on_log.call("%s comes %s the stairs." % [name, way])
	var g: Dictionary = cat["goal"]
	if g.get("at") is Vector2i:
		go(g, t, cat["pace"])
	else:
		arrive(t)


# ---------- laps (denizens.js) ----------
# Odds by how fond it is of them (cat.py lap_odds: mostly when fond, rarely when friendly, never when
# wary). If they stand, move or walk, it hops down beside them, offended; nothing is said to the server,
# so its liking does not change.

static func seated(p) -> bool:
	return p is Dictionary and p.get("pose") is Dictionary and p["pose"].get("how") == "sit" and not p.get("moving", false)


static func lap_lift(p: Dictionary) -> int:
	var pose: Dictionary = p.get("pose", {})
	return (0 if pose.get("floor", false) else int(pose.get("h", 0))) + LAP_LIFT


func lap_target():
	var who := ["player", "tally"]
	if rng.randf() < 0.5:
		who.reverse()
	for w in who:
		var p = people.get(w) if with_cat(w) else null
		if seated(p) and rng.randf() < float(cat["lap_odds"].get(w, 0.0)):
			return {"at": person_cell(w), "lap": w, "sleep": true}
	return null


## The same rule as stays_on_lap() in cat.py.
func still_on_lap() -> bool:
	var p = people.get(cat["lap"])
	return p is Dictionary and person_cell(cat["lap"]) == cat_cell() and p.get("pose") is Dictionary and p["pose"].get("how") == "sit"


## Off the lap, onto a free cell beside the sitter. Spoken only when it is offended (they got up).
func leave_lap(offended: bool, t: float = 0.0) -> void:
	if cat["lap"] == "":
		return
	var who: String = cat["lap"]
	cat.merge({"lap": "", "sleeping": false, "lift": 0}, true)
	var cells := around(cat_cell(), func(c): return can_settle(c) and free_cell(c))
	if cells.is_empty():
		cells = around(cat_cell(), func(c): return open_cell(c) and free_cell(c))
	if not cells.is_empty():
		cat["x"] = cells[0].x
		cat["y"] = cells[0].y
	if offended:
		if who == "player" or (people.has("player") and room_at(person_cell("player")) == room_at(cat_cell())):
			on_log.call(cat["hop_text"] if str(cat["hop_text"]) != "" else "%s hops down, offended." % cat_name.capitalize())
		cat["rest_until"] = t + span(15, 40)


func _leave_perch() -> void:
	if cat["lap"] != "":
		leave_lap(false)
		return
	if cat["perch"] == "":
		return
	var off = around(cat_cell(), func(c): return open_cell(c) and free_cell(c))
	if not off.is_empty():
		cat["x"] = off[0].x
		cat["y"] = off[0].y
	cat["perch"] = ""
	cat["on_desk"] = false
	cat["lift"] = 0


func choose(t: float, busy: bool) -> void:
	if busy and cat["mood"] != "hungry":  # the ledger is busiest: go and sit on it
		var desks := cells_where(func(c): return id_at(c) == "desk")
		if not desks.is_empty():
			go({"at": desks[desks.size() / 2], "perch": true, "desk": true}, t)
			return
	if cat["mood"] == "hungry":  # the bowl first; after waiting a while there, Tally; then the bowl again
		if cat["hunger"] == "bowl" and people.has("tally"):
			cat["hunger"] = "tally"
			go({"at": person_cell("tally"), "level": int(people["tally"].get("level", 0)), "perch": true, "near_only": true, "hungry": true}, t)
			return
		var bowl_level := cat_level()
		var bowls := cells_where(func(c): return id_at(c) == "cat_bowl")
		if bowls.is_empty() and cat_level() != int(ground.get("level", 0)):  # the bowl is downstairs (or up)
			bowl_level = int(ground.get("level", 0))
			bowls = on_floor(func(): return cells_where(func(c): return id_at(c) == "cat_bowl"), bowl_level)
			world = floors.get(cat_level(), ground)
		cat["hunger"] = "bowl"
		if not bowls.is_empty():
			go({"at": bowls[0], "level": bowl_level, "perch": true, "near_only": true, "hungry": true}, t)
			return
	var lap = lap_target() if cat["mood"] == "sleepy" else null
	if lap != null and go(lap, t):
		return
	var opts := places(cat["mood"])
	if opts.is_empty():
		opts = places("sleepy")
	var target = weighted(opts)
	if target == null:
		cat["rest_until"] = t + 30 * S
		return
	go(target, t)


func arrive(t: float) -> void:
	var g: Dictionary = cat["goal"]
	cat["goal"] = {}
	if g.get("lap", "") != "":
		var p = people.get(g["lap"])
		if seated(p) and person_cell(g["lap"]) == cat_cell() and cat["mood"] == "sleepy":  # still sitting: onto the lap
			cat.merge({"lap": g["lap"], "sleeping": true, "batting": false, "lift": lap_lift(p), "rest_until": t + span(150, 360)}, true)
			return
		if not free_cell(cat_cell()):  # they got up on the way: never share a cell with someone who is not a lap
			var off := around(cat_cell(), func(c): return open_cell(c) and free_cell(c))
			if not off.is_empty():
				cat["x"] = off[0].x
				cat["y"] = off[0].y
		cat.merge({"lift": 0, "sleeping": false, "rest_until": t + span(10, 25)}, true)
		return
	if g.get("perch", false) and not g.get("near_only", false):  # onto the desk or the map table
		cat["x"] = g["at"].x
		cat["y"] = g["at"].y
		cat["perch"] = id_at(cat_cell())
		cat["on_desk"] = g.get("desk", false)
	elif not free_cell(cat_cell()) and cat["follow"].is_empty():
		var off = around(cat_cell(), func(c): return can_settle(c) and free_cell(c))
		if off.is_empty():
			off = around(cat_cell(), func(c): return open_cell(c) and free_cell(c))
		if not off.is_empty():
			cat["x"] = off[0].x
			cat["y"] = off[0].y
		cat.merge({"lift": 0, "sleeping": false, "batting": false, "rest_until": t + span(10, 25)}, true)
		return
	elif forbidden(cat_cell()) and cat["follow"].is_empty():  # never settle by a doorway, the bell or the mat
		var next = Walking.bfs(cat_cell(), cells_where(can_settle), open_cell)
		if next != null and not next.is_empty():
			cat["path"] = next
			cat["goal"] = {"settle_only": true}
			return
	cat["lift"] = LIFT.get(id_at(cat_cell()), 0)
	cat["sleeping"] = g.get("sleep", false) and cat["mood"] == "sleepy" and rng.randf() < 0.85
	cat["batting"] = g.get("bat", false)
	cat["rest_until"] = t + (60 * S if g.get("desk", false) else 120 * S if g.get("hungry", false) else span(90, 210) if cat["sleeping"] else span(15, 35) if cat["batting"] else span(25, 60))
	var fond: float = cat["affinity"].get(g.get("watch", ""), 0.0) if g.get("fav", false) else 0.0
	if fond >= 0.6 and rng.randf() < 0.3 * fond:  # very fond: sometimes it tags along for a few steps
		cat["follow"] = {"who": g["watch"], "until": t + span(12, 30)}


## One of the cat's moments (every 150 ms in the browser). `busy`: four or more wait in the ledger.
func cat_step(t: float, clock: float, busy: bool) -> void:
	on_floor(func(): _cat_step(t, clock, busy))


func _cat_step(t: float, clock: float, busy: bool) -> void:
	cat["quiet"] = quiet(t)
	_watch_arrivals(t)
	if cat["lap"] != "" and not still_on_lap():  # they stood up, moved or walked off
		leave_lap(true, t)
		return
	if hungry(clock) and cat["mood"] != "hungry" and cat["follow"].is_empty():
		cat["mood"] = "hungry"
		cat["hunger"] = ""
		if not cat["sleeping"] and cat["path"].is_empty():
			cat["rest_until"] = minf(cat["rest_until"], t + 5 * S)
	elif not hungry(clock) and cat["mood"] == "hungry":
		cat["mood"] = "playful"
		cat["hunger"] = ""
	if not cat["come"].is_empty() and t >= cat["come"]["at"]:  # it heard you, and pretends it didn't
		var who: String = cat["come"]["who"]
		cat["come"] = {}
		if people.has(who):
			_leave_perch()
			cat.merge({"sleeping": false, "batting": false, "mood": "curious"}, true)
			go({"at": person_cell(who), "level": int(people[who].get("level", 0)), "perch": true, "near_only": true}, t, CAT_STEP_MS * 1.7)
		return
	if cat_held:  # OWNER is talking with it (Interact): it stays put until the talk closes (OWNER, 9 Dec)
		return
	if not cat["path"].is_empty():
		if t < cat["next_step"]:
			return
		cat["next_step"] = t + cat["pace"] * (0.8 + rng.randf() * 0.5)
		var c: Vector2i = cat["path"].pop_front()
		cat["x"] = c.x
		cat["y"] = c.y
		cat["lift"] = 0
		if cat["path"].is_empty():
			_reached(t)
		return
	if not cat["follow"].is_empty():
		var w: String = cat["follow"]["who"]
		if t > cat["follow"]["until"] or not with_cat(w):
			cat["follow"] = {}
			cat["rest_until"] = t + span(20, 40)
			return
		if dist(cat_cell(), person_cell(w)) > 1:
			var path = Walking.bfs(cat_cell(), around(person_cell(w), open_cell), open_cell)
			if path != null and not path.is_empty():
				cat["path"] = path.slice(0, 3)
				cat["pace"] = CAT_STEP_MS * 0.7
				cat["goal"] = {"follow_step": true}
		return
	if t < cat["rest_until"]:
		return
	if cat["perch"] == "desk" and busy:
		cat["rest_until"] = t + 30 * S
		return
	var coming := ["player", "tally"].filter(func(w): return t < _nearing_until.get(w, 0.0))
	if not coming.is_empty() and cat["mood"] != "hungry":
		var odds := 0.0
		for w in coming:
			odds = maxf(odds, cat["stay_odds"][w])
		if rng.randf() < odds:  # someone it likes is coming over: it may wait for them
			cat["rest_until"] = t + span(10, 25)
			return
	var woke: bool = cat["sleeping"]
	_leave_perch()
	cat["sleeping"] = false
	cat["batting"] = false
	if cat["mood"] != "hungry":
		cat["mood"] = "playful" if woke and rng.randf() < 0.5 else pick_mood()
	choose(t, busy)


## Whether it may fidget (a wash, a tail flick: art/characters/vellum/fidgets.json): only sitting awake,
## not on a lap, not walking, not batting, not in a tend_cat reaction (a purr, a pounce, answering a call)
## and not after being fed, while it follows whoever fed it (Tally's rules, 9 Dec).
func quiet(t: float) -> bool:
	return not (cat["sleeping"] or cat["lap"] != "" or cat["moving"] or not cat["path"].is_empty() or cat["batting"]
		or t < float(cat.get("purr_until", 0.0)) or t < float(cat.get("pounce_until", 0.0)) or not cat["come"].is_empty()
		or not cat["follow"].is_empty())


## What the server said happened when someone tended the cat (cat.py), played out here.
func apply(res: Dictionary, who: String, t: float, clock: float) -> void:
	on_floor(func(): _apply(res, who, t, clock))


func _apply(res: Dictionary, who: String, t: float, clock: float) -> void:
	if not res.get("ok", true) and not res.has("effect"):
		return
	set_affinity(res["cat"] if res.get("cat") is Dictionary and res["cat"].has("affinity") else res)
	if res.get("cat") is Dictionary and res["cat"].get("fed_at"):
		cat["fed_at"] = float(res["cat"]["fed_at"]) * 1000.0
	match str(res.get("effect", "")):
		"purr":
			cat["purr_until"] = t + 6 * S
			cat["rest_until"] = maxf(cat["rest_until"], t + 20 * S)
		"blink":
			cat["purr_until"] = 0.0
		"walk_off":
			cat.merge({"sleeping": false, "batting": false, "mood": "curious"}, true)
			_leave_perch()
			var far := (places("sleepy") + places("curious")).filter(func(p): return not p.get("perch", false) and dist(p["at"], cat_cell()) > 4)
			var target = weighted(far)
			if target != null:
				target["sleep"] = false
				go(target, t)
		"fed":
			if not (res.get("cat") is Dictionary and res["cat"].get("fed_at")):
				cat["fed_at"] = clock
			cat.merge({"mood": "playful", "hunger": "", "sleeping": false, "batting": false, "path": []}, true)
			_leave_perch()
			cat["follow"] = {"who": who, "until": t + float(res.get("follow_seconds", 60)) * S}
		"pounce":
			cat["pounce_until"] = t + 2500
			cat["batting"] = true
			cat["rest_until"] = maxf(cat["rest_until"], t + 20 * S)
		"come":
			cat["come"] = {"who": who, "at": t + span(1.5, 3.5)}


## Where it is, in words, for Tally's game_state and the look text (denizens.js whereWord).
func where_word() -> String:
	return on_floor(_where_word)


func _where_word() -> String:
	if cat["lap"] != "":
		return "on Tally's lap" if cat["lap"] == "tally" else "on OWNER's lap"
	if cat["perch"] == "desk":
		return "on the desk, sitting squarely on the open ledger"
	if cat["perch"] == "map_table":
		return "on the map table"
	var here := id_at(cat_cell())
	match here:
		"cushion":
			return "on its cushion"
		"hammock":
			return "in the hammock"
		"couch":
			return "on the couch"
		"papers":
			return "among the loose pages"
		"quill_toy":
			return "by the quill on a string"
	if by(cat_cell(), ["cat_bowl"]):
		return "by its bowl"
	if by(cat_cell(), ["fireplace", "fireplace_side", "fireplace_side_e"]):
		return "by the fireplace"
	if by(cat_cell(), ["brazier"]):
		return "by a brazier"
	if by(cat_cell(), ["pool"], STEPS4):
		return "at the pool's edge, watching the water"
	return ""


## Where it is walking to, in words ("to its cushion, in the Hearth"), or "" when it is not going
## anywhere it can name. So a cat that crossed the vault between two of Tally's looks was seen leaving.
func heading_word() -> String:
	return on_floor(_heading_word)


func _heading_word() -> String:
	var g = cat.get("goal")
	if cat["path"].is_empty() or not (g is Dictionary) or not (g.get("at") is Vector2i):
		return ""
	var at: Vector2i = g["at"]
	if int(g.get("level", cat_level())) != cat_level():  # bound for another floor
		return "%s the stairs" % ("up" if int(g.get("level", 0)) > cat_level() else "down")
	var what: String = {"cushion": "its cushion", "cat_bowl": "its bowl", "hammock": "the hammock", "couch": "the couch",
		"desk": "the desk", "map_table": "the map table"}.get(id_at(at), "")
	if what == "" and g.get("perch", false):
		what = "someone"
	var room: String = str(room_at(at).get("name", ""))
	if what == "":
		return "to %s" % room if room != "" and room != str(room_at(cat_cell()).get("name", "")) else ""
	return "to %s%s" % [what, (", in " + room) if room != "" else ""]


func doing_word() -> String:
	return on_floor(_doing_word)


func _doing_word() -> String:
	if not cat["path"].is_empty() or not cat["come"].is_empty():
		if not cat["follow"].is_empty():
			return "following someone about"
		var heading := _heading_word()
		return "on its way %s, with purpose" % heading if heading != "" else "on its way somewhere, with purpose"
	if cat["sleeping"]:
		return "asleep, curled up nose to tail"
	if cat["batting"]:
		return "batting at things with one paw"
	if cat["mood"] == "hungry":
		if cat["hunger"] == "tally":
			return "hungry, and staring at Tally about it"
		return "hungry, and waiting by its bowl" if _where_word() == "by its bowl" else "hungry"
	return {"sleepy": "drowsy", "curious": "sitting and watching, curious", "playful": "playful, tail twitching"}.get(cat["mood"], "sitting")


## What the game saves for the cat, and sends with talk and check-ins (cat.py reads it).
func snapshot() -> Dictionary:
	return {"x": cat["x"], "y": cat["y"], "level": cat_level(), "mood": cat["mood"], "asleep": cat["sleeping"], "on": where_word(),
		"lap": "owner" if cat["lap"] == "player" else cat["lap"]}


## The cat, in Tally's game_state (main.js catText, without laps): where, how, how far from Tally.
func cat_text(tally_cell: Vector2i, clock: float, tally_level: int = 0) -> String:
	return on_floor(func(): return _cat_text(tally_cell, clock, tally_level))


func _cat_text(tally_cell: Vector2i, clock: float, tally_level: int) -> String:
	var r := room_at(cat_cell())
	var where := _where_word()
	var steps := dist(cat_cell(), tally_cell) if tally_level == cat_level() else 99  # the same rule as steps() in cat.py
	var away := "" if tally_level == cat_level() else " %s from you." % Floors.apart_word(tally_level, cat_level())
	if cat["lap"] != "":  # asleep on someone's lap: the words are lap_text() in cat.py
		var near := " You can tend it with tend_cat." if cat["lap"] == "tally" else (" It is right next to you." if steps <= 1 else away if away != "" else " It is %d steps from you." % steps)
		var lap := " %s is asleep on %s lap. In %s at (%d,%d).%s" % [cat_name, "your" if cat["lap"] == "tally" else "OWNER's",
				r.get("name", "the vault"), cat["x"], cat["y"], near]
		if hungry(clock):
			lap += " It has not been fed for over three hours."
		return lap + (" " + str(cat["fondness_text"]) if str(cat["fondness_text"]) != "" else "")
	var s := " %s, the vault cat, is %s%s, in %s at (%d,%d)," % [cat_name, _doing_word(), (", " + where) if where != "" else "",
			r.get("name", "the vault"), cat["x"], cat["y"]]
	if cat_level() != int(ground.get("level", 0)):
		s = s.trim_suffix(",") + " on %s," % Floors.name_of(ground, cat_level())
	s += " right next to you (you can tend it with tend_cat)." if steps <= 1 else away if away != "" else " %d steps from you." % steps
	if hungry(clock):
		s += " It has not been fed for over three hours."
	if str(cat["fondness_text"]) != "":
		s += " " + str(cat["fondness_text"])
	return s


func restore(saved, t: float) -> bool:
	if saved is Dictionary and floors.has(int(saved.get("level", 0))):
		cat["level"] = int(saved.get("level", 0))
	var ok = on_floor(func(): return _restore(saved, t))
	if not ok:
		cat["level"] = int(ground.get("level", 0))
	return ok


func _restore(saved, t: float) -> bool:
	if not (saved is Dictionary):
		return false
	if saved.get("fed_at"):
		cat["fed_at"] = float(saved["fed_at"]) * 1000.0
	set_affinity(saved)
	if saved.get("x") == null or not can_settle(Vector2i(int(saved["x"]), int(saved["y"]))):
		return false
	var at := Vector2i(int(saved["x"]), int(saved["y"]))
	var asleep := bool(saved.get("asleep", false))
	if str(saved.get("lap", "")) != "":  # the lap went when the session did: it wakes beside where it was
		var off := around(at)
		if off.is_empty():
			return false
		at = off[0]
		asleep = false
	cat.merge({"x": at.x, "y": at.y, "rx": float(at.x), "ry": float(at.y), "mood": str(saved.get("mood", "sleepy"))}, true)
	cat["sleeping"] = asleep and cat["mood"] == "sleepy"
	cat["lift"] = LIFT.get(id_at(at), 0)
	cat["rest_until"] = t + span(20, 60)
	return true


# ---------- Brass ----------

func brass_ok(c: Vector2i) -> bool:
	return open_cell(c) and not forbidden(c) and id_at(c) != "cushion"


func station(goal: String):
	var a = world.get("brass", {}).get(goal)
	return Vector2i(a[0], a[1]) if a is Array else null


func _wander_spots() -> Array:
	var out := []
	var ob = station("outbox")
	if ob != null:
		out.append_array([ob, ob, ob])  # his bench, more often than not
	out.append_array(cells_where(func(c): return brass_ok(c) and (by(c, WARM) or by(c, ["pool", "map_table", "shelf", "archive_shelf", "scribe_desk", "bed"], STEPS4))))
	return out.filter(func(c): return brass_ok(c) and c != cat_cell())


func _new_wander() -> void:
	var here := Vector2i(brass["x"], brass["y"])
	var spots := _wander_spots().filter(func(c): return dist(c, here) > 3)
	brass["wander_at"] = pick(spots) if not spots.is_empty() else station("outbox")


func _stand_cell(goal: String):
	if goal == "wander":
		if brass["wander_at"] == null:
			_new_wander()
		return brass["wander_at"]
	var a = station(goal)
	if a == null:
		return null
	if brass_ok(a):
		return a
	for r in range(1, 4):
		var ring := []
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c: Vector2i = a + Vector2i(dx, dy)
				if maxi(absi(dx), absi(dy)) == r and brass_ok(c):
					ring.append(c)
		if not ring.is_empty():
			ring.sort_custom(func(p, q): return absi(p.x - a.x) + absi(p.y - a.y) < absi(q.x - a.x) + absi(q.y - a.y))
			return ring[0]
	return null


## Where the server says Brass should be (/api/brass).
func brass_set(st) -> void:
	brass["want"] = st if st is Dictionary else {"present": false}


func _brass_goal() -> String:
	var w: Dictionary = brass["want"]
	if not w.get("present", false):
		return "wander"
	if w.get("stage") == "reporting" and brass["pinned"] == w.get("errand"):
		return str(w.get("then", "wander"))
	return str(w.get("goes", "wander"))


func brass_step(t: float) -> void:
	var w: Dictionary = brass["want"]
	if w.get("present", false) and w.get("stage") == "fetching" and not brass["fetched"].has(w.get("errand")):
		if brass["hidden"] or not brass_live:
			brass["fetched"][w["errand"]] = true  # nobody inside to fetch: he is told at once
			on_brass_fetched.call(str(w["errand"]))
		elif not brass["fetch_asked"].has(w["errand"]):  # send the imp to him (denizens.js brassStep)
			brass["fetch_asked"][w["errand"]] = true
			imp_out.append({"fetch": true, "errand": str(w["errand"]), "title": str(w.get("title", ""))})
	if brass["hidden"]:
		if not w.get("present", false) and brass["wander_at"] == null:
			_new_wander()
		var at = brass["wander_at"] if not w.get("present", false) else _stand_cell(_brass_goal())
		if at == null:
			return
		brass.merge({"x": at.x, "y": at.y, "rx": float(at.x), "ry": float(at.y), "hidden": false, "goal": _brass_goal(), "arrived": true}, true)
		brass["rest_until"] = t + span(20, 80)
		brass["tinker"] = station("outbox") != null and dist(at, station("outbox")) <= 1
		return
	var goal := _brass_goal()
	if goal == "wander" and brass["goal"] == "wander" and brass["arrived"] and t >= brass["rest_until"]:
		_new_wander()
		brass["goal"] = ""
	if goal != brass["goal"]:
		if goal == "wander" and brass["goal"] not in ["", "wander"]:
			_new_wander()
		brass.merge({"goal": goal, "arrived": false, "tinker": false}, true)
		var to = _stand_cell(goal)
		var path = Walking.bfs(Vector2i(brass["x"], brass["y"]), [to], open_cell) if to != null else null
		brass["path"] = path if path != null else []
	if not brass["path"].is_empty():
		if t < brass["next_step"]:
			return
		brass["next_step"] = t + BRASS_STEP_MS
		var c: Vector2i = brass["path"].pop_front()
		brass["x"] = c.x
		brass["y"] = c.y
		return
	if not brass["arrived"]:
		brass["arrived"] = true
		_brass_arrive(goal, t)
	if goal == "board" and w.get("stage") == "reporting" and brass["pinned"] != w.get("errand") and t >= brass["pause_until"]:
		brass["pinned"] = w["errand"]
		if not brass["told"].has(w["errand"]):
			brass["told"][w["errand"]] = true
			on_brass_seen.call(str(w["errand"]))


func _brass_arrive(goal: String, t: float) -> void:
	var w: Dictionary = brass["want"]
	var title := str(w.get("title", "an errand"))
	brass["tinker"] = goal == "outbox"
	if goal == "outbox":
		on_log.call("Brass spreads his tools on the Outbox table and gets to work on \"%s\"." % title)
	elif goal == "board":
		on_log.call("Brass pins a note to the notice board: \"%s\" %s." % [title, "failed" if w.get("outcome") == "failed" else "is done"])
		brass["pause_until"] = t + BOARD_PAUSE_MS
	else:
		var ob = station("outbox")
		brass["tinker"] = ob != null and dist(Vector2i(brass["x"], brass["y"]), ob) <= 1
		brass["rest_until"] = t + span(40, 140)


# ---------- the imp (denizens.js) ----------

## An errand started (board.gd's check): the imp runs out with it, unless it is Brass's code errand
## (then brass_step sends the imp to fetch him).
func errand_out(e: Dictionary) -> void:
	if not (brass_live and e.get("kind") == "code"):
		imp_out.append({"errand": str(e.get("id", "")), "title": str(e.get("title", ""))})


## An errand came back: the imp brings the report in and pins it to the board.
func errand_back(e: Dictionary) -> void:
	imp_back.append({"errand": str(e.get("id", "")), "title": str(e.get("title", ""))})


## The floor cell just inside the way out.
func exit_in() -> Vector2i:
	var ex := _vec(world.get("exit", world.get("spawn", [0, 0])))
	for d in STEPS4:
		if open_cell(ex + d):
			return ex + d
	return _vec(world.get("spawn", [0, 0]))


func board_side():
	for c in cells_where(func(c): return id_at(c) == "notice_board"):
		for d in STEPS4:
			if open_cell(c + d):
				return c + d
	return null


func desk_side() -> Vector2i:
	return _vec(world.get("tally", [0, 0])) + Vector2i(0, 1)


func _imp_go(from: Vector2i, goals: Array, job: Dictionary) -> void:
	var path = Walking.bfs(from, goals, open_cell) if not goals.is_empty() else null
	imp.merge({"x": from.x, "y": from.y, "rx": float(from.x), "ry": float(from.y), "path": path if path != null else [],
		"job": job, "hidden": false, "alpha": 1.0}, true)


func imp_step(t: float) -> void:
	if imp["hidden"]:
		if not imp_back.is_empty():
			var e: Dictionary = imp_back.pop_front()
			var side = board_side()
			_imp_go(exit_in(), [side if side != null else desk_side()], {"kind": "pin", "errand": e})
			imp["carrying"] = true
			on_log.call("The door opens and the imp scurries in with a rolled-up report: \"%s\"." % e["title"])
		elif not imp_out.is_empty():
			var e: Dictionary = imp_out.pop_front()
			imp["carrying"] = false
			if e.get("fetch", false):
				var stop := Vector2i(brass["x"], brass["y"]) if brass["path"].is_empty() else Vector2i(brass["path"][-1])
				var beside := around(stop, func(c): return can_settle(c) and id_at(c) != "cushion")
				_imp_go(desk_side(), beside if not beside.is_empty() else around(stop, open_cell), {"kind": "fetch", "errand": e})
				on_log.call("An imp hops off Tally's desk and runs to fetch Brass for \"%s\"." % e["title"])
			else:
				_imp_go(desk_side(), [exit_in()], {"kind": "out", "errand": e})
				on_log.call("An imp hops down from Tally's desk with the brief for \"%s\" and runs for the door." % e["title"])
		return
	if not imp["path"].is_empty():
		if t < imp["next_step"]:
			return
		imp["next_step"] = t + IMP_STEP_MS
		var c: Vector2i = imp["path"].pop_front()
		imp["x"] = c.x
		imp["y"] = c.y
		return
	var job: Dictionary = imp["job"]
	match str(job.get("kind", "")):
		"fetch":
			var e: Dictionary = job["errand"]
			var w: Dictionary = brass["want"]
			if w.get("present", false) and str(w.get("errand")) == e["errand"] and w.get("stage") == "fetching":
				on_log.call("The imp tugs at Brass's apron, points towards the Outbox table, and scampers off for the door.")
			else:
				on_log.call("The imp finds Brass already on the move, shrugs, and scampers off for the door.")
			if not brass["fetched"].has(e["errand"]):
				brass["fetched"][e["errand"]] = true
				on_brass_fetched.call(e["errand"])
			_imp_leave()
		"pin":  # a small flourish at the board (a hop, the paper fluttering up to the cork), then away
			on_log.call("The imp hops, slaps the report onto the notice board with a flourish, bows to nobody in particular, and leaves.")
			imp["carrying"] = false
			imp["flourish_at"] = t
			imp["job"] = {"kind": "flourish", "until": t + FLOURISH_MS}
		"flourish":
			if t < float(job["until"]):
				return
			imp["flourish_at"] = -1.0
			_imp_leave()
		_:  # out of the door: fade away
			imp["alpha"] = float(imp["alpha"]) - 0.08
			if imp["alpha"] <= 0.0:
				imp["hidden"] = true
				imp["job"] = {}


func _imp_leave() -> void:
	imp["job"] = {"kind": "leave"}
	var path = Walking.bfs(Vector2i(imp["x"], imp["y"]), [exit_in()], open_cell)
	imp["path"] = path if path != null else []


func look_at_imp() -> String:
	return "A small soot-coloured imp with a rolled-up report under one arm. It is in a hurry." if imp["carrying"] \
			else "A small soot-coloured imp, the vault's errand runner. It is in a hurry."


## The imp, in Tally's game_state, while it is about.
func imp_text() -> String:
	if imp["hidden"]:
		return ""
	var job: Dictionary = imp["job"]
	var title: String = str(job.get("errand", {}).get("title", "")) if job.get("errand") is Dictionary else ""
	match str(job.get("kind", "")):
		"out":
			return "The imp is running out of the vault with the brief for \"%s\"." % title
		"fetch":
			return "The imp is running to fetch Brass for \"%s\"." % title
		"pin", "flourish":
			return "The imp is pinning the report on \"%s\" to the notice board." % title if title != "" else "The imp is at the notice board."
	return "The imp is on its way out."


## Brass, in Tally's game_state (denizens.js brassText).
func brass_text() -> String:
	if brass["hidden"]:
		return ""
	var w: Dictionary = brass["want"]
	if brass["goal"] == "wander" or not w.get("present", false):
		return "Brass is between jobs, pottering about %s%s." % [room_at(Vector2i(brass["x"], brass["y"])).get("name", "the vault"), " at his Outbox table" if brass["tinker"] else ""]
	if w.get("stage") == "fetching":
		return "Brass is at the Outbox table, working on \"%s\"." % w.get("title", "") if brass["arrived"] and brass["goal"] == "outbox" else "Brass is on his way to the Outbox table to work on \"%s\"." % w.get("title", "")
	if brass["pinned"] == w.get("errand"):
		return "Brass has pinned his report and is moving on."
	return str(w.get("say", "") if brass["arrived"] else w.get("going", ""))


static func _vec(a) -> Vector2i:
	return a if a is Vector2i else Vector2i(int(a[0]), int(a[1]))
