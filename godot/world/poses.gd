extends RefCounted
## Sitting, lying and walking in place: a port of "furniture and resting" in the old browser client's main.js. A piece of furniture says what can be done on it (tiles.json "use": poses sit, lie or walk,
## and the height of its surface). Plain floor takes sit and lie too. A figure's pose is {} when
## standing, else {how, h, floor}; any step clears it. Only the ground floor so far (no levels yet).

const Walking := preload("res://world/walking.gd")

const FLOOR_REST := ["floor", "floor_glint", "mat", "compass_rose", "papers", "rug_round", "rug_area", "rug_runner", "rug_runner_y"]
const POSE_WORD := {"sit": "sitting", "lie": "lying", "walk": "walking in place"}


static func tile_id(w: Dictionary, x: int, y: int) -> String:
	var map: Array = w.get("map", [])
	if y < 0 or y >= map.size() or x < 0 or x >= String(map[y]).length():
		return ""
	return str(w.get("legend", {}).get(String(map[y])[x], ""))


static func can_pose(w: Dictionary, x: int, y: int, how: String) -> bool:
	var def := Walking.tile_at(w, x, y)
	if def.is_empty():
		return false
	if def.get("use") is Dictionary:
		return how in def["use"].get("poses", [])
	return how != "walk" and tile_id(w, x, y) in FLOOR_REST


static func pose_on(w: Dictionary, x: int, y: int, how: String) -> Dictionary:
	var use = Walking.tile_at(w, x, y).get("use")
	return {"how": how, "h": float(use.get("h", 0)) if use is Dictionary else 0.0, "floor": not use is Dictionary}


static func room_at(w: Dictionary, x: int, y: int) -> Dictionary:
	for r in w.get("rooms", []):
		var rect: Array = r.get("rect", [0, 0, 0, 0])
		if x >= rect[0] and x < rect[0] + rect[2] and y >= rect[1] and y < rect[1] + rect[3]:
			return r
	return {}


## "by the pool", "on a couch in the Hearth", "on the floor in the Scriptorium" (main.js restPlace).
static func rest_place(w: Dictionary, x: int, y: int) -> String:
	var spot := {}
	for s in w.get("spots", []):
		if s.get("at") is Array and int(s["at"][0]) == x and int(s["at"][1]) == y and int(s.get("level", 0)) == 0:
			spot = s
			break
	var room: String = room_at(w, x, y).get("name", "the vault")
	var def := Walking.tile_at(w, x, y)
	if def.get("use") is Dictionary:
		return str(spot["name"]) if not spot.is_empty() else "on a %s in %s" % [def.get("name", "seat"), room]
	return "on the floor %s" % (str(spot["name"]) if not spot.is_empty() else "in %s" % room)


## "sitting on a couch in the Hearth", or "" when standing.
static func pose_text(w: Dictionary, e: Dictionary) -> String:
	var pose = e.get("pose")
	if not pose is Dictionary or pose.is_empty():
		return ""
	return "%s %s" % [POSE_WORD.get(pose["how"], pose["how"]), rest_place(w, int(e["x"]), int(e["y"]))]


## Cells where `how` fits: furniture of a kind (`item`, a tile id prefix), "floor" for bare floor, or
## any furniture when `item` is "".
static func rest_tiles(w: Dictionary, how: String, item: String = "") -> Array:
	var out := []
	var map: Array = w.get("map", [])
	for y in map.size():
		for x in String(map[y]).length():
			if not can_pose(w, x, y, how):
				continue
			var furniture: bool = Walking.tile_at(w, x, y).get("use") is Dictionary
			var id := tile_id(w, x, y)
			if (not furniture) if item == "floor" else (id.begins_with(item) if item != "" else furniture):
				out.append(Vector2i(x, y))
	return out


## Where a "settle" takes Tally (main.js settleHere): {at: cell, how: the pose to take there}, or {}
## when nothing is free. `others` are cells someone else holds; `route` gives a path to the nearest of
## some cells (or null). `pose` is the pose Tally has now, "" when standing.
##
## Settling with no place while already in that pose looks for another spot: Tally asked to settle, so
## staying put on the same seat would read as "nothing happened" (Tally's wishlist, 2026-11-30).
static func settle_goal(w: Dictionary, from: Vector2i, pose: String, ev: Dictionary, others: Array, route: Callable) -> Dictionary:
	var how := str(ev.get("how", "sit"))
	if how == "":
		how = "sit"
	var item := str(ev.get("item", ""))
	var free := rest_tiles(w, how, item).filter(func(c): return c not in others)
	var goal = null
	if ev.get("at") is Array:
		var at := Vector2i(int(ev["at"][0]), int(ev["at"][1]))
		var near := free.filter(func(c): return maxi(absi(c.x - at.x), absi(c.y - at.y)) <= 2)
		near.sort_custom(func(a, b): return Vector2(a - at).length() < Vector2(b - at).length())
		var there = at
		if at in others:
			there = null
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				var c: Vector2i = at + d
				if can_pose(w, c.x, c.y, how) and Walking.walkable(w, c.x, c.y, others):
					there = c
					break
		if not near.is_empty():
			goal = near[0]
		elif there != null and can_pose(w, there.x, there.y, how) and item != "floor":
			goal = there
		elif how != "walk":
			goal = there
	elif item == "floor" or (item == "" and rest_tiles(w, how).is_empty()):
		goal = from
	else:
		if pose == how and from in free and free.size() > 1:
			free.erase(from)  # already settled here: somewhere else
		var path = route.call(free)
		goal = null if path == null else (path[path.size() - 1] if not path.is_empty() else from)
	if goal == null:
		return {}
	var take := how if can_pose(w, goal.x, goal.y, how) else ("" if how == "walk" else "sit")
	return {"at": goal, "how": take}
