extends Node2D
## Draws the vault from /api/world, in world pixels (zoom 1; the window's whole-step scaling and the
## camera do the rest). Follows web/js/iso.js: floors first, then flat things on them, then everything
## that stands up, back to front by footprint (view.gd).
##
## Art comes from the game's web/ folder, as the browser loads it: drop-in sprites from web/assets/
## (docs/tile-spec.md, the files listed in world.assets) win over a tile's `iso.sprite`. A tile with
## neither is a shaded placeholder box from its iso `h`, `f` and `color`; the browser's hand-drawn
## shapes come later (docs/godot-plan.md). No room lighting yet: everything is drawn at full light.

const View := preload("res://world/view.gd")
const Palette := preload("res://world/palette.gd")
const TH := 32
## Flat things are drawn with the floor; only things that stand up are depth-sorted (as in iso.js).
const FLAT := ["floor", "glint", "inlay", "door", "edge", "mat", "papers", "pool", "stairs"]
const MAX_VARIANTS := 9
const BASE_WEIGHT := 3  # the plain floor.png is this many times as common as each _vN file

var world := {}
var web_dir := ""
var _tex := {}  # path under web/ -> Texture2D, or null when it would not load
var _order := []  # the standing items, back to front (rebuilt when the world changes)


func set_world(w: Dictionary, web: String) -> void:
	world = w
	web_dir = web
	_tex.clear()
	_order = _standing_order()
	queue_redraw()


func spawn_cell() -> Vector2:
	var s = world.get("spawn", [0, 0])
	return Vector2(s[0], s[1])


# ---------- art ----------

func texture(rel: String) -> Texture2D:
	if rel == "":
		return null
	if not _tex.has(rel):
		var img := Image.load_from_file(web_dir.path_join(rel)) if FileAccess.file_exists(web_dir.path_join(rel)) else null
		_tex[rel] = ImageTexture.create_from_image(img) if img else null
	return _tex[rel]


## The drop-in file from web/assets/ for a tile id, if the world lists one.
func asset(id: String) -> Texture2D:
	var name := id + ".png"
	return texture("assets/" + name) if name in world.get("assets", []) else null


## A tile's sprite: its drop-in asset, else its iso.sprite. [texture, is_asset]
func sprite_for(id: String) -> Array:
	var a := asset(id)
	if a:
		return [a, true]
	var iso := iso_of(id)
	return [texture(str(iso.get("sprite", ""))), false]


## The floor art at (x, y): a drop-in floor.png with its _vN variety picked by position, else the
## tile's iso.variants, else its sprite.
func floor_at(x: int, y: int) -> Texture2D:
	var base := asset("floor")
	if base:
		var list := []
		for i in BASE_WEIGHT:
			list.append(base)
		for n in range(1, MAX_VARIANTS + 1):
			var v := asset("floor_v%d" % n)
			if v:
				list.append(v)
		return list[int(floor(Palette.cell_hash(x, y) * list.size())) % list.size()]
	var variants: Array = iso_of("floor").get("variants", [])
	if not variants.is_empty():
		var t := texture(variants[int(floor(Palette.cell_hash(x, y) * variants.size())) % variants.size()])
		if t:
			return t
	return sprite_for("floor")[0]


func iso_of(id: String) -> Dictionary:
	return world.get("tiles", {}).get(id, {}).get("iso", {"shape": "floor", "color": "glass"})


func id_at(x: int, y: int) -> String:
	var row: String = world["map"][y]
	return world.get("legend", {}).get(row[x], "")


# ---------- drawing ----------

func _draw() -> void:
	if world.is_empty():
		return
	var map: Array = world["map"]
	for y in map.size():
		for x in String(map[y]).length():
			var id := id_at(x, y)
			if id == "":
				continue
			var iso := iso_of(id)
			if iso.get("shape") == "block":
				continue
			_draw_floor(x, y, id, iso)
			var shape: String = str(iso.get("shape", ""))
			if shape in FLAT and shape not in ["floor", "inlay", "glint"]:
				_draw_flat(x, y, id, iso)
	for item in _order:
		for cell in item["cells"]:
			_draw_standing(cell.x, cell.y, id_at(cell.x, cell.y))


