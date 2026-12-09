extends VBoxContainer
## One portrait in the dialogue (after the old browser client's portrait.js): a framed picture with a name under it.
## The picture is an image, a sprite (for a thing you inspect), or the browser's painted bust. The
## frame glows while its character thinks or speaks, and a creature's `portrait.videos` play in turn
## for that state, as sprite sheets (Godot plays no MP4: scripts/convert_portraits.py makes them).
## A character's portrait may come with mouth shapes (characters/<name>/portrait_mouths.png and .json):
## then speak() plays a line once, a shape per sound, worked out here from the letters, and speak_more()
## adds to it as a reply streams in. portrait_blink.png (the closed eyes only) blinks over it now and then;
## portrait_blink_half.png and portrait_blink.json add a slow blink and the character's own pace. A sound
## frame (portrait_mrrp.png, Vellum's) shows for a moment when the character makes a sound (sound()).
## portrait_idle.json names small idle faces (OWNER's lips drawn in), each a few frames played now and
## then while the character is quiet (set_idles()).

const W := 96  # the picture, in the 960x540 view (the browser's 120x150, scaled to fit)
const H := 120

var _style: StyleBoxFlat
var _colour := Color.GRAY
var _art: TextureRect
var _clip_view: TextureRect  # the playing clip's current frame
var _clip: Dictionary = {}  # {texture, fps, frame: Vector2, cols, count}
var _clip_time := 0.0
var _bust: Control
var _label: Label
var _state := "idle"
var _clips := {}  # state -> [clip dictionaries]
var _clip_turn := {}
var _time := 0.0
var _mouth_view: TextureRect  # the mouth shape being said, over the still picture
var _mouths: Dictionary = {}  # {texture, frame: Vector2, cols, ms} (load_mouths)
var _mouth_seq: Array = []  # [shape, ms] pairs of the line being said
var _mouth_time := 0.0
var _blink_view: TextureRect  # the closed (or half-closed) eyes, over everything, now and then
var _blink_tex: Texture2D  # closed
var _blink_half_tex: Texture2D  # half-closed, for the slow blink; null: none
var _blink_in := 0.0  # seconds to the next blink
var _blink_steps: Array = []  # [texture, seconds] still to show in this blink
var _pace := {}  # {every: Vector2, hold, slow_chance, slow_half, slow_closed}
var _eyes_closed := false  # asleep: the closed eyes stay, no blinking
var _sound_view: TextureRect  # the sound frame (Vellum's mrrp)
var _idle_view: TextureRect  # an idle face (lips drawn in), under the mouth and the eyes
var _idles: Array = []  # [{steps: [[texture, seconds]], every: Vector2}]
var _idle_in := 0.0  # seconds to the next idle face
var _idle_steps: Array = []  # [texture, seconds] still to show in this one
var _sound_left := 0.0
const BLINK_EVERY := Vector2(3.0, 7.0)  # seconds between blinks, at random (Tally's, 8 Dec)
const BLINK_HOLD := 0.12
const SOUND_HOLD := 0.4
static var still := false  # screenshots for checking the look (scenario.gd): no mouths, no blinks, same every run

## Mouth shapes, the sheet's columns (PixelLab's visemes): see mouth_shapes().
enum { REST, CLOSED, SMALL, MEDIUM, WIDE, ROUND, TEETH }


func _init() -> void:
	add_theme_constant_override("separation", 2)
	var frame := Panel.new()
	frame.custom_minimum_size = Vector2(W + 6, H + 6)
	frame.clip_contents = true
	_style = StyleBoxFlat.new()
	_style.bg_color = Color(0.02, 0.015, 0.035, 0.95)
	_style.set_border_width_all(3)
	frame.add_theme_stylebox_override("panel", _style)
	add_child(frame)
	_bust = Bust.new()
	_art = TextureRect.new()
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_clip_view = TextureRect.new()
	_clip_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_clip_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_clip_view.visible = false
	_mouth_view = TextureRect.new()
	_mouth_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mouth_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_mouth_view.visible = false
	_blink_view = TextureRect.new()
	_blink_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_blink_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_blink_view.visible = false
	_sound_view = TextureRect.new()
	_sound_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sound_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_sound_view.visible = false
	_idle_view = TextureRect.new()
	_idle_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_idle_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_idle_view.visible = false
	for c in [_bust, _art, _clip_view, _idle_view, _mouth_view, _sound_view, _blink_view]:
		c.position = Vector2(3, 3)
		c.size = Vector2(W, H)
		frame.add_child(c)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.custom_minimum_size = Vector2(W + 6, 0)
	_label.clip_text = true
	add_child(_label)


