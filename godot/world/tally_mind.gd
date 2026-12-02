extends RefCounted
## Tally's own movement: a port of "Tally moves" in web/js/main.js (keep them in step). Tally always has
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
## arrival; any step clears it. Not yet: stairs and other levels.

const Walking := preload("res://world/walking.gd")
const Poses := preload("res://world/poses.gd")

const STEP_MS := 380  # one of Tally's steps (TALLY_STEP_MS)
const NOTICE_RANGE := 3  # the owner this close: Tally waits rather than walks off
const SOFT_HOLD_MS := 20 * 60 * 1000  # a choice lapses after this if no check-in renews it
const DEFAULT_ROUND := "the game's default round (ticks are off, so this route is not your choice)"

var world := {}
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
	world = w
	tally = t
	player = p
	rng.seed = seed_value if seed_value != 0 else Time.get_ticks_usec()


func ticks_on() -> bool:
	return float(world.get("status", {}).get("tick_minutes", 0)) > 0


func set_doing(kind: String, why: String, now: float, extra: Dictionary = {}) -> void:
	doing = {"kind": kind, "why": why, "since": now, "soft_until": now + SOFT_HOLD_MS, "firm_until": 0.0, "name": ""}
	doing.merge(extra, true)


func cell() -> Vector2i:
	return Vector2i(tally["x"], tally["y"])


func free_cell(c: Vector2i) -> bool:
	return Walking.walkable(world, c.x, c.y, [Vector2i(player["x"], player["y"])])


func route(goals: Array):
	return Walking.bfs(cell(), goals, free_cell)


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
	var close: bool = maxi(absi(player["x"] - tally["x"]), absi(player["y"] - tally["y"])) <= NOTICE_RANGE
	if doing["kind"] == "go" and not path.is_empty() and not busy:
		return false  # a trip Tally chose goes ahead even with the owner close
	return busy or talking or close


## One of Tally's moments (every STEP_MS).
func tick(now: float) -> void:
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
			path = (route([goal["at"]]) if doing["kind"] == "go" else []) if not goal.is_empty() else []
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
			if doing["kind"] == "go" and plan.is_empty():
				arrival_due = {"name": str(goal.get("name", "")), "at": [tally["x"], tally["y"]]}
		return
	if not plan.is_empty() and now >= wait_until and not doing["firm_until"] > now:
		var nxt: Dictionary = plan.pop_front()
		if send(_vec(nxt["at"]), str(nxt.get("name", "")), str(nxt.get("room", "")), str(nxt.get("why", "the next stop on the round you planned")), 0, now, true) and not path.is_empty():
			on_log.call("Tally moves on, %s." % nxt.get("name", ""))
		return
	var posts: Array = world.get("tally_posts", [])
	if is_held or ticks_on() or posts.is_empty() or now < wait_until:
		return
	var choices := posts.filter(func(p): return p != post)
	var g: Dictionary = posts[0] if rng.randf() < 0.4 and post != posts[0] else choices[rng.randi() % choices.size()]
	var p = route([_vec(g["at"])])
	if p == null:
		wait_until = now + 5000
		return
	goal = g.duplicate()
	goal["at"] = _vec(g["at"])
	path = p
	doing["why"] = DEFAULT_ROUND


func _step(c: Vector2i) -> void:
	tally["x"] = c.x
	tally["y"] = c.y
	tally["pose"] = {}  # a step clears a pose


## The pose Tally has now ("" when standing).
func pose_how() -> String:
	var p = tally.get("pose")
	return str(p["how"]) if p is Dictionary and not p.is_empty() else ""


func set_pose(how: String) -> void:
	tally["pose"] = Poses.pose_on(world, tally["x"], tally["y"], how) if how != "" else {}


func _take_wanted_pose() -> void:
	if want_pose != "" and Poses.can_pose(world, tally["x"], tally["y"], want_pose):
		set_pose(want_pose)
	want_pose = ""


## Tally sits, lies or walks in place (main.js settleTally): at a named place, on the nearest piece
## that suits, or on the floor where they stand.
func settle(ev: Dictionary, firm: float, now: float) -> void:
	if int(ev.get("level", 0)) != 0:
		on_log.call("Tally can't reach %s from here yet." % ev.get("name", "that place"))
		return
	var g := Poses.settle_goal(world, cell(), pose_how(), ev, [Vector2i(player["x"], player["y"])], route)
	if g.is_empty():
		on_log.call("Tally looks about for somewhere to settle, and finds nothing free.")
		return
	var at: Vector2i = g["at"]
	var how := str(ev.get("how", "sit"))
	var name := Poses.rest_place(world, at.x, at.y)
	if at == cell():
		path = []
		plan = []
		set_doing("go", str(ev.get("why", "")), now, {"name": name, "firm_until": now + firm if firm > 0 else 0.0})
		goal = {"at": at, "name": name, "room": "", "dwell": [60, 120]}
		want_pose = g["how"]
		_take_wanted_pose()
		return
	if send(at, name, str(Poses.room_at(world, at.x, at.y).get("id", "")), str(ev.get("why", "")), firm, now):
		want_pose = g["how"]
		if not path.is_empty():
			on_log.call("Tally goes %s, %s." % ["to lie down" if how == "lie" else "to the treadmill" if how == "walk" else "to sit", name])


