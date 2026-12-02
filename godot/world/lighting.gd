extends RefCounted
## The vault's light, cell by cell: a port of the light in the old browser client's palette.js and the old browser client's iso.js. A cell's light is its room's base light (level, warmth, whiteness) plus every light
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
const GOLD := Vector3(1.0, 0.72, 0.45)  # daylight at dawn and dusk

## The local hour (0 to 24) that daylight follows: the view sets it from the clock; tests and pictures
## keep noon, or the hour asked for (--hour).
static var hour := 12.0


## How much day it is at hour h: 0 at night, 1 by day, easing through dawn (6 to 8) and dusk (18 to 20).
static func dayness(h: float = hour) -> float:
	if h < 6.0 or h >= 20.0:
		return 0.0
	if h < 8.0:
		return smoothstep(6.0, 8.0, h)
	if h < 18.0:
		return 1.0
	return 1.0 - smoothstep(18.0, 20.0, h)


## A room's light row with its preset filled in ({"preset": "gloom"}); keys the row sets itself win.
static func room_light(row, presets: Dictionary) -> Dictionary:
	var out := {"level": 1.0, "warm": 0.0, "white": 0.0}
	if row is Dictionary and row.get("daylight") is Dictionary:  # a room with windows: night to day by the clock
		var day := room_light(row["daylight"].get("day", {}), presets)
		var night := room_light(row["daylight"].get("night", {}), presets)
		var d := dayness()
		for k in out:
			out[k] = lerpf(night[k], day[k], d)
		return out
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


## The lighting row of the room holding cell (x, y) (the first whose rect holds it), else the default.
static func room_row_at(world: Dictionary, x: int, y: int):
	var lighting: Dictionary = world.get("lighting", {})
	var def = lighting.get("default", {"level": 1, "warm": 0})
	for q in world.get("rooms", []):
		var r: Array = q["rect"]
		if x >= r[0] and x < r[0] + r[2] and y >= r[1] and y < r[1] + r[3]:
			return lighting.get("rooms", {}).get(q["id"], def)
	return def


## Whether the room holding cell (x, y) follows the day (its lighting row has `daylight`).
static func follows_day(world: Dictionary, x: int, y: int) -> bool:
	var row = room_row_at(world, x, y)
	return row is Dictionary and row.get("daylight") is Dictionary


## A light from a tile's iso.light at cell (x, y) of `world`: make_light(), and a `dark_only` light
## (lit only when it is dark) is marked `dark` when its room follows the day. A room with no daylight
## is always dark, so there it stays lit.
static func light_in(world: Dictionary, x: int, y: int, l: Dictionary) -> Dictionary:
	var out := make_light(x, y, l)
	out["dark"] = bool(l.get("dark_only", false)) and follows_day(world, x, y)
	return out


## How lit a light is by the hour (0 to 1): 1 - dayness() for a `dark` light (light_in), so it fades
## in through dusk (18 to 20) and out through dawn (6 to 8); 1 for every other light.
static func dark_share(l) -> float:
	if l is Dictionary and l.get("dark", false):
		return 1.0 - dayness()
	return 1.0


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
				lights.append(light_in(world, x, y, l))
	return lights


## A light from a tile's iso.light (docs/tile-spec.md, "Light kinds"): where, how far, how strong, its
## colour (a palette name or any #hex), and how it behaves over time (`kind`).
static func make_light(x: float, y: float, l: Dictionary) -> Dictionary:
	var c := Palette.col(l.get("color", "#ffffff"))
	var c2 := Palette.col(l.get("color2", l.get("color", "#ffffff")))
	var kind := str(l.get("kind", "flicker" if l.get("flicker", false) else "steady"))
	return {"x": x, "y": y, "radius": float(l.get("radius", 1)), "strength": float(l.get("strength", 0)),
			"flicker": kind != "steady", "kind": kind, "period": float(l.get("period", 6.0 if kind == "shift" else 4.0)),
			"depth": float(l.get("depth", 0.35)), "every": float(l.get("every", 8.0)), "flash": float(l.get("flash", 1.5)),
			"rgb": Vector3(c.r8, c.g8, c.b8) / 255.0, "rgb2": Vector3(c2.r8, c2.g8, c2.b8) / 255.0}


