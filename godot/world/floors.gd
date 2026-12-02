extends RefCounted
## The vault's floors: a port of the old browser client's levels.js and of showLevel/setFloors in the old browser client's main.js. Levels are separate maps: the top-level map of /api/world is the ground floor (level
## 0); each entry in world.levels is a floor of its own with its map, rooms and lighting, sharing the
## legend and tiles. world.stairs lists the flights: {at: [x, y], level, to: [x, y], to_level}.
## Stepping onto `at` on `level` lands you on `to` on `to_level`; every flight has a way back.
##
## A floor here is a world dictionary like the ground floor's (a shallow copy with that level's map,
## rooms and lighting), so everything that reads world.map (walking, poses, walls, lighting) works on
## it unchanged.

const GROUND := 0
## Keys of /api/world that name cells of the ground floor (shelf labels, the graph room's notes,
## Tally's round, Brass's stations): another floor has none of them.
const GROUND_ONLY := ["shelves", "vault_shelves", "graph", "tally_posts", "brass"]


## Every floor: level -> its world. The ground floor is the world itself.
static func all(world: Dictionary) -> Dictionary:
	var ground := int(world.get("level", GROUND))
	var out := {ground: world}
	for lv in world.get("levels", []):
		if not (lv is Dictionary) or not lv.has("map"):
			continue
		var n := int(lv.get("level", GROUND))
		if out.has(n):
			continue
		var f := world.duplicate()
		f["map"] = shell(lv["map"], world.get("legend", {}))
		f["rooms"] = lv.get("rooms", [])
		# the ground floor's lighting (presets, default) with this floor's rooms on top
		var lit: Dictionary = world.get("lighting", {}).duplicate(true)
		var own: Dictionary = lv.get("lighting", {}) if lv.get("lighting") is Dictionary else {}
		for k in own:
			if k == "rooms" and lit.get("rooms") is Dictionary:
				lit["rooms"].merge(own["rooms"], true)
			else:
				lit[k] = own[k]
		f["lighting"] = lit
		f["level"] = n
		f["name"] = str(lv.get("name", "level %d" % n))
		f["spots"] = world.get("spots", []).filter(func(s): return s is Dictionary and int(s.get("level", ground)) == n)
		for key in GROUND_ONLY:  # what belongs to the ground floor's own cells
			f.erase(key)
		out[n] = f
	return out


## The map with only the walls that touch floor: a wall (or window) cell whose eight neighbours are all
## wall, window or off the map becomes empty (" ", drawn as the dark around the vault). A round room
## then reads as a thin shell instead of a block of wall (Tally's request, 2 Dec). Nothing can reach
## those cells: every cell next to floor, diagonals too, stays wall.
static func shell(map: Array, legend: Dictionary) -> Array:
	var walls := ["wall", "window"]
	var solid := func(x: int, y: int) -> bool:
		if y < 0 or y >= map.size() or x < 0 or x >= String(map[y]).length():
			return true
		return legend.get(String(map[y])[x], "") in walls
	var out := []
	for y in map.size():
		var row := String(map[y])
		for x in row.length():
			if not solid.call(x, y):
				continue
			var inner := true
			for d in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]:
				if not solid.call(x + d.x, y + d.y):
					inner = false
					break
			if inner:
				row[x] = " "
		out.append(row)
	return out


## The name of a level as Tally reads it: "the ground floor", "The Cellar".
static func name_of(world: Dictionary, n: int) -> String:
	if n == int(world.get("level", GROUND)):
		return "the ground floor"
	for lv in world.get("levels", []):
		if lv is Dictionary and int(lv.get("level", GROUND)) == n:
			return str(lv.get("name", "level %d" % n))
	return "level %d" % n


## The flight that starts at (x, y) on `level`, or {}.
static func stair_at(world: Dictionary, x: int, y: int, level: int) -> Dictionary:
	for s in world.get("stairs", []):
		if s is Dictionary and int(s.get("level", GROUND)) == level and int(s["at"][0]) == x and int(s["at"][1]) == y:
			return s
	return {}


## Whether a cell on `level` starts a flight.
static func is_stair(world: Dictionary, c: Vector2i, level: int) -> bool:
	return not stair_at(world, c.x, c.y, level).is_empty()


## The flights on level `from` that begin a shortest way (fewest flights) to level `to`: from the
## cellar to an upper floor that is the flight up to the ground floor. [] when `to` is `from` or there
## is no way.
static func flights_toward(world: Dictionary, from: int, to: int) -> Array:
	if from == to:
		return []
	var stairs: Array = world.get("stairs", []).filter(func(s): return s is Dictionary)
	# breadth first over levels, remembering for each level reached which first flights lead there
	var first := {from: []}
	var frontier := [from]
	while not frontier.is_empty():
		var next := []
		var found := {}
		for lv in frontier:
			for s in stairs:
				if int(s.get("level", GROUND)) != lv:
					continue
				var dest := int(s.get("to_level", GROUND))
				if first.has(dest) and not found.has(dest):
					continue
				var via: Array = [s] if lv == from else first[lv]
				if not found.has(dest):
					found[dest] = []
					next.append(dest)
				for f in via:
					if f not in found[dest]:
						found[dest].append(f)
		for dest in found:
			first[dest] = found[dest]
		if first.has(to):
			return first[to]
		frontier = next
	return []


## Take a flight: the figure lands on the other level, standing (a step clears a pose). rx/ry jump too,
## so nobody is seen sliding across the map between levels. Returns "up" or "down".
static func land(e: Dictionary, flight: Dictionary) -> String:
	e["x"] = int(flight["to"][0])
	e["y"] = int(flight["to"][1])
	e["rx"] = float(e["x"])
	e["ry"] = float(e["y"])
	e["level"] = int(flight.get("to_level", GROUND))
	e["pose"] = {}
	return "up" if e["level"] > int(flight.get("level", GROUND)) else "down"


## How far apart two levels are, as words for the one at `b` seen from `a`: "upstairs", "downstairs",
## "two floors up".
static func apart_word(a: int, b: int) -> String:
	var d := b - a
	if d == 1:
		return "upstairs"
	if d == -1:
		return "downstairs"
	return "%d floors %s" % [absi(d), "up" if d > 0 else "down"]
