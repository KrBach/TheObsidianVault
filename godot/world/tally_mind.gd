extends RefCounted
## Tally's own movement: a port of "Tally moves" in the old browser client's main.js. Tally always has
## something they are doing, and why (`doing`):
##   round   no choice in force. With check-ins on, Tally stays put until the next check-in chooses;
##           with them off, the game walks Tally between world.tally_posts (not their choice)
##   go      walking to a place they chose, then staying there
##   stay    staying where they are
##   follow  walking a step or two behind the owner
## "go", "stay" and "follow" come from Tally: from the game tools in a reply (intent events) or from a
## check-in (/api/tick). They hold until the next check-in asks again (or longer, for a firm promise);
## meanwhile the round does not move Tally. If check-ins are off or paused, they lapse after a while.
##
## Time is passed in (`now`, milliseconds) and the dice are seeded, so the tests can drive it. Sitting,
## lying and walking in place (poses.gd): "settle" takes Tally to a spot and the pose is taken on
## arrival; any step clears it.
##
## Levels (floors.gd): Tally walks on their own floor (tally.level). A place on another floor is reached
## by the stairs: the route goes to a flight that leads that way, Tally takes it on arriving there
## (via_stairs) and carries on toward the goal from the landing. Stairs on the way to a goal on the same
## floor are walked over, not taken. The owner is in the way, and close enough to notice, only on the
## same floor.

const Walking := preload("res://world/walking.gd")
const Poses := preload("res://world/poses.gd")
const Floors := preload("res://world/floors.gd")

const BELL_FIRM_MS := 120000.0  # after the bell, Tally stays by the owner at least two minutes
const STEP_MS := 380  # one of Tally's steps (TALLY_STEP_MS)
const NOTICE_RANGE := 3  # the owner this close: Tally waits rather than walks off
const SOFT_HOLD_MS := 20 * 60 * 1000  # a choice lapses after this if no check-in renews it
const DEFAULT_ROUND := "the game's default round (ticks are off, so this route is not your choice)"

var world := {}  # the whole world (the ground floor, with every level and the stairs)
var floors := {}  # level -> that floor's world (floors.gd)
var via_stairs := false  # the path ends on a flight Tally means to take
var tally: Dictionary  # the entity: x, y, rx, ry, … (shared with WorldView)
var player: Dictionary
var doing := {"kind": "round", "why": DEFAULT_ROUND, "since": 0, "soft_until": 0, "firm_until": 0, "name": ""}
var path := []
var goal := {}  # {at: Vector2i, name, room, dwell: [a, b]}
var plan := []  # the rest of a small round Tally planned at a check-in
var post := {}
var wait_until := 0.0
var arrived_at := 0.0
## Set when Tally reaches a place they chose with nothing planned after it: main.gd sends an arrival
## check-in (they look around and decide again, at most ARRIVAL_CHAIN times in a row). {} otherwise.
var arrival_due := {}
var busy := false  # a reply is being written
var talking := false  # the owner has the talk line open
var on_log := func(_text: String): pass  # action lines for the log
var rng := RandomNumberGenerator.new()
var want_pose := ""  # the pose to take on arriving (from a settle)


func _init(w: Dictionary, t: Dictionary, p: Dictionary, seed_value: int = 0) -> void:
	set_world(w)
	tally = t
	player = p
	rng.seed = seed_value if seed_value != 0 else Time.get_ticks_usec()


## A new world from the server (Tally or the owner changed a room): walk on its floors from now on.
func set_world(w: Dictionary) -> void:
	world = w
	floors = Floors.all(w)
	if not still_posed(here_w(), tally):  # the seat was cleared or swapped under Tally: they stand (Tally's 8 Dec item 14)
		tally["pose"] = {}
		want_pose = ""


## Whether a figure's pose still fits the cell it is on in `w`: the same kind of seat (or bare floor for
## a floor pose), at the same height. A cleared chair leaves a "sit" at chair height over nothing.
static func still_posed(w: Dictionary, e: Dictionary) -> bool:
	var p = e.get("pose")
	if not p is Dictionary or p.is_empty():
		return true
	var x := int(e.get("x", 0))
	var y := int(e.get("y", 0))
	var how := str(p.get("how", ""))
	return Poses.can_pose(w, x, y, how) and Poses.pose_on(w, x, y, how) == p


func level() -> int:
	return int(tally.get("level", 0))


## The floor Tally is on, as a world dictionary.
func here_w() -> Dictionary:
	return floors.get(level(), world)


func same_level() -> bool:
	return int(player.get("level", 0)) == level()