## A light at time t: [how much of its strength it gives (1 = all), its colour]. Worked out from the
## clock and its position only, so two candles do not pulse together and a still picture repeats.
## The same numbers as lightNow() in the old browser client's palette.js.
##   steady  1, its colour
##   flicker two quick sines (the fire): 0.76 to 1
##   pulse   a smooth swell and fade over `period` seconds (4), dimming by `depth` (0.35) at the low
##   daylight follows the local clock (Lighting.hour): its colour by day, gold at dawn and dusk,
##           color2 (moonlight) at night, at 0.3 of its strength
##   strobe  steady, with a sharp flash (+`flash`, 1.5) every `every` seconds or so (8), gone in ~0.3 s
##   shift   steady strength, the colour drifting from `color` to `color2` and back over `period` (6)
## A `dark` light (light_in: dark_only, in a room that follows the day) gives that times dark_share().
static func light_now(l: Dictionary, t: float) -> Array:
	var now := _light_now(l, t)
	if l.get("dark", false):
		now[0] = float(now[0]) * dark_share(l)
	return now


static func _light_now(l: Dictionary, t: float) -> Array:
	var x: float = l["x"]
	var y: float = l["y"]
	var rgb: Vector3 = l["rgb"]
	match str(l.get("kind", "steady")):
		"flicker":
			return [0.88 + 0.12 * sin(t * 4.5 + x * 3.1) * sin(t * 2.85 + y * 1.7), rgb]
		"pulse":
			var swell := 0.5 - 0.5 * cos(TAU * t / float(l["period"]) + x * 1.3 + y * 0.7)
			return [1.0 - float(l["depth"]) * (1.0 - swell), rgb]
		"strobe":
			var every: float = l["every"]
			var u := t + fposmod(x * 7.0 + y * 3.0, every)
			var n := floorf(u / every)
			var start := n * every + _noise(n, x, y) * every * 0.6
			var dt := u - start
			return [1.0 + (float(l["flash"]) * exp(-dt / 0.08) if dt >= 0.0 and dt < 0.5 else 0.0), rgb]
		"shift":
			var m := 0.5 - 0.5 * cos(TAU * t / float(l["period"]) + x * 1.3 + y * 0.7)
			return [1.0, rgb.lerp(l["rgb2"], m)]
		"daylight":  # a window: its colour by day, gold at dawn and dusk, color2 (moonlight) at night
			var d := dayness()
			var c: Vector3 = l["rgb2"].lerp(GOLD, d * 2.0) if d < 0.5 else GOLD.lerp(rgb, d * 2.0 - 1.0)
			return [0.3 + 0.7 * d, c]
	return [1.0, rgb]


## A number in [0, 1) for a strobe's cycle n at (x, y): when in the cycle its flash comes.
static func _noise(n: float, x: float, y: float) -> float:
	var v := sin(n * 12.9898 + x * 78.233 + y * 37.719) * 43758.5453
	return v - floorf(v)


## Each light at time t (light_now): its strength now (k) and its colour now (rgb_t).
static func flicker(lights: Array, t: float) -> void:
	for l in lights:
		var now := light_now(l, t)
		l["k"] = l["strength"] * float(now[0])
		l["rgb_t"] = now[1]


static func add_light(out: Vector3, l: Dictionary, strength: float, x: float, y: float) -> Vector3:
	var dx: float = l["x"] - x
	var dy: float = l["y"] - y
	var r: float = l["radius"]
	var d2 := dx * dx + dy * dy
	if d2 > r * r:
		return out
	return out + l.get("rgb_t", l["rgb"]) * strength * pow(1.0 - sqrt(d2) / r, 1.6)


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
