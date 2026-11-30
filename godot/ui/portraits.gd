extends HBoxContainer
## The talk box's portraits: OWNER and Tally, side by side, after web/js/portrait.js. Each creature's
## `portrait` block in the world names an `image` (under web/, or the owner's uploaded portrait at
## /portrait/owner) and a `frame` colour. Without an image a painted bust stands in, as in the browser.
## The frame glows while its character thinks or speaks. Not yet: the video clips (portrait.videos are
## MP4, and Godot plays Ogg Theora only; they need converting first, docs/godot-plan.md).

const W := 96  # the picture's size in the 960x540 view (the browser's 120x150, scaled to fit)
const H := 120

var _cards := {}  # "player" / "tally" -> {frame: Panel, art: TextureRect, bust: Control, glow: float}
var _time := 0.0


## Build both cards from the world. `fetch_bytes` loads the owner's uploaded portrait from the server.
func setup(world: Dictionary, web_dir: String, fetch_bytes: Callable) -> void:
	for c in get_children():
		c.queue_free()
	_cards.clear()
	add_theme_constant_override("separation", 8)
	var creatures: Dictionary = world.get("creatures", {})
	var names: Dictionary = world.get("names", {})
	for kind in ["player", "tally"]:
		var def: Dictionary = creatures.get(kind, {})
		var cfg: Dictionary = def.get("portrait", {}) if def.get("portrait") is Dictionary else {}
		var name := str(def.get("name", names.get("owner" if kind == "player" else "companion", kind)))
		_add_card(kind, name, Color(str(cfg.get("frame", def.get("fg", "#888888")))))
		var image := str(cfg.get("image", ""))
		if image.begins_with("portrait/"):  # the owner's uploaded portrait, served by the game
			_load_remote(kind, image, fetch_bytes)
		elif image != "":
			var img := Image.load_from_file(web_dir.path_join(image)) if FileAccess.file_exists(web_dir.path_join(image)) else null
			if img:
				_set_image(kind, img)


func _add_card(kind: String, name: String, frame_colour: Color) -> void:
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 2)
	add_child(card)
	var frame := Panel.new()
	frame.custom_minimum_size = Vector2(W + 6, H + 6)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.015, 0.035, 0.9)
	style.border_color = frame_colour.darkened(0.35)
	style.set_border_width_all(3)
	frame.add_theme_stylebox_override("panel", style)
	card.add_child(frame)
	var bust := Bust.new()
	bust.colour = frame_colour
	bust.position = Vector2(3, 3)
	bust.size = Vector2(W, H)
	frame.add_child(bust)
	var art := TextureRect.new()
	art.position = Vector2(3, 3)
	art.size = Vector2(W, H)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	frame.add_child(art)
	var label := Label.new()
	label.text = name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", frame_colour)
	card.add_child(label)
	_cards[kind] = {"style": style, "colour": frame_colour, "art": art, "bust": bust, "state": "idle"}


func _set_image(kind: String, img: Image) -> void:
	var c: Dictionary = _cards[kind]
	c["art"].texture = ImageTexture.create_from_image(img)
	c["bust"].visible = false


func _load_remote(kind: String, path: String, fetch_bytes: Callable) -> void:
	var bytes: PackedByteArray = await fetch_bytes.call("/" + path)
	if bytes.is_empty() or not _cards.has(kind):
		return
	var img := Image.new()
	for loader in [img.load_png_from_buffer, img.load_jpg_from_buffer, img.load_webp_from_buffer]:
		if loader.call(bytes) == OK:
			_set_image(kind, img)
			return


## "idle", "thinking" (waiting for the first words) or "speaking".
func set_state(kind: String, state: String) -> void:
	if _cards.has(kind):
		_cards[kind]["state"] = state


func _process(delta: float) -> void:
	if GameSettings.testing:
		return
	_time += delta
	for kind in _cards:
		var c: Dictionary = _cards[kind]
		var lit := 0.0
		match c["state"]:
			"thinking":
				lit = 0.5 + 0.5 * sin(_time * 3.0)
			"speaking":
				lit = 1.0
		var base: Color = c["colour"]
		c["style"].border_color = base.darkened(0.35).lerp(base.lightened(0.25), lit)


## The browser's placeholder: a painted bust in the frame's colour, until there is an image.
class Bust extends Control:
	var colour := Color.GRAY

	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(Vector2.ZERO, size), colour.darkened(0.85))
		var body := colour.darkened(0.45)
		draw_colored_polygon(PackedVector2Array([Vector2(w * 0.12, h), Vector2(w * 0.88, h), Vector2(w * 0.74, h * 0.62), Vector2(w * 0.26, h * 0.62)]), body)
		draw_circle(Vector2(w / 2, h * 0.42), w * 0.2, colour.darkened(0.25))
