extends RefCounted
## The isometric view's geometry: a port of web/js/view.js (keep the two in step). Screen <-> grid
## mapping, whole-step zoom, and depth sorting by footprint.
##
## Footprints: furniture spanning several cells (the map table, a run of shelves, the desk and its two
## ends, the fireplace and its cheeks) sorts as one box covering all its cells. A tile joins one when its
## `iso.footprint` names a group: touching cells whose tiles name the same group are one object.

const TW := 64  # tile width on screen (diamond)
const TH := 32  # tile height on screen
const ZOOMS := [1, 2, 3, 4]
const EPS := 1e-9


## Whole-step zoom for a window of w x h pixels: about 960x540 of view per step.
static func default_zoom(w: float, h: float) -> int:
	return clamp_zoom(floori(min(w / 960.0, h / 540.0)))


static func clamp_zoom(z) -> int:
	return clampi(roundi(float(z)), ZOOMS[0], ZOOMS[-1])


## grid -> world pixels (centre of the tile's diamond), at zoom 1
static func to_screen(x: float, y: float) -> Vector2:
	return Vector2((x - y) * (TW / 2.0), (x + y) * (TH / 2.0))


## world pixel (zoom 1) -> the grid cell whose diamond holds it
static func pick_cell(world: Vector2) -> Vector2i:
	var a := world.x / (TW / 2.0)
	var b := world.y / (TH / 2.0)
	return Vector2i(roundi((a + b) / 2.0), roundi((b - a) / 2.0))


## Groups of touching cells whose tiles share a footprint name: "x,y" -> box, where box is
## {x0, y0, x1, y1, cells} covering cells x0..x1-1, y0..y1-1. Cells with no footprint are left out.
## `footprint_of` maps a tile id to its footprint name ("" for none).
static func footprints(map: Array, legend: Dictionary, footprint_of: Callable) -> Dictionary:
	var out := {}
	for y in map.size():
		var row: String = map[y]
		for x in row.length():
			var key := "%d,%d" % [x, y]
			var name: String = footprint_of.call(legend.get(row[x], ""))
			if name == "" or out.has(key):
				continue
			var box := {"x0": x, "y0": y, "x1": x + 1, "y1": y + 1, "cells": []}
			var todo := [Vector2i(x, y)]
			out[key] = box
			while not todo.is_empty():
				var c: Vector2i = todo.pop_back()
				box["cells"].append(c)
				box["x0"] = mini(box["x0"], c.x)
				box["y0"] = mini(box["y0"], c.y)
				box["x1"] = maxi(box["x1"], c.x + 1)
				box["y1"] = maxi(box["y1"], c.y + 1)
				for n in [Vector2i(c.x + 1, c.y), Vector2i(c.x - 1, c.y), Vector2i(c.x, c.y + 1), Vector2i(c.x, c.y - 1)]:
					var k := "%d,%d" % [n.x, n.y]
					if out.has(k) or n.y < 0 or n.y >= map.size() or n.x < 0 or n.x >= String(map[n.y]).length():
						continue
					if footprint_of.call(legend.get(String(map[n.y])[n.x], "")) != name:
						continue
					out[k] = box
					todo.append(n)
			box["cells"].sort_custom(func(a, b): return a.x + a.y < b.x + b.y or (a.x + a.y == b.x + b.y and a.x < b.x))
	return out


## A box for something on one cell, or a figure at a fractional position.
static func cell_box(x: float, y: float) -> Dictionary:
	return {"x0": x, "y0": y, "x1": x + 1, "y1": y + 1}


## Their columns on screen do not overlap (so the order between them does not show).
static func side_by_side(a: Dictionary, b: Dictionary) -> bool:
	return (a["x1"] - a["y0"]) <= (b["x0"] - b["y1"]) or (b["x1"] - b["y0"]) <= (a["x0"] - a["y1"])


static func _inside(p: Dictionary, q: Dictionary) -> bool:
	return p["x0"] >= q["x0"] and p["x1"] <= q["x1"] + EPS and p["y0"] >= q["y0"] and p["y1"] <= q["y1"] + EPS


## a has to be drawn before b. Boxes are half-open; a figure inside a piece of furniture's footprint is
## sitting or lying on it, so the furniture goes first.
static func draws_before(a: Dictionary, b: Dictionary) -> bool:
	var A: Dictionary = a["box"]
	var B: Dictionary = b["box"]
	if b.get("figure", false) and not a.get("figure", false) and a.get("group", false) and _inside(B, A):
		return true
	if a.get("figure", false) and not b.get("figure", false) and b.get("group", false) and _inside(A, B):
		return false
	if side_by_side(A, B):
		return false
	var a_behind: bool = A["x1"] <= B["x0"] + EPS or A["y1"] <= B["y0"] + EPS
	var b_behind: bool = B["x1"] <= A["x0"] + EPS or B["y1"] <= A["y0"] + EPS
	return a_behind and not b_behind


## Back to front. Items: {depth, x, box, group?, figure?}. Everything starts in depth order (x + y);
## then each piece of furniture with a footprint, and after them each figure, moves to the nearest
## place after everything it stands in front of and before everything it stands behind.
static func depth_order(items: Array) -> Array:
	var list := items.duplicate()
	# a stable sort by (depth, x): the original index breaks ties, as Array.sort in JS keeps them
	var indexed := []
	for i in list.size():
		indexed.append([list[i], i])
	indexed.sort_custom(func(a, b):
		var p: Dictionary = a[0]
		var q: Dictionary = b[0]
		if p["depth"] != q["depth"]:
			return p["depth"] < q["depth"]
		if p["x"] != q["x"]:
			return p["x"] < q["x"]
		return a[1] < b[1])
	list = indexed.map(func(e): return e[0])
	var movers := list.filter(func(i): return i.get("group", false)) + list.filter(func(i): return i.get("figure", false))
	for s in movers:
		place_among(list, s)
	return list


## Move s within list (already holding it) to satisfy its before/after constraints.
static func place_among(list: Array, s: Dictionary) -> int:
	var at := list.find(s)
	list.remove_at(at)
	var lo := -1
	var hi := list.size()
	for i in list.size():
		var o: Dictionary = list[i]
		if draws_before(o, s):
			lo = maxi(lo, i)
		elif draws_before(s, o):
			hi = mini(hi, i)
	var pos := mini(maxi(at, lo + 1), hi) if lo < hi else at
	list.insert(pos, s)
	return pos