func ticks_on() -> bool:
	return float(world.get("status", {}).get("tick_minutes", 0)) > 0


func set_doing(kind: String, why: String, now: float, extra: Dictionary = {}) -> void:
	doing = {"kind": kind, "why": why, "since": now, "soft_until": now + SOFT_HOLD_MS, "firm_until": 0.0, "name": ""}
	doing.merge(extra, true)


func cell() -> Vector2i:
	return Vector2i(tally["x"], tally["y"])


func free_cell(c: Vector2i) -> bool:
	return Walking.walkable(here_w(), c.x, c.y, [Vector2i(player["x"], player["y"])] if same_level() else [])


## The path to any of `goals` on `goal_level` (Tally's own by default). On another floor it is the path
## to the stairs that lead that way, and via_stairs says to take them on arrival. null: no way.
func route(goals: Array, goal_level: int = -999):
	var lv := level() if goal_level == -999 else goal_level
	via_stairs = false
	if lv == level():
		return Walking.bfs(cell(), goals, free_cell)
	var ways := Floors.flights_toward(world, level(), lv).map(func(f): return Vector2i(int(f["at"][0]), int(f["at"][1])))
	if ways.is_empty():
		return null
	var p = Walking.bfs(cell(), ways, free_cell)
	via_stairs = p != null
	return p


## The level a goal or a planned stop is on.
static func level_of(d: Dictionary) -> int:
	return int(d.get("level", 0)) if d.get("level") != null else 0


## Whether a choice still holds; one that ran out turns back into the round.
func held(now: float) -> bool:
	if doing["kind"] == "round":
		return false
	if now > maxf(doing["soft_until"], doing["firm_until"]):
		if doing["kind"] == "follow":
			on_log.call("Tally lets you go on alone.")
		set_doing("round", "your last choice ran out; staying put until you choose again" if ticks_on() else DEFAULT_ROUND, now)
		return false
	return true


func should_stay() -> bool:
	var close: bool = same_level() and maxi(absi(player["x"] - tally["x"]), absi(player["y"] - tally["y"])) <= NOTICE_RANGE
	if doing["kind"] == "go" and not path.is_empty() and not busy:
		return false  # a trip Tally chose goes ahead even with the owner close
	return busy or talking or close


## One of Tally's moments (every STEP_MS).
func tick(now: float) -> void:
	tally["quiet"] = not (busy or talking)  # no fidgets while the owner talks or a reply is being written
	if talking:  # in a conversation both stay put until it closes (OWNER, 9 Dec): a trip waits for the goodbye
		return
	var is_held := held(now)
	if doing["kind"] == "follow":
		_follow_step()
		return
	if should_stay():
		wait_until = maxf(wait_until, now + 8000)  # look up and wait a little after the owner leaves
		return
	if not path.is_empty():
		var next: Vector2i = path[0]
		if not free_cell(next):  # someone is in the way: plan again
			path = (route([goal["at"]], level_of(goal)) if doing["kind"] == "go" else []) if not goal.is_empty() else []
			if path == null:
				path = []
			return
		path.pop_front()
		_step(next)
		if path.is_empty():
			var dwell: Array = goal.get("dwell", [20, 60])
			wait_until = now + rng.randf_range(dwell[0], dwell[1]) * 1000.0
			post = goal
			arrived_at = now
			_take_wanted_pose()
			# a walk to a place Tally chose: look around and decide again. Not a settle that only took
			# Tally to the nearest seat (3 Dec: that started a check-in, which settled again, and so on).
			if doing["kind"] == "go" and plan.is_empty() and not doing.get("settling", false):
				arrival_due = {"name": str(goal.get("name", "")), "at": [tally["x"], tally["y"]], "level": level()}
		return
	if not plan.is_empty() and now >= wait_until and not doing["firm_until"] > now:
		var nxt: Dictionary = plan.pop_front()
		if send(_vec(nxt["at"]), str(nxt.get("name", "")), str(nxt.get("room", "")), str(nxt.get("why", "the next stop on the round you planned")), 0, now, true, level_of(nxt)) and not path.is_empty():
			on_log.call("Tally moves on, %s." % nxt.get("name", ""))
		return
	var posts: Array = world.get("tally_posts", [])
	if is_held or ticks_on() or posts.is_empty() or now < wait_until:
		return
	var choices := posts.filter(func(p): return p != post)
	var g: Dictionary = posts[0] if rng.randf() < 0.4 and post != posts[0] else choices[rng.randi() % choices.size()]
	var p = route([_vec(g["at"])], level_of(g))
	if p == null:
		wait_until = now + 5000
		return
	goal = g.duplicate()
	goal["at"] = _vec(g["at"])
	goal["level"] = level_of(g)
	path = p
	doing["why"] = DEFAULT_ROUND