## Who or what this card shows. `image` may be null (then the painted bust, or `sprite` scaled to fit).
func show_person(name: String, colour: Color, image: Image = null, clips: Dictionary = {}) -> void:
	_label.text = name
	_colour = colour
	_bust.colour = colour
	_bust.queue_redraw()
	_label.add_theme_color_override("font_color", colour)
	_art.texture = ImageTexture.create_from_image(image) if image else null
	set_mouths({})
	set_blink(null)
	set_sound(null)
	set_idles([])
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bust.visible = image == null
	_clips = clips
	_clip_turn = {}
	set_state("idle")


## A thing you inspect: its sprite, kept crisp and whole, on the dark ground.
func show_thing(name: String, sprite: Texture2D, colour: Color = Color("#a89a78")) -> void:
	show_person(name, colour)
	if sprite:
		_art.texture = sprite
		_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_bust.visible = false


func set_image(image: Image) -> void:
	_art.texture = ImageTexture.create_from_image(image)
	_bust.visible = false


## The mouth shapes that go with the picture (load_mouths); {} for none.
func set_mouths(mouths: Dictionary) -> void:
	_mouths = mouths
	_mouth_seq = []
	_mouth_view.visible = false


## The closed eyes (a picture the portrait's size, clear but for the eyes), or null: no blinking.
## `half` (half-closed eyes) and `pace` (portrait_blink.json: every [min, max] s, hold s, slow {chance,
## half s, closed s}) are the character's own; without them, Tally's quick blink.
func set_blink(image: Image, half: Image = null, pace: Dictionary = {}) -> void:
	_blink_tex = ImageTexture.create_from_image(image) if image else null
	_blink_half_tex = ImageTexture.create_from_image(half) if half else null
	var every: Array = pace.get("every", [BLINK_EVERY.x, BLINK_EVERY.y])
	var slow: Dictionary = pace.get("slow", {}) if pace.get("slow") is Dictionary else {}
	_pace = {"every": Vector2(float(every[0]), float(every[1])), "hold": float(pace.get("hold", BLINK_HOLD)),
			"slow_chance": float(slow.get("chance", 0.0)) if half else 0.0,
			"slow_half": float(slow.get("half", 0.15)), "slow_closed": float(slow.get("closed", 0.3))}
	_blink_view.texture = null
	_blink_view.visible = false
	_blink_steps = []
	_eyes_closed = false
	_blink_in = randf_range(_pace["every"].x, _pace["every"].y)


## Idle faces (load_idles): each plays its frames now and then, every [min, max] seconds, while the
## character is quiet. [] for none.
func set_idles(idles: Array) -> void:
	_idles = idles
	_idle_steps = []
	_idle_view.visible = false
	_idle_in = _next_idle_in()


## A body's timing is never exact (OWNER, 9 Dec): a hold of `x` seconds lasts 0.8x to 1.2x, or, given
## as [min, max], anywhere in that range.
static func vary(x) -> float:
	if x is Array:
		return randf_range(float(x[0]), float(x[1]))
	return float(x) * randf_range(0.8, 1.2)


func _next_idle_in() -> float:
	var soonest := INF
	for idle in _idles:
		soonest = minf(soonest, randf_range(idle["every"].x, idle["every"].y))
	return soonest


func idling() -> bool:
	return _idle_view.visible


