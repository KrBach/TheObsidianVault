extends PanelContainer
## The test room, after web/js/testroom.js: a debug view for judging a drop-in sprite
## (docs/tile-spec.md). For the chosen tile it draws, at every zoom and under each sample light (dark,
## bright, and each by a fire), the file from web/assets/ next to the art the game draws without it.
## When the file has a self-lit mask (<id>_glow.png), a third column shows it without the mask. All
## through world_view.gd's own drawing and lighting (a second view in sample mode), so what shows here
## is what the map shows. Opened with F9 or "Test room" in the game menu.
## Not yet: the browser's wall variants (wall_left…): the Godot client draws no wall variants yet.

const WorldView := preload("res://world/world_view.gd")

signal closed

var _pick: OptionButton
var _canvas: Control
var _view: Node2D
var ids := []


func _init() -> void:
	custom_minimum_size = Vector2(900, 500)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.02, 0.015, 0.97)
	style.border_color = Color("#6a5238")
	style.set_border_width_all(2)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var outer := VBoxContainer.new()
	add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	var title := Label.new()
	title.text = "Test room"
	title.add_theme_color_override("font_color", Color("#f0b43a"))
	head.add_child(title)
	_pick = OptionButton.new()
	_pick.focus_mode = Control.FOCUS_NONE
	_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pick.item_selected.connect(func(_i): show_tile(ids[_pick.selected]))
	head.add_child(_pick)
	var close := Button.new()
	close.text = "Close"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): closed.emit())
	head.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	_canvas = Control.new()
	scroll.add_child(_canvas)


## The tiles to pick from: those with a drop-in file first, then the rest, each alphabetical (as the
## browser's list). [[id, label]]
static func choices(world: Dictionary) -> Array:
	var have: Array = world.get("assets", [])
	var list: Array = world.get("tiles", {}).keys()
	list.sort_custom(func(a, b):
		var fa: bool = (a + ".png") in have
		var fb: bool = (b + ".png") in have
		return fa if fa != fb else a < b)
	return list.map(func(id):
		var glow := " + %s_glow.png" % id if (id + "_glow.png") in have else ""
		return [id, "%s (file: assets/%s.png%s)" % [id, id, glow] if (id + ".png") in have else "%s (no file yet)" % id])


## Set up from the game's world (the same dictionary and web folder as the map).
func setup(world: Dictionary, web: String) -> void:
	if _view == null:
		_view = WorldView.new()
		_canvas.add_child(_view)
	_view.set_world(world, web)
	_pick.clear()
	ids = []
	for c in choices(world):
		ids.append(c[0])
		_pick.add_item(c[1])
	if not ids.is_empty():
		show_tile(ids[0])


func show_tile(id: String) -> void:
	if _view == null or id not in ids:
		return
	_pick.select(ids.find(id))
	_view.sample_id = id
	_canvas.custom_minimum_size = _view.sample_size(id)
	_view.queue_redraw()
