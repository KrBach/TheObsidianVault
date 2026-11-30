extends RefCounted
## Walking on the map: a port of the owner's movement in web/js/main.js (keep them in step). Straight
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
static func ease(value: float, target: float, rate: float, delta: float) -> float:
	return target + (value - target) * pow(1.0 - rate, delta * 60.0)