## portrait_idle.json: {name: {frames: [png beside it], hold: [seconds each], every: [min, max]}}, as
## set_idles() wants them; [] when there is none or a frame is missing.
static func load_idles(meta: String) -> Array:
	if not FileAccess.file_exists(meta):
		return []
	var spec = JSON.parse_string(FileAccess.get_file_as_string(meta))
	if not spec is Dictionary:
		return []
	var out := []
	var cache := {}
	for name in spec:
		var idle: Dictionary = spec[name]
		var steps := []
		var holds: Array = idle.get("hold", [])
		for i in idle.get("frames", []).size():
			var file: String = meta.get_base_dir().path_join(str(idle["frames"][i]))
			if not cache.has(file):
				if not FileAccess.file_exists(file):
					return []
				cache[file] = ImageTexture.create_from_image(Image.load_from_file(file))
			steps.append([cache[file], holds[i] if i < holds.size() else 0.1])  # a number or [min, max]: vary()
		var every: Array = idle.get("every", [15, 40])
		out.append({"name": name, "steps": steps, "every": Vector2(float(every[0]), float(every[1]))})
	return out


## The frame shown when the character makes a sound (Vellum's mrrp), or null.
func set_sound(image: Image) -> void:
	_sound_view.texture = ImageTexture.create_from_image(image) if image else null
	_sound_view.visible = false
	_sound_left = 0.0


## Make the sound face for a moment, if there is one.
func sound(seconds := SOUND_HOLD) -> void:
	if _sound_view.texture == null or still:
		return
	_sound_left = seconds
	_sound_view.visible = true


func sounding() -> bool:
	return _sound_view.visible


## A reply with a cat sound in it (mrrp, meow, purr…): Vellum's card makes the sound face.
static func has_sound(text: String) -> bool:
	var re := RegEx.create_from_string("(?i)\\b(mrr+p+|mrrow|meows?|mews?|purrs?|purring|chirps?|chirrups?|trills?|yowls?)\\b")
	return re.search(text) != null


## Say a line: its mouth shapes play once over the picture, then the picture is still again.
func speak(text: String) -> void:
	if _mouths.is_empty():
		return
	_mouth_seq = []
	speak_more(text)


## More of a line as it streams in: its shapes join the end of what is being said.
func speak_more(text: String) -> void:
	if _mouths.is_empty() or still:
		return
	if _mouth_seq.is_empty():
		_mouth_time = 0.0
		var atlas := AtlasTexture.new()
		atlas.atlas = _mouths["texture"]
		_mouth_view.texture = atlas
		_show_mouth(REST)
		_mouth_view.visible = true
	elif _mouth_seq[-1][0] == REST and _mouth_seq.size() > 1:
		_mouth_seq.pop_back()  # the rest at the end of the last piece: the line goes on
	_mouth_seq.append_array(mouth_shapes(text, float(_mouths["ms"])))


## Done talking: what is left to say is cut to at most `seconds`, so the mouth stops soon after the words.
func hush(seconds := 1.0) -> void:
	var left := seconds * 1000.0 + _mouth_time
	var keep := []
	for step in _mouth_seq:
		if left <= 0.0:
			break
		keep.append(step)
		left -= float(step[1])
	if not keep.is_empty() and keep[-1][0] != REST:
		keep.append([REST, float(_mouths.get("ms", 90.0))])
	_mouth_seq = keep


func speaking_for() -> float:
	var ms := -_mouth_time
	for step in _mouth_seq:
		ms += float(step[1])
	return maxf(ms, 0.0) / 1000.0


func blinking() -> bool:
	return _blink_view.visible


## Eyes shut and kept shut (Vellum asleep: the closed-eye frame, no blinking), or open again.
func set_eyes_closed(on: bool) -> void:
	_eyes_closed = on and _blink_tex != null
	_blink_steps = []
	_blink_view.texture = _blink_tex if _eyes_closed else null
	_blink_view.visible = _eyes_closed


func _show_blink_step() -> void:
	if _blink_steps.is_empty():
		_blink_view.visible = false
		_blink_in = randf_range(_pace["every"].x, _pace["every"].y)
		return
	_blink_view.texture = _blink_steps[0][0]
	_blink_view.visible = true


