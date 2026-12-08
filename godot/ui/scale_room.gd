extends Control
## The scale room: a grey-box room for tuning the scale guide (ui/scale_guide.json, docs/tile-spec.md
## "Scale guide"). Flat blocks at the guide's heights and footprints: the back walls with a doorway, the
## mantel, the desk, a chair, a two-seat and a three-seat couch (Vellum lying along it), a bench, a bed,
## a table, Tally seated on the small couch, Vellum sitting, and today's Tally sprite for comparison.
## Walk with the arrow keys; walking onto a seat sits you down. Tab: now / proposed. 1, 2: zoom 1x / 1.5x.
## F5: read the numbers again (edit the json, press F5). Esc closes (main.gd).

const View := preload("res://world/view.gd")
const Walking := preload("res://world/walking.gd")
const PATH := "res://ui/scale_guide.json"
const W := 12
const H := 10
const STEP_MS := 300.0
const DOOR_X := 5
const AXIS_PX := 35.78  # one cell along x or y, in screen pixels (the diamond's edge)
const FLOOR := [Color("#2b2c2f"), Color("#313236")]
const WALL := Color("#56585e")
const WOOD := Color("#7c776d")
const SOFT := Color("#6f7784")
const PERSON := Color("#c09670")
const TALLY := Color("#8f8fb8")
const CAT := Color("#a27a58")

signal closed

var sets := {}
var set_name := "proposed"
var g := {}
var zoom := 1.0
var me := {"x": 5, "y": 6, "rx": 5.0, "ry": 6.0, "moving": false}
var _label: Label
var _tally_tex: Texture2D


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	_label = Label.new()
	_label.position = Vector2(14, 10)
	_label.size = Vector2(930, 0)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", Color("#d8cfba"))
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://").path_join("../art/sprites/tally_v2.png"))
	if img:
		_tally_tex = ImageTexture.create_from_image(img)
	load_guide()


func load_guide() -> void:
	var f := FileAccess.open(PATH, FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text()) if f else null
	sets = d.get("sets", {}) if d is Dictionary else {}
	use(set_name if sets.has(set_name) else "now")


func use(which: String) -> void:
	set_name = which
	g = sets.get(which, {})
	if not walkable(Vector2i(me["x"], me["y"])):
		me.merge({"x": 5, "y": 6, "rx": 5.0, "ry": 6.0}, true)
	_label.text = "Scale room: %s (Tab switches)   zoom %sx (1, 2)   F5 reads the numbers again   Esc closes\n%s\n%s" % [
		which, str(zoom), str(g.get("note", "")), _numbers()]
	queue_redraw()


func _numbers() -> String:
	var out := []
	for k in g:
		if k != "note":
			var v = g[k]
			out.append("%s %s" % [k.replace("_", " "), str(int(v)) if v is float and v == floorf(v) else str(v)])
	return " · ".join(out)


func n(key: String) -> float:
	return float(g.get(key, 0))


func cells(key: String) -> int:
	return maxi(1, int(g.get(key, 1)))


## Seats: cell -> {h, key}, the seat's height and its piece's drawing order.
func seats() -> Dictionary:
	var out := {Vector2i(2, 3): {"h": n("seat"), "key": 2.35 + 3.35}}
	for i in cells("couch_cells"):
		out[Vector2i(1 + i, 6)] = {"h": n("couch_seat"), "key": 1.45 + cells("couch_cells") - 1 + 6.45}
	for i in cells("couch3_cells"):
		out[Vector2i(6 + i, 3)] = {"h": n("couch_seat"), "key": 6.45 + cells("couch3_cells") - 1 + 3.45}
	for i in cells("bench_cells"):
		out[Vector2i(8 + i, 8)] = {"h": n("bench_seat"), "key": 8.45 + cells("bench_cells") - 1 + 8.3}
	return out


## Cells nobody can stand on (furniture that is not a seat).
func blocked() -> Dictionary:
	var out := {}
	for c in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(7, 0), Vector2i(8, 0), Vector2i(11, 0), Vector2i(11, 1), Vector2i(4, 8), Vector2i(6, 8), Vector2i(9, 5)]:
		out[c] = true
	return out


func walkable(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H and not blocked().has(c) and c != tally_seat()


func tally_seat() -> Vector2i:
	return Vector2i(1 + cells("couch_cells") - 1, 6)


# ---------- the pieces ----------

func _box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, c: Color, key: float = NAN) -> Dictionary:
	return {"b": [x0, x1, y0, y1, z0, z1], "c": c, "key": x1 + y1 if is_nan(key) else key}


