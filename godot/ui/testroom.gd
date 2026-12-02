extends PanelContainer
## The test room, after the old browser client's testroom.js: a debug view for judging a drop-in sprite
## (docs/tile-spec.md). For the chosen tile it draws, at every zoom and under each sample light (dark,
## bright, and each by a fire), the file from art/assets/ next to the art the game draws without it.
## When the file has a self-lit mask (<id>_glow.png), a third column shows it without the mask. All
## through world_view.gd's own drawing and lighting (a second view in sample mode), so what shows here
## is what the map shows. Opened with F9 or "Test room" in the game menu.
## Art versions (obsidian_vault/art.py): when the tile's piece has versions, a row of buttons under the
## list swaps them live ("Use this one"): the installed art, each version, or the drawn shape.

const WorldView := preload("res://world/world_view.gd")

signal closed
signal use_art(piece: String, version: String)  # main.gd swaps it (POST /api/art) and sets up again

var _pick: OptionButton
var _canvas: Control
var _view: Node2D
var ids := []
var art := {}  # /api/art's pieces: {piece: {chosen, versions: [{id, title, tiles…}]}}
var _art_row: HBoxContainer
var _shown := ""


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
	_art_row = HBoxContainer.new()
	outer.add_child(_art_row)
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


## The piece whose versions draw tile `id` (a version's tiles, or the piece's own name), or "".
static func piece_for(pieces: Dictionary, id: String) -> String:
	for p in pieces:
		if p == id:
			return p
		for v in pieces[p].get("versions", []):
			if id in v.get("tiles", []):
				return p
	return ""


## The buttons for a piece: [[label, version id, shown now]]: the installed art, each version, drawn.
static func version_buttons(pieces: Dictionary, piece: String) -> Array:
	var chosen := str(pieces.get(piece, {}).get("chosen", ""))
	var out := [["installed", "", chosen == ""]]
	for v in pieces.get(piece, {}).get("versions", []):
		out.append([str(v.get("title", v["id"])), str(v["id"]), chosen == str(v["id"])])
	out.append(["drawn", "drawn", chosen == "drawn"])
	return out


## The art versions from /api/art, for the row of buttons.
func set_art(pieces: Dictionary) -> void:
	art = pieces
	_fill_art_row()


func _fill_art_row() -> void:
	if _art_row == null:
		return
	for c in _art_row.get_children():
		c.queue_free()
	var piece := piece_for(art, _shown)
	_art_row.visible = piece != ""
	if piece == "":
		return
	var label := Label.new()
	label.text = "%s:" % piece
	_art_row.add_child(label)
	for b in version_buttons(art, piece):
		var button := Button.new()
		button.text = ("✓ " if b[2] else "") + str(b[0])
		button.disabled = b[2]
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "Shown now" if b[2] else "Use this one"
		var vid: String = b[1]
		button.pressed.connect(func(): use_art.emit(piece, vid))
		_art_row.add_child(button)


func show_tile(id: String) -> void:
	if _view == null or id not in ids:
		return
	_shown = id
	_fill_art_row()
	_pick.select(ids.find(id))
	_view.sample_id = id
	_canvas.custom_minimum_size = _view.sample_size(id)
	_view.queue_redraw()