func speaking() -> bool:
	return not _mouth_seq.is_empty()


func _show_mouth(shape: int) -> void:
	var f: Vector2 = _mouths["frame"]
	var cols: int = _mouths["cols"]
	(_mouth_view.texture as AtlasTexture).region = Rect2(Vector2(shape % cols, shape / cols) * f, f)


## A line as mouth shapes, [shape, ms] each: a shape per sound, held `ms`, the closed lips for m, b and
## p, a short rest between words and a longer one at , . ! ?, and the mouth at rest at the end. The
## same shape twice running is held, not repeated. Norwegian's æ ø å are vowels too.
static func mouth_shapes(text: String, ms := 90.0) -> Array:
	var out := []
	var t := text.to_lower()
	var i := 0
	while i < t.length():
		var c := t[i]
		var shape := -1
		var hold := ms
		if t.substr(i, 2) in ["th", "sh", "ch"]:
			shape = TEETH
			i += 1
		elif c in "aæ":
			shape = WIDE
		elif c == "e":
			shape = MEDIUM
		elif c in "iy":
			shape = SMALL
		elif c in "ouwqøå":
			shape = ROUND
		elif c in "mbp":
			shape = CLOSED
		elif c in "lrh":
			shape = SMALL
		elif c in "sztdnckgjxfv":
			shape = TEETH
		elif c in ",.!?;:":
			shape = REST
			hold = ms * 2
		elif c in " \n\t-":
			shape = REST
		i += 1
		if shape < 0:
			continue
		if not out.is_empty() and out[-1][0] == shape:
			out[-1][1] += hold if shape == REST else 0.0
			continue
		out.append([shape, hold])
	if out.is_empty() or out[-1][0] != REST:
		out.append([REST, ms])
	return out


## Mouth shapes from their sheet and notes (characters/<name>/portrait_mouths.png and .json), or {}.
static func load_mouths(sheet: String, meta: String) -> Dictionary:
	if not (FileAccess.file_exists(sheet) and FileAccess.file_exists(meta)):
		return {}
	var m = JSON.parse_string(FileAccess.get_file_as_string(meta))
	var img := Image.load_from_file(sheet)
	if not (m is Dictionary and img):
		return {}
	return {"texture": ImageTexture.create_from_image(img), "cols": int(m["cols"]), "ms": float(m.get("ms", 90)),
			"frame": Vector2(m["frame"][0], m["frame"][1])}


## "idle", "thinking" (before the first words) or "speaking".
func set_state(state: String) -> void:
	if state == _state:
		return
	_state = state
	if _clips.get(state, []).is_empty():
		_clip = {}
		_clip_view.visible = false
		return
	_next_clip()


func _next_clip() -> void:
	var list: Array = _clips.get(_state, [])
	if list.is_empty():
		_clip = {}
		_clip_view.visible = false
		return
	var i: int = _clip_turn.get(_state, 0)
	_clip_turn[_state] = (i + 1) % list.size()
	_clip = list[i]
	_clip_time = 0.0
	var atlas := AtlasTexture.new()
	atlas.atlas = _clip["texture"]
	_clip_view.texture = atlas
	_show_frame(0)
	_clip_view.visible = true


func _show_frame(n: int) -> void:
	var f: Vector2 = _clip["frame"]
	var cols: int = _clip["cols"]
	(_clip_view.texture as AtlasTexture).region = Rect2(Vector2(n % cols, n / cols) * f, f)


## A clip from its sheet and play notes (scripts/convert_portraits.py), or {} if either is missing.
static func load_clip(sheet: String, meta: String) -> Dictionary:
	if not (FileAccess.file_exists(sheet) and FileAccess.file_exists(meta)):
		return {}
	var m = JSON.parse_string(FileAccess.get_file_as_string(meta))
	var img := Image.load_from_file(sheet)
	if not (m is Dictionary and img):
		return {}
	return {"texture": ImageTexture.create_from_image(img), "fps": float(m["fps"]), "cols": int(m["cols"]),
			"count": int(m["count"]), "frame": Vector2(m["frame"][0], m["frame"][1])}