func pieces() -> Array:
	var out := []
	var wall := n("wall")
	for x in W:  # the back walls first, always behind
		if x == DOOR_X:
			if wall > n("door"):
				out.append(_box(x - 0.5, x + 0.5, -1.5, -0.5, n("door"), wall, WALL, -100 + x * 0.01))
		else:
			out.append(_box(x - 0.5, x + 0.5, -1.5, -0.5, 0, wall, WALL, -100 + x * 0.01))
	for y in range(-1, H):
		out.append(_box(-1.5, -0.5, y - 0.5, y + 0.5, 0, wall, WALL, -100 + y * 0.01))
	# the fireplace: a mantel block on two cells against the wall, its opening dark
	out.append(_box(6.5, 8.5, -0.5, 0.15, 0, n("mantel"), Color("#686a70")))
	out.append(_box(7.1, 7.9, 0.15, 0.2, 0, n("mantel") * 0.55, Color("#141416"), 8.7))
	out.append(_box(0.55, 3.45, -0.45, 0.35, 0, n("desk"), WOOD))  # the desk, three cells
	# a chair facing the room (south-west), its back on the far side
	out.append(_box(1.65, 2.35, 2.6, 2.75, 0, n("chair_back"), WOOD, 2.35 + 2.75))
	out.append(_box(1.65, 2.35, 2.65, 3.35, 0, n("seat"), WOOD))
	out.append_array(_couch(1, 6, cells("couch_cells")))
	out.append_array(_couch(6, 3, cells("couch3_cells")))
	var bc := cells("bench_cells")  # a bench, no back
	out.append(_box(7.55, 8.45 + bc - 1, 7.7, 8.3, 0, n("bench_seat"), WOOD))
	out.append(_box(10.55, 11.45, -0.45, 1.45, 0, n("bed"), Color("#7a7f8f")))  # the bed, 1x2
	out.append(_box(10.55, 11.45, -0.5, -0.35, 0, n("headboard"), WOOD, 11.45 - 0.35))
	out.append(_box(3.65, 4.35, 7.65, 8.35, 0, n("table"), WOOD))
	# Tally seated on the small couch; Vellum lying along the long one and sitting by the table
	var ts := tally_seat()
	out.append_array(_seated(ts, n("couch_seat"), TALLY, seats()[ts]["key"] + 0.01))
	var c3 := cells("couch3_cells")
	var len := n("cat_length") / AXIS_PX
	var mid := 6.0 + (c3 - 1) / 2.0
	out.append(_box(mid - len / 2, mid + len / 2, 3.0, 3.25, n("couch_seat"), n("couch_seat") + n("cat_lying"), CAT, 6.45 + c3 - 1 + 3.45 + 0.01))
	out.append(_box(5.9, 6.1, 7.75, 8.25, 0, n("cat") * 0.75, CAT))  # sitting: body
	out.append(_box(5.93, 6.07, 8.05, 8.2, n("cat") * 0.75, n("cat"), CAT, 6.07 + 8.25 + 0.01))  # head
	# the player: standing, or seated on a seat
	var here := Vector2i(me["x"], me["y"])
	var s: Dictionary = seats()
	if s.has(here) and not me["moving"]:
		out.append_array(_seated(here, s[here]["h"], PERSON, s[here]["key"] + 0.02))
	else:
		out.append_array(_standing(me["rx"], me["ry"], PERSON))
	out.append({"sprite": Vector2(9, 5), "key": 14.2})  # today's Tally sprite, for comparison
	return out


func _couch(x: int, y: int, count: int) -> Array:
	var x0 := x - 0.45
	var x1 := x + count - 1 + 0.45
	var key := x1 + y + 0.45
	return [
		_box(x0, x1, y - 0.5, y - 0.3, 0, n("couch_back"), SOFT, x1 + y - 0.3),
		_box(x0, x1, y - 0.4, y + 0.45, 0, n("couch_seat"), SOFT, key),
		_box(x0, x0 + 0.14, y - 0.4, y + 0.45, 0, n("couch_arm"), SOFT, key + 0.001),
		_box(x1 - 0.14, x1, y - 0.4, y + 0.45, 0, n("couch_arm"), SOFT, key + 0.03),
	]


func _standing(x: float, y: float, c: Color) -> Array:
	var head := n("head")
	var top := n("figure")
	var key := x + y + 0.3
	return [_box(x - 0.14, x + 0.14, y - 0.14, y + 0.14, 0, top - head, c, key),
		_box(x - 0.085, x + 0.085, y - 0.085, y + 0.085, top - head, top, c.lightened(0.15), key + 0.001)]