func _step(c: Vector2i) -> void:
	tally["x"] = c.x
	tally["y"] = c.y
	tally["pose"] = {}  # a step clears a pose
	# only the flight the path ends on: stairs crossed on the way are walked over
	var flight := Floors.stair_at(world, c.x, c.y, level()) if via_stairs and path.is_empty() else {}
	if flight.is_empty():
		return
	via_stairs = false
	# the owner sees Tally go only from the room the stairs are in (main.js takeStairs)
	var was_with := same_level() and Poses.room_at(here_w(), c.x, c.y) == Poses.room_at(here_w(), player["x"], player["y"])
	var way := Floors.land(tally, flight)
	if was_with:
		on_log.call("Tally goes %s the stairs." % way)
	elif same_level():
		on_log.call("Tally comes %s the stairs." % way)
	# on to where Tally was going, now from the landing (following the owner plans again on its own)
	if doing["kind"] != "follow" and not goal.is_empty():
		var p = route([goal["at"]], level_of(goal))
		path = p if p != null else []


## The pose Tally has now ("" when standing).
func pose_how() -> String:
	var p = tally.get("pose")
	return str(p["how"]) if p is Dictionary and not p.is_empty() else ""


func set_pose(how: String) -> void:
	tally["pose"] = Poses.pose_on(here_w(), tally["x"], tally["y"], how) if how != "" else {}


func _take_wanted_pose() -> void:
	if want_pose != "" and Poses.can_pose(here_w(), tally["x"], tally["y"], want_pose):
		set_pose(want_pose)
	want_pose = ""


## Tally sits, lies or walks in place (main.js settleTally): at a named place, on the nearest piece
## that suits, or on the floor where they stand.
func settle(ev: Dictionary, firm: float, now: float) -> void:
	var lv := level_of(ev) if ev.get("at") is Array else level()
	if not floors.has(lv):
		on_log.call("Tally can't find a way %s." % ev.get("name", "there"))
		return
	var there: Dictionary = floors[lv]
	var others := [Vector2i(player["x"], player["y"])] if int(player.get("level", 0)) == lv else []
	var g := Poses.settle_goal(there, cell(), pose_how(), ev, others, route)
	if g.is_empty():
		on_log.call("Tally looks about for somewhere to settle, and finds nothing free.")
		return
	var at: Vector2i = g["at"]
	var how := str(ev.get("how", "sit"))
	var name := Poses.rest_place(there, at.x, at.y)
	if at == cell() and lv == level():
		path = []
		plan = []
		set_doing("go", str(ev.get("why", "")), now, {"name": name, "firm_until": now + firm if firm > 0 else 0.0})
		goal = {"at": at, "name": name, "room": "", "dwell": [60, 120], "level": lv}
		want_pose = g["how"]
		_take_wanted_pose()
		return
	if send(at, name, str(Poses.room_at(there, at.x, at.y).get("id", "")), str(ev.get("why", "")), firm, now, false, lv):
		want_pose = g["how"]
		doing["settling"] = not (ev.get("at") is Array)  # to the nearest seat: no arrival check-in when there
		if not path.is_empty():
			on_log.call("Tally goes %s, %s." % ["to lie down" if how == "lie" else "to the treadmill" if how == "walk" else "to sit", name])


func _follow_step() -> void:
	if busy:
		return
	if same_level() and maxi(absi(player["x"] - tally["x"]), absi(player["y"] - tally["y"])) <= 2:
		return
	var lv := int(player.get("level", 0))
	var goals := []
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var c := Vector2i(player["x"] + dx, player["y"] + dy)
			if (dx != 0 or dy != 0) and Walking.walkable(floors.get(lv, world), c.x, c.y, [Vector2i(player["x"], player["y"])]):
				goals.append(c)
	var p = route(goals, lv)
	if p != null and not p.is_empty():
		_step(p[0])


## Send Tally to a place: from a reply, a check-in, or the next stop of a plan.
func send(at: Vector2i, name: String, room: String, why: String, firm_ms: float, now: float, keep_plan: bool = false, lv: int = -999) -> bool:
	if not keep_plan:
		plan = []
	if lv == -999:
		lv = level()
	var p = route([at], lv)
	if p == null:
		on_log.call("Tally can't find a way %s." % name)
		return false
	set_doing("go", why, now, {"name": name, "firm_until": now + firm_ms if firm_ms > 0 else 0.0})
	goal = {"at": at, "name": name, "room": room, "dwell": [60, 120], "level": lv}
	path = p
	arrived_at = 0.0 if not p.is_empty() else now
	return true