func _process(delta: float) -> void:
	_time += delta
	if _sound_left > 0.0:
		_sound_left -= delta
		if _sound_left <= 0.0:
			_sound_view.visible = false
	if _blink_tex and not still and not _eyes_closed:
		if not _blink_steps.is_empty():
			_blink_steps[0][1] -= delta
			if _blink_steps[0][1] <= 0.0:
				_blink_steps.pop_front()
				_show_blink_step()
		else:
			_blink_in -= delta
			if _blink_in <= 0.0:
				if randf() < _pace["slow_chance"]:  # a slow blink: half, closed, half
					_blink_steps = [[_blink_half_tex, vary(_pace["slow_half"])], [_blink_tex, vary(_pace["slow_closed"])],
							[_blink_half_tex, vary(_pace["slow_half"])]]
				else:
					_blink_steps = [[_blink_tex, vary(_pace["hold"])]]
				_show_blink_step()
	if not _idles.is_empty() and not still:  # an idle face now and then, only while quiet
		if not _idle_steps.is_empty():
			_idle_steps[0][1] -= delta
			if _idle_steps[0][1] <= 0.0 or speaking() or _eyes_closed:
				_idle_steps.pop_front()
				if speaking() or _eyes_closed:
					_idle_steps = []
				if _idle_steps.is_empty():
					_idle_view.visible = false
					_idle_in = _next_idle_in()
				else:
					_idle_view.texture = _idle_steps[0][0]
		elif not speaking() and not _eyes_closed:
			_idle_in -= delta
			if _idle_in <= 0.0:
				var idle: Dictionary = _idles.pick_random()
				for step in idle["steps"]:
					_idle_steps.append([step[0], vary(step[1])])
				_idle_view.texture = _idle_steps[0][0]
				_idle_view.visible = true
	if not _mouth_seq.is_empty():  # saying a line: on to the next shape when this one has been held
		_mouth_time += delta * 1000.0
		while not _mouth_seq.is_empty() and _mouth_time >= float(_mouth_seq[0][1]):
			_mouth_time -= float(_mouth_seq[0][1])
			_mouth_seq.pop_front()
		if _mouth_seq.is_empty():
			_mouth_view.visible = false
		else:
			_show_mouth(int(_mouth_seq[0][0]))
	if not _clip.is_empty():  # the clip plays on; at its end the next one for this state takes over
		_clip_time += delta
		var n := int(_clip_time * _clip["fps"])
		if n >= _clip["count"]:
			_next_clip()
		else:
			_show_frame(n)
	var lit := 0.0
	if _state == "thinking":
		lit = 0.5 + 0.5 * sin(_time * 3.0)
	elif _state == "speaking":
		lit = 1.0
	_style.border_color = _colour.darkened(0.35).lerp(_colour.lightened(0.25), lit)


## Load an image from bytes of any of the kinds the game serves, by what the bytes say they are.
static func image_from_bytes(bytes: PackedByteArray) -> Image:
	if bytes.size() < 12:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0x89 and bytes[1] == 0x50:  # \x89PNG
		err = img.load_png_from_buffer(bytes)
	elif bytes[0] == 0xFF and bytes[1] == 0xD8:  # JPEG
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = img.load_webp_from_buffer(bytes)
	return img if err == OK else null


## The browser's placeholder: a painted bust in the frame's colour, until there is an image.
class Bust extends Control:
	var colour := Color.GRAY

	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(Vector2.ZERO, size), colour.darkened(0.85))
		draw_colored_polygon(PackedVector2Array([Vector2(w * 0.12, h), Vector2(w * 0.88, h), Vector2(w * 0.74, h * 0.62), Vector2(w * 0.26, h * 0.62)]), colour.darkened(0.45))
		draw_circle(Vector2(w / 2, h * 0.42), w * 0.2, colour.darkened(0.25))
