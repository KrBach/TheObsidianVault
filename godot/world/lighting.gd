extends RefCounted
## The vault's light, cell by cell: a port of the light in web/js/palette.js and web/js/iso.js (keep
## them in step). A cell's light is its room's base light (level, warmth, whiteness) plus every light
## source in reach: tiles whose iso block has a `light` (braziers, candles, the fireplace, the pool…)
## and moving lights such as the owner's lantern. Sprites take it brighter (SPRITE_GAIN) up to a cap.

const Palette := preload("res://world/palette.gd")

const AMBIENT := Vector3(0.17, 0.14, 0.3)  # cool, dark: a room's light comes from its level and flames
const AMBIENT_WARM := Vector3(0.34, 0.19, 0.08)
const AMBIENT_WHITE := Vector3(0.3, 0.3, 0.3)
const CREATURE_MIN := Vector3(0.5, 0.46, 0.52)  # characters stay readable in the dimmest room
const SPRITE_GAIN := 1.6
const SPRITE_CAP := 1.15
const STEPS := 16.0


## A room's light row with its preset filled in ({"preset": "gloom"}); keys the row sets itself win.
static func room_light(row, presets: Dictionary) -> Dictionary:
	var out := {"level": 1.0, "warm": 0.0, "white": 0.0}
	if row is Dictionary:
		var preset = presets.get(row.get("preset", ""), {})
		for k in out:
			if preset is Dictionary and preset.has(k):
				out[k] = float(preset[k])
			if row.has(k):
				out[k] = float(row[k])
	return out


## The base light for a room's {level, warm, white}: AMBIENT toward AMBIENT_WHITE by white, toward
## AMBIENT_WARM by warm, scaled by level.
static func base_light(r: Dictionary) -> Vector3:
	var white: float = r["white"]
	var warm: float = r["warm"]
	var level: float = r["level"]
	var hue: Vector3 = AMBIENT * (1.0 - white) + AMBIENT_WHITE * white
	return (hue * (1.0 - warm) + AMBIENT_WARM * warm) * level


## Base light per cell: the first room whose rect holds the cell, else the default.
static func ambient_grid(world: Dictionary) -> Array:
	var lighting: Dictionary = world.get("lighting", {})
	var levels: Dictionary = lighting.get("rooms", {})
	var def = lighting.get("default", {"level": 1, "warm": 0})
	var presets: Dictionary = lighting.get("presets", {})
	var rooms: Array = world.get("rooms", [])
	var grid := []
	for y in world["map"].size():
		var row := []
		for x in String(world["map"][y]).length():
			var found = null
			for q in rooms:
				var r: Array = q["rect"]
				if x >= r[0] and x < r[0] + r[2] and y >= r[1] and y < r[1] + r[3]:
					found = q
					break
			row.append(base_light(room_light(levels.get(found["id"], def) if found else def, presets)))
		grid.append(row)
	return grid


## The fixed light sources: every cell whose tile has an iso `light`.
static func find_lights(world: Dictionary) -> Array:
	var lights := []
	var map: Array = world["map"]
	for y in map.size():
		for x in String(map[y]).length():
			var id = world.get("legend", {}).get(String(map[y])[x], "")
			var l = world.get("tiles", {}).get(id, {}).get("iso", {}).get("light")
			if l is Dictionary:
				lights.append(make_light(x, y, l))
	return lights


static func make_light(x: float, y: float, l: Dictionary) -> Dictionary:
	var c := Palette.col(l.get("color", "#ffffff"))
	return {"x": x, "y": y, "radius": float(l.get("radius", 1)), "strength": float(l.get("strength", 0)),
			"flicker": bool(l.get("flicker", false)), "rgb": Vector3(c.r8, c.g8, c.b8) / 255.0}


## Each light's strength at time t: two slow sines, offset by position (iso.js flickerLights).
static func flicker(lights: Array, t: float) -> void:
	for l in lights:
		l["k"] = l["strength"] * (0.88 + 0.12 * sin(t * 4.5 + l["x"] * 3.1) * sin(t * 2.85 + l["y"] * 1.7)) if l["flicker"] else l["strength"]


static func add_light(out: Vector3, l: Dictionary, strength: float, x: float, y: float) -> Vector3:
	var dx: float = l["x"] - x
	var dy: float = l["y"] - y
	var r: float = l["radius"]
	var d2 := dx * dx + dy * dy
	if d2 > r * r:
		return out
	return out + l["rgb"] * strength * pow(1.0 - sqrt(d2) / r, 1.6)


## Light on cell (x, y): the base plus each fixed light (at its flickered strength) and each extra one.
static func light_at(x: float, y: float, base: Vector3, lights: Array, extra: Array) -> Vector3:
	var out := base
	for l in lights:
		out = add_light(out, l, l.get("k", l["strength"]), x, y)
	for l in extra:
		out = add_light(out, l, l["strength"], x, y)
	return out


## What a sprite's colours are multiplied by: brighter than the light, capped, in 1/16 steps.
static func sprite_factor(light: Vector3) -> Color:
	var f := func(v: float) -> float: return roundf(clampf(v * SPRITE_GAIN, 0.0, SPRITE_CAP) * STEPS) / STEPS
	return Color(f.call(light.x), f.call(light.y), f.call(light.z))


## A drawn (not sprite) colour under a light, times k: as rgb(c, light, k) in iso.js.
static func lit(c: Color, light: Vector3, k: float = 1.0) -> Color:
	return Color(minf(c.r * light.x * k, 1.0), minf(c.g * light.y * k, 1.0), minf(c.b * light.z * k, 1.0), c.a)
