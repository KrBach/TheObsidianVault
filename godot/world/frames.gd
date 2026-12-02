extends RefCounted
## Which frame of an animated sprite to draw, worked out from the clock alone (no state), so a
## picture taken at a given time is always the same and test pictures (time stands still) show the
## still frame. See docs/tile-spec.md, "Moving art".
##
## - Loop frames (<id>.png, <id>_f1.png, <id>_f2.png…) play round and round: fire, candles, a clock's
##   pendulum, a figure breathing.
## - Rare frames (<id>_r1.png, <id>_r2.png…) play once now and then, between the loop: the imp at the
##   mouse hole, a painting's eyes, a blink.
##
## Each place has its own phase (from its cell), so two candles do not flicker in step.

const Palette := preload("res://world/palette.gd")

const LOOP_FPS := 6.0
const RARE_FPS := 8.0
const RARE_EVERY_MIN := 40.0  # seconds between two rare plays at one place, at least…
const RARE_EVERY_MAX := 140.0  # …and at most
const MAX_FRAMES := 24
const _FRAME_NAME := "_[fr][0-9]+(_glow)?\\.png$"


## Whether a file name in art/assets/ is a frame (fireplace_f1.png, wall_mouse_r2.png, …_f1_glow.png).
static func is_frame_name(name: String) -> bool:
	var re := RegEx.new()
	re.compile(_FRAME_NAME)
	return re.search(name) != null


## The loop frame (0 = the plain file) at time t for a place whose phase is in [0, 1).
static func loop_index(t: float, count: int, phase: float, fps: float = LOOP_FPS) -> int:
	if count <= 1:
		return 0
	return int(floor(t * fps + phase * count)) % count


## The rare frame (0-based into the _rN list) playing at time t, or -1 when none is. The time is cut
## into periods of a length picked per place; each period plays the frames once, at a point in it
## picked per place and period. `rx`, `ry` is the place (its cell).
static func rare_index(t: float, count: int, rx: int, ry: int, fps: float = RARE_FPS) -> int:
	if count <= 0 or t < 0.0:
		return -1
	var every := lerpf(RARE_EVERY_MIN, RARE_EVERY_MAX, Palette.cell_hash(rx * 5 + 3, ry * 11 + 7))
	var period := int(floor(t / every))
	var length := count / fps
	var start := Palette.cell_hash(rx + period * 131, ry - period * 71) * maxf(every - length, 0.0)
	var into := t - period * every - start
	if into < 0.0 or into >= length:
		return -1
	return mini(int(floor(into * fps)), count - 1)


## Seconds since the latest rare play at a place began (it may still be playing), or INF when none
## has yet. For the inspect line that notices it ("descStir").
static func since_rare(t: float, count: int, rx: int, ry: int, fps: float = RARE_FPS) -> float:
	if count <= 0 or t < 0.0:
		return INF
	var every := lerpf(RARE_EVERY_MIN, RARE_EVERY_MAX, Palette.cell_hash(rx * 5 + 3, ry * 11 + 7))
	var length := count / fps
	var period := int(floor(t / every))
	while period >= 0:
		var start := period * every + Palette.cell_hash(rx + period * 131, ry - period * 71) * maxf(every - length, 0.0)
		if start <= t:
			return t - start
		period -= 1
	return INF


## The phase of a place in [0, 1).
static func phase_of(cell: Vector2i) -> float:
	return Palette.cell_hash(cell.x * 13 + 5, cell.y * 17 + 9)


## The texture to draw from a frame set {"loop": [Texture2D…], "rare": [Texture2D…]} at time t for
## the place `cell`.
static func pick(frames: Dictionary, t: float, cell: Vector2i) -> Texture2D:
	var rare: Array = frames.get("rare", [])
	var r := rare_index(t, rare.size(), cell.x, cell.y)
	if r >= 0:
		return rare[r]
	var loop: Array = frames.get("loop", [])
	if loop.is_empty():
		return null
	return loop[loop_index(t, loop.size(), phase_of(cell))]
