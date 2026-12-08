extends RefCounted
## Walking on the map: a port of the owner's movement in the old browser client's main.js. Straight
## grid steps; a cell is walkable when its tile is not solid and nobody stands on it.

## Keys to grid steps, as KEYS in main.js (arrows, WASD, vi keys; the diagonals on the number pad's
## Home/PgUp/End/PgDn).
const KEYS := {
	KEY_UP: Vector2i(0, -1), KEY_DOWN: Vector2i(0, 1), KEY_LEFT: Vector2i(-1, 0), KEY_RIGHT: Vector2i(1, 0),
	KEY_W: Vector2i(0, -1), KEY_S: Vector2i(0, 1), KEY_A: Vector2i(-1, 0), KEY_D: Vector2i(1, 0),
	KEY_K: Vector2i(0, -1), KEY_J: Vector2i(0, 1), KEY_H: Vector2i(-1, 0), KEY_L: Vector2i(1, 0),
	KEY_HOME: Vector2i(-1, -1), KEY_PAGEUP: Vector2i(1, -1), KEY_END: Vector2i(-1, 1), KEY_PAGEDOWN: Vector2i(1, 1),
}
const STEPS4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## The tile definition at (x, y), or {} outside the map or on an unknown glyph.
static func tile_at(world: Dictionary, x: int, y: int) -> Dictionary:
	var map: Array = world.get("map", [])
	if y < 0 or y >= map.size() or x < 0 or x >= String(map[y]).length():
		return {}
	var id = world.get("legend", {}).get(String(map[y])[x], "")
	return world.get("tiles", {}).get(id, {})


## Not solid, on the map, and not where one of `others` (cells) stands.
static func walkable(world: Dictionary, x: int, y: int, others: Array = []) -> bool:
	var t := tile_at(world, x, y)
	return not t.is_empty() and not t.get("solid", false) and Vector2i(x, y) not in others


## The shortest path of straight steps from `start` to any of `goals`, stepping only where
## passable(cell) holds: the cells after start, [] when already there, null when there is no way.
static func bfs(start: Vector2i, goals: Array, passable: Callable):
	if start in goals:
		return []
	var prev := {start: start}
	var queue := [start]
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		for d in STEPS4:
			var n: Vector2i = c + d
			if prev.has(n) or not passable.call(n):
				continue
			prev[n] = c
			if n in goals:
				var path := []
				var at := n
				while at != start:
					path.push_front(at)
					at = prev[at]
				return path
			queue.append(n)
	return null


## Eases `value` toward `target` as the browser's per-frame `v += (target - v) * rate`, at 60 frames
## a second, whatever the frame rate.
## A figure glides from where it is drawn (rx, ry) towards its cell at a steady pace: one cell in
## `pace_ms`, the time between its steps, so a walk reads as one movement, not a hop and a wait
## (Tally's 8 Dec item 15). More than SNAP cells away it is put there at once (a teleport, a reload).
const SNAP := 2.5


static func glide(e: Dictionary, pace_ms: float, delta: float) -> void:
	var at := Vector2(float(e["rx"]), float(e["ry"]))
	var to := Vector2(float(e["x"]), float(e["y"]))
	if at != to and at.distance_to(to) <= SNAP:
		e["facing"] = facing(to - at)  # turned towards the step, and kept when it stops
	if at.distance_to(to) > SNAP:
		at = to
	else:
		at = at.move_toward(to, delta * 1000.0 / maxf(pace_ms, 1.0))
	e["walked"] = float(e.get("walked", 0.0)) + Vector2(float(e["rx"]), float(e["ry"])).distance_to(at)  # cells, for walk frames
	e["rx"] = at.x
	e["ry"] = at.y
	e["moving"] = at != to


## The screen direction a step on the grid goes, as a character's facing (docs/tile-spec.md,
## "Characters"): +x is south-east on screen, +y south-west, both together straight south.
const FACINGS := {
	Vector2i(1, 0): "south-east", Vector2i(0, 1): "south-west", Vector2i(-1, 0): "north-west", Vector2i(0, -1): "north-east",
	Vector2i(1, 1): "south", Vector2i(-1, -1): "north", Vector2i(1, -1): "east", Vector2i(-1, 1): "west",
}


static func facing(d: Vector2) -> String:
	var n := d.normalized()  # by direction only: the last bit of a glide turns the same way as the first
	return FACINGS.get(Vector2i(roundi(n.x * 1.4), roundi(n.y * 1.4)), "south")


static func ease(value: float, target: float, rate: float, delta: float) -> float:
	return target + (value - target) * pow(1.0 - rate, delta * 60.0)
