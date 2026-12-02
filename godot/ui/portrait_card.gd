extends VBoxContainer
## One portrait in the dialogue (after the old browser client's portrait.js): a framed picture with a name under it.
## The picture is an image, a sprite (for a thing you inspect), or the browser's painted bust. The
## frame glows while its character thinks or speaks, and a creature's `portrait.videos` play in turn
## for that state, as sprite sheets (Godot plays no MP4: scripts/convert_portraits.py makes them).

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
	for c in [_bust, _art, _clip_view]:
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