func _draw_floor(x: int, y: int, id: String, iso: Dictionary) -> void:
	var at := View.to_screen(x, y)
	var shape: String = str(iso.get("shape", ""))
	var tex: Texture2D = null
	if shape == "inlay":
		tex = sprite_for(id)[0]
	elif shape == "glint":
		tex = sprite_for("floor_glint")[0]
	if tex == null:
		tex = floor_at(x, y)
	# a slight per-tile difference in brightness, so the floor never looks stamped (as iso.js)
	var k := 0.93 + 0.14 * Palette.cell_hash(x * 3 + 1, y * 7 + 2)
	if tex:
		draw_texture(tex, at - tex.get_size() / 2.0, Color(k, k, k))
		return
	var base := Palette.col(iso.get("floor", "glass"))
	_diamond(at, 1.0, base * (0.85 + Palette.cell_hash(x, y) * 0.3))


func _draw_flat(x: int, y: int, id: String, iso: Dictionary) -> void:
	var s := sprite_for(id)
	if s[0]:
		_draw_sprite(s[0], at_anchor(id, s), View.to_screen(x, y))
		return
	# placeholder: a smaller diamond in the tile's colour (doors, mats, papers, the pool, stairs)
	_diamond(View.to_screen(x, y), 0.8, Palette.col(iso.get("color", "iron")))


func _draw_standing(x: int, y: int, id: String) -> void:
	var iso := iso_of(id)
	var hide_for: String = str(iso.get("hideWhenSprite", ""))
	if hide_for != "" and sprite_for(hide_for)[0]:
		return  # part of a bigger object whose sprite is drawn on another cell (the desk's ends)
	var at := View.to_screen(x, y)
	var s := sprite_for(id)
	if s[0]:
		_draw_sprite(s[0], at_anchor(id, s), at)
		return
	var h := float(iso.get("h", 0))
	var f := 1.0 if iso.get("shape") == "block" else float(iso.get("f", 0.6))
	_box(at, f, h, Palette.col(iso.get("color", "iron")))


## The point in a sprite placed on the tile's diamond centre, and its scale: [anchor, scale]. Drop-in
## files use the spec's anchor at scale 1; an iso.sprite may set its own.
func at_anchor(id: String, s: Array) -> Array:
	var tex: Texture2D = s[0]
	var default := Vector2(tex.get_width() / 2.0, tex.get_height() - TH / 2.0)
	if s[1]:
		return [default, 1.0]
	var iso := iso_of(id)
	var a = iso.get("anchor")
	return [Vector2(a[0], a[1]) if a is Array else default, float(iso.get("scale", 1.0))]


func _draw_sprite(tex: Texture2D, anchor_scale: Array, at: Vector2) -> void:
	var k: float = anchor_scale[1]
	var a: Vector2 = anchor_scale[0]
	draw_texture_rect(tex, Rect2(at - a * k, tex.get_size() * k), false)


func _diamond(c: Vector2, f: float, colour: Color) -> void:
	var w := View.TW * f / 2.0
	var h := View.TH * f / 2.0
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -h), c + Vector2(w, 0), c + Vector2(0, h), c + Vector2(-w, 0)]), colour)


## An upright box on the tile: south-west face, south-east face and top, shaded as iso.js box().
func _box(c: Vector2, f: float, height: float, base: Color) -> void:
	var w := View.TW * f
	var h := View.TH * f
	var L := c + Vector2(-w / 2, 0)
	var R := c + Vector2(w / 2, 0)
	var B := c + Vector2(0, h / 2)
	var up := Vector2(0, -height)
	draw_colored_polygon(PackedVector2Array([L, B, B + up, L + up]), _shade(base, 0.8))
	draw_colored_polygon(PackedVector2Array([B, R, R + up, B + up]), _shade(base, 0.55))
	_diamond(c + up, f, _shade(base, 1.25))


static func _shade(c: Color, k: float) -> Color:
	return Color(minf(c.r * k, 1), minf(c.g * k, 1), minf(c.b * k, 1), c.a)


## Everything that stands up, back to front: furniture by its whole footprint (view.gd).
func _standing_order() -> Array:
	var map: Array = world.get("map", [])
	var legend: Dictionary = world.get("legend", {})
	var groups := View.footprints(map, legend, func(id): return str(world.get("tiles", {}).get(id, {}).get("iso", {}).get("footprint", "")))
	var items := []
	var seen := []
	for y in map.size():
		for x in String(map[y]).length():
			var id: String = legend.get(String(map[y])[x], "")
			if id == "" or str(iso_of(id).get("shape", "")) in FLAT:
				continue
			var key := "%d,%d" % [x, y]
			if groups.has(key):
				var box: Dictionary = groups[key]
				if seen.has(box):
					continue
				seen.append(box)
				items.append({"depth": box["x0"] + box["y0"], "x": box["x0"], "group": true, "box": box, "cells": box["cells"]})
			else:
				items.append({"depth": x + y, "x": x, "box": View.cell_box(x, y), "cells": [Vector2i(x, y)]})
	return View.depth_order(items)
