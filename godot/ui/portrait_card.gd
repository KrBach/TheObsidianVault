extends VBoxContainer
## One portrait in the dialogue (after the old browser client's portrait.js): a framed picture with a name under it.
## The picture is an image, a sprite (for a thing you inspect), or the browser's painted bust. The
## frame glows while its character thinks or speaks, and a creature's `portrait.videos` play in turn
## for that state, as sprite sheets (Godot plays no MP4: scripts/convert_portraits.py makes them).
## A character's portrait may come with mouth shapes (characters/<name>/portrait_mouths.png and .json):
## then speak() plays a line once, a shape per sound, worked out here from the letters, and speak_more()
## adds to it as a reply streams in. portrait_blink.png (the closed eyes only) blinks over it now and then.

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
var _blink_view: TextureRect  # the closed eyes, over everything, now and then
var _blink_in := 0.0  # seconds to the next blink
var _blink_left := 0.0  # seconds the eyes stay closed
const BLINK_EVERY := Vector2(3.0, 7.0)  # seconds between blinks, at random (Tally, 8 Dec)
const BLINK_HOLD := 0.12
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
	for c in [_bust, _art, _clip_view, _mouth_view, _blink_view]:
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
func set_blink(image: Image) -> void:
	_blink_view.texture = ImageTexture.create_from_image(image) if image else null
	_blink_view.visible = false
	_blink_left = 0.0
	_blink_in = randf_range(BLINK_EVERY.x, BLINK_EVERY.y)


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
	if _blink_view.texture and not still:
		if _blink_left > 0.0:
			_blink_left -= delta
			if _blink_left <= 0.0:
				_blink_view.visible = false
				_blink_in = randf_range(BLINK_EVERY.x, BLINK_EVERY.y)
		else:
			_blink_in -= delta
			if _blink_in <= 0.0:
				_blink_left = BLINK_HOLD
				_blink_view.visible = true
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