## The owner rang the bell (main.js ringBell): Tally comes to a free cell beside them, from any floor,
## and stays a while before a check-in may send them elsewhere. `same_room`: whether the owner can see
## Tally set off. Returns the log line.
func answer_bell(now: float, same_room: bool) -> String:
	var lv := int(player.get("level", 0))
	var at := Vector2i(int(player["x"]), int(player["y"]))
	var there: Dictionary = floors.get(lv, world)
	if same_level() and maxi(absi(cell().x - at.x), absi(cell().y - at.y)) <= 1:
		return "Tally is right beside you."
	var goals := []
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var c: Vector2i = at + d
		if Walking.walkable(there, c.x, c.y) and not Floors.is_stair(world, c, lv):  # not on the stairs: Tally would take them
			goals.append(c)
	var p = route(goals, lv)
	if goals.is_empty() or p == null:
		return "Nothing answers. Tally can't find a way to you."
	var near: Vector2i = p.back() if level() == lv and not p.is_empty() else goals[0]
	want_pose = ""
	send(near, "near OWNER, who rang the bell", "", "OWNER rang the bell for you", BELL_FIRM_MS, now, false, lv)
	return "Tally looks up and comes over." if same_room else "Somewhere in the vault, Tally looks up and starts walking."


## What Tally said they would do, from the game tools in a reply (an "intent" event).
func apply_intent(ev: Dictionary, now: float) -> void:
	var firm := float(ev.get("minutes", 0)) * 60000.0
	match str(ev.get("kind", "")):
		"go":
			if ev.get("at") is Array:
				want_pose = ""
				set_pose("")  # a new order ends a settle, even when the place is here
				if send(_vec(ev["at"]), str(ev.get("name", "")), str(ev.get("room", "")), str(ev.get("why", "")), firm, now, false, level_of(ev)) and not path.is_empty():
					on_log.call(("Tally will set off for %s once you finish talking." if talking else "Tally sets off, %s.") % ev.get("name", ""))
		"settle":
			settle(ev, firm, now)
		"stay":
			path = []
			plan = []
			set_doing("stay", str(ev.get("why", "")), now, {"firm_until": now + firm if firm > 0 else 0.0})
		"follow":
			path = []
			plan = []
			want_pose = ""
			set_pose("")  # walking with the owner ends a settle, even when they are already beside them
			set_doing("follow", str(ev.get("why", "")), now, {"firm_until": now + firm if firm > 0 else 0.0})
			on_log.call("Tally falls in beside you.")
		"free":
			plan = []
			set_doing("round", "free to choose again; you will decide where to go in a moment" if ticks_on() else DEFAULT_ROUND, now)
			wait_until = now + 20000


## The body of a check-in (/api/tick): where everyone is and what Tally is doing.
func tick_request(now: float, recent: String, recent_reply: String, cat_snapshot = null) -> Dictionary:
	return {"tally": {"x": tally["x"], "y": tally["y"], "level": level()}, "player": {"x": player["x"], "y": player["y"], "level": int(player.get("level", 0))},
			"here_minutes": (now - arrived_at) / 60000.0 if arrived_at > 0 else 0.0,
			"doing": doing_text(), "why": doing["why"], "recent": recent, "recent_reply": recent_reply, "cat": cat_snapshot}


## The request for an arrival check-in: a normal one, plus where Tally arrived and which step of the
## chain this is (tick.py: Tally looks around, then goes on, settles, places or clears a piece, or stops).
func arrival_request(now: float, recent: String, recent_reply: String, cat_snapshot, step: int, cap: int) -> Dictionary:
	var req := tick_request(now, recent, recent_reply, cat_snapshot)
	req["arrived"] = arrival_due.duplicate()
	req["chain"] = step
	req["chain_max"] = cap
	return req


## Whether a check-in may be asked now (main.js tallyChooses).
func may_check_in(now: float) -> bool:
	if busy or talking:
		return false
	if doing["kind"] != "follow" and not path.is_empty():
		return false
	return not doing["firm_until"] > now