## Seated facing south-west (+y): thighs forward over the seat, shins to the floor, torso and head
## figure_seated above the seat.
func _seated(cell: Vector2i, seat: float, c: Color, key: float) -> Array:
	var x := float(cell.x)
	var y := float(cell.y)
	var head := n("head")
	var top := seat + n("figure_seated")
	return [_box(x - 0.13, x + 0.13, y + 0.22, y + 0.36, 0, seat + 2, c.darkened(0.2), key),
		_box(x - 0.14, x + 0.14, y - 0.05, y + 0.36, seat, seat + 5, c.darkened(0.1), key + 0.001),
		_box(x - 0.14, x + 0.14, y - 0.2, y + 0.04, seat, top - head, c, key + 0.002),
		_box(x - 0.085, x + 0.085, y - 0.16, y + 0.01, top - head, top, c.lightened(0.15), key + 0.003)]


# ---------- drawing ----------

func _offset() -> Vector2:
	var centre := View.to_screen(W / 2.0 - 1.0, H / 2.0 - 1.0) - Vector2(0, 20)
	return (size / 2.0 - centre * zoom).round()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#141416"))
	draw_set_transform(_offset(), 0.0, Vector2(zoom, zoom))
	for y in H:
		for x in W:
			var at := View.to_screen(x, y)
			var col: Color = FLOOR[(x + y) % 2]
			if x == DOOR_X and y == 0:
				col = col.lightened(0.05)
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -16), at + Vector2(32, 0), at + Vector2(0, 16), at + Vector2(-32, 0)]), col)
	for c in seats():  # a seat per cell: a small mark on each
		var at := View.to_screen(c.x, c.y)
		draw_circle(at + Vector2(0, 9), 1.5, Color("#e0a43a"))
	var all := pieces()
	all.sort_custom(func(a, b): return a["key"] < b["key"])
	for p in all:
		if p.has("sprite"):
			_draw_sprite(p["sprite"])
		else:
			_draw_box(p["b"], p["c"])
	draw_set_transform(Vector2.ZERO)


func _draw_box(b: Array, c: Color) -> void:
	var x0: float = b[0]
	var x1: float = b[1]
	var y0: float = b[2]
	var y1: float = b[3]
	var up0 := Vector2(0, -float(b[4]))
	var up1 := Vector2(0, -float(b[5]))
	var T := View.to_screen(x0, y0)
	var R := View.to_screen(x1, y0)
	var B := View.to_screen(x1, y1)
	var L := View.to_screen(x0, y1)
	draw_colored_polygon(PackedVector2Array([L + up0, B + up0, B + up1, L + up1]), c.darkened(0.25))
	draw_colored_polygon(PackedVector2Array([B + up0, R + up0, R + up1, B + up1]), c.darkened(0.45))
	draw_colored_polygon(PackedVector2Array([T + up1, R + up1, B + up1, L + up1]), c.lightened(0.1))


func _draw_sprite(cell: Vector2) -> void:
	if _tally_tex == null:
		return
	var at := View.to_screen(cell.x, cell.y)
	draw_texture(_tally_tex, (at - Vector2(_tally_tex.get_width() / 2.0, _tally_tex.get_height() - 1)).round())


# ---------- walking and keys ----------

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var was := Vector2(me["rx"], me["ry"])
	_glide(delta)
	if not me["moving"]:
		for key in Walking.KEYS:
			if Input.is_key_pressed(key):
				var d: Vector2i = Walking.KEYS[key]
				var to := Vector2i(me["x"], me["y"]) + d
				if walkable(to):
					me["x"] = to.x
					me["y"] = to.y
					me["moving"] = true
				break
	if Vector2(me["rx"], me["ry"]) != was or me["moving"]:
		queue_redraw()


## A steady glide, one cell per STEP_MS (as Walking.glide in #154).
func _glide(delta: float) -> void:
	var at := Vector2(me["rx"], me["ry"])
	var to := Vector2(me["x"], me["y"])
	at = at.move_toward(to, delta * 1000.0 / STEP_MS)
	me["rx"] = at.x
	me["ry"] = at.y
	me["moving"] = at != to


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_TAB:
			use("now" if set_name == "proposed" else "proposed")
		KEY_1:
			zoom = 1.0
			use(set_name)
		KEY_2:
			zoom = 1.5
			use(set_name)
		KEY_F5:
			load_guide()
		_:
			return
	get_viewport().set_input_as_handled()