func _follow_step() -> void:
	if busy:
		return
	if maxi(absi(player["x"] - tally["x"]), absi(player["y"] - tally["y"])) <= 2:
		return
	var goals := []
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var c := Vector2i(player["x"] + dx, player["y"] + dy)
			if (dx != 0 or dy != 0) and free_cell(c):
				goals.append(c)
	var p = route(goals)
	if p != null and not p.is_empty():
		_step(p[0])


## Send Tally to a place: from a reply, a check-in, or the next stop of a plan.
func send(at: Vector2i, name: String, room: String, why: String, firm_ms: float, now: float, keep_plan: bool = false) -> bool:
	if not keep_plan:
		plan = []
	var p = route([at])
	if p == null:
		on_log.call("Tally can't find a way %s." % name)
		return false
	set_doing("go", why, now, {"name": name, "firm_until": now + firm_ms if firm_ms > 0 else 0.0})
	goal = {"at": at, "name": name, "room": room, "dwell": [60, 120]}
	path = p
	arrived_at = 0.0 if not p.is_empty() else now
	return true


## What Tally said they would do, from the game tools in a reply (an "intent" event).
func apply_intent(ev: Dictionary, now: float) -> void:
	var firm := float(ev.get("minutes", 0)) * 60000.0
	match str(ev.get("kind", "")):
		"go":
			if ev.get("at") is Array:
				want_pose = ""
				if send(_vec(ev["at"]), str(ev.get("name", "")), str(ev.get("room", "")), str(ev.get("why", "")), firm, now) and not path.is_empty():
					on_log.call("Tally sets off, %s." % ev.get("name", ""))
		"settle":
			settle(ev, firm, now)
		"stay":
			path = []
			plan = []
			set_doing("stay", str(ev.get("why", "")), now, {"firm_until": now + firm if firm > 0 else 0.0})
		"follow":
			path = []
			plan = []
			set_doing("follow", str(ev.get("why", "")), now, {"firm_until": now + firm if firm > 0 else 0.0})
			on_log.call("Tally falls in beside you.")
		"free":
			plan = []
			set_doing("round", "free to choose again; you will decide where to go in a moment" if ticks_on() else DEFAULT_ROUND, now)
			wait_until = now + 20000


## The body of a check-in (/api/tick): where everyone is and what Tally is doing.
func tick_request(now: float, recent: String, recent_reply: String, cat_snapshot = null) -> Dictionary:
	return {"tally": {"x": tally["x"], "y": tally["y"], "level": 0}, "player": {"x": player["x"], "y": player["y"], "level": 0},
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
	if at == cell():
		set_doing("go", str(res.get("why", "")), now, {"name": str(res.get("name", ""))})
		plan = new_plan
		return
	if rest != "":
		settle({"how": rest, "why": res.get("why", ""), "at": res["at"], "level": res.get("level", 0), "name": res.get("name", ""), "room": res.get("room", "")}, 0, now)
		plan = new_plan
		return
	if send(at, str(res.get("name", "")), str(res.get("room", "")), str(res.get("why", "")), 0, now) and str(res.get("say", "")) == "":
		on_log.call("Tally sets off, %s." % res.get("name", ""))
	plan = new_plan


func doing_text() -> String:
	var posed := Poses.pose_text(world, tally)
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
	return {"x": tally["x"], "y": tally["y"], "level": 0, "pose": pose_how() if pose_how() != "" else null,
			"doing": {"kind": doing["kind"], "why": doing["why"], "name": doing.get("name", ""),
				"firm_until": unix_now + firm_left / 1000.0 if firm_left > 0 else 0},
			"goal": {"at": [goal["at"].x, goal["at"].y], "level": 0, "name": goal.get("name", ""), "room": goal.get("room", "")} if doing["kind"] == "go" and not goal.is_empty() else null,
			"plan": plan.map(func(p): return {"at": [_vec(p["at"]).x, _vec(p["at"]).y], "level": 0, "name": p.get("name", ""), "room": p.get("room", ""), "why": p.get("why", "")})}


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
		goal = {"at": _vec(g["at"]), "name": str(g.get("name", "")), "room": str(g.get("room", "")), "dwell": [60, 120]}
		if kind == "go" and goal["at"] != cell():
			var p = route([goal["at"]])
			if p != null:
				path = p
	plan = saved.get("plan", []) if saved.get("plan") is Array else []
	var how := str(saved.get("pose", "")) if saved.get("pose") is String else ""
	if how != "" and path.is_empty() and Poses.can_pose(world, tally["x"], tally["y"], how):
		set_pose(how)


static func _vec(a) -> Vector2i:
	return a if a is Vector2i else Vector2i(int(a[0]), int(a[1]))