## A check-in's answer: go somewhere, stay, or a small plan.
func apply_tick(res: Dictionary, now: float) -> void:
	if res.get("say", "") != "":
		on_log.call("Tally: %s" % res["say"])
	var new_plan: Array = res.get("plan", []) if res.get("plan") is Array else []
	var rest := str(res.get("rest", "")) if res.get("rest") is String else ""
	if rest != "" and (res.get("go") == "stay" or not (res.get("at") is Array)):
		if pose_how() == rest:  # already sitting (lying, walking in place): a check-in keeps it, not another seat
			set_doing("stay", str(res.get("why", "settled")), now)
			plan = new_plan
			return
		settle({"how": rest, "why": res.get("why", "settling in")}, 0, now)
		plan = new_plan
		return
	if res.get("go") == "stay" or not (res.get("at") is Array):
		if doing["kind"] == "round":
			set_doing("stay", str(res.get("why", "chose to stay a while")), now)
		else:
			doing["soft_until"] = now + SOFT_HOLD_MS
			if str(res.get("why", "")) != "":
				doing["why"] = str(res["why"])
		plan = new_plan
		if not plan.is_empty():
			wait_until = now + rng.randf_range(60, 120) * 1000.0
		return
	var at := _vec(res["at"])
	if at == cell() and level_of(res) == level():
		set_doing("go", str(res.get("why", "")), now, {"name": str(res.get("name", ""))})
		plan = new_plan
		return
	if rest != "":
		settle({"how": rest, "why": res.get("why", ""), "at": res["at"], "level": res.get("level", 0), "name": res.get("name", ""), "room": res.get("room", "")}, 0, now)
		plan = new_plan
		return
	if send(at, str(res.get("name", "")), str(res.get("room", "")), str(res.get("why", "")), 0, now, false, level_of(res)) and str(res.get("say", "")) == "":
		on_log.call("Tally sets off, %s." % res.get("name", ""))
	plan = new_plan


func doing_text() -> String:
	var posed := Poses.pose_text(here_w(), tally)
	match doing["kind"]:
		"go":
			if not path.is_empty():
				return "on your way %s" % doing.get("name", "")
			return posed if posed != "" else "where you went, %s" % doing.get("name", "")
		"stay":
			return "%s, as you chose" % posed if posed != "" else "staying where you are"
		"follow":
			return "walking with OWNER"
	return "on the round"


## What the game saves for Tally (/api/tally), as main.js tallySnapshot (wall-clock seconds for firm).
func snapshot(now: float, unix_now: float) -> Dictionary:
	var firm_left: float = doing["firm_until"] - now
	return {"x": tally["x"], "y": tally["y"], "level": level(), "pose": pose_how() if pose_how() != "" else null,
			"doing": {"kind": doing["kind"], "why": doing["why"], "name": doing.get("name", ""),
				"firm_until": unix_now + firm_left / 1000.0 if firm_left > 0 else 0},
			"goal": {"at": [goal["at"].x, goal["at"].y], "level": level_of(goal), "name": goal.get("name", ""), "room": goal.get("room", "")} if doing["kind"] == "go" and not goal.is_empty() else null,
			"plan": plan.map(func(p): return {"at": [_vec(p["at"]).x, _vec(p["at"]).y], "level": level_of(p), "name": p.get("name", ""), "room": p.get("room", ""), "why": p.get("why", "")})}


## Put Tally's choice back from a save (main.js restoreTally; the cell is placed by WorldView).
func restore(saved: Dictionary, now: float, unix_now: float) -> void:
	var d: Dictionary = saved.get("doing", {}) if saved.get("doing") is Dictionary else {}
	var firm_left := (float(d.get("firm_until", 0)) - unix_now) * 1000.0
	var kind := str(d.get("kind", "round"))
	if kind != "" and kind != "round" and kind != "follow":
		set_doing(kind, str(d.get("why", "")), now, {"name": str(d.get("name", "")), "firm_until": now + firm_left if firm_left > 0 else 0.0})
	else:
		set_doing("round", "you stayed where you were when the game last closed; you have not chosen anywhere new yet" if ticks_on() else DEFAULT_ROUND, now)
	var g = saved.get("goal")
	if g is Dictionary and g.get("at") is Array:
		goal = {"at": _vec(g["at"]), "name": str(g.get("name", "")), "room": str(g.get("room", "")), "dwell": [60, 120], "level": level_of(g)}
		if kind == "go" and (goal["at"] != cell() or level_of(goal) != level()):
			var p = route([goal["at"]], level_of(goal))
			if p != null:
				path = p
	plan = saved.get("plan", []) if saved.get("plan") is Array else []
	var how := str(saved.get("pose", "")) if saved.get("pose") is String else ""
	if how != "" and path.is_empty() and Poses.can_pose(here_w(), tally["x"], tally["y"], how):
		set_pose(how)


static func _vec(a) -> Vector2i:
	return a if a is Vector2i else Vector2i(int(a[0]), int(a[1]))
