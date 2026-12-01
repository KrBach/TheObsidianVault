extends RefCounted
## The right-click menu: what you can do with a spot. A port of ctxOptions and describe() in
## web/js/main.js (keep them in step). Returns {head, opts: [[label, action, cell]]}; main.gd carries
## the actions out. A shelf says what is on it (world/shelves.gd), a note in the graph room its links.

const Walking := preload("res://world/walking.gd")
const Shelves := preload("res://world/shelves.gd")


## The menu for `cell`, or {} off the map.
static func options(view: Node2D, cell: Vector2i) -> Dictionary:
	var w: Dictionary = view.world
	var t := Walking.tile_at(w, cell.x, cell.y)
	if t.is_empty():
		return {}
	var id: String = view.id_at(cell.x, cell.y)
	var p: Dictionary = view.player
	var tally_cell := Vector2i(view.tally["x"], view.tally["y"])
	var here: bool = Vector2i(p["x"], p["y"]) == cell
	var occupied := tally_cell == cell
	var opts := []
	var head := ""
	var res = view.residents
	if res and Vector2i(res.cat["x"], res.cat["y"]) == cell:  # Vellum: tended through the server (cat.py)
		var n: String = res.cat_name
		var o := [["Look at %s" % n, "look_cat", cell], ["Pet %s" % n, "cat:pet", cell], ["Feed %s" % n, "cat:feed", cell],
				["Play with %s (the quill on a string)" % n, "cat:play", cell], ["Call %s (\"pspsps\")" % n, "cat:call", cell]]
		return {"head": n, "opts": o}
	if res and not res.brass["hidden"] and Vector2i(res.brass["x"], res.brass["y"]) == cell:
		return {"head": "Brass", "opts": [["Look at Brass", "look_brass", cell]]}
	if occupied:
		head = "Tally"
		opts.append(["Talk to Tally", "talk", cell])
		opts.append(["Look at Tally", "look_tally", cell])
	elif here:
		head = "You"
	else:
		head = describe(view, cell) if "shelf" in id else str(t.get("name", id))
	if not occupied and (t.has("desc") or "shelf" in id):
		opts.append(["Inspect %s" % the_name(t, id), "inspect", cell])
	if id == "bell":
		opts.append(["Ring the bell", "walk", cell])
	if id == "notice_board":
		opts.append(["Read the notice board", "board", cell])
	var desk: Array = w.get("tally", [])
	if id.begins_with("desk") and desk.size() == 2 and tally_cell == Vector2i(desk[0], desk[1]):
		opts.append(["Talk to Tally across the desk", "talk", tally_cell])
	if not here and not occupied and not t.get("solid", false):
		opts.append(["Walk here", "walk", cell])
	var room: Dictionary = view.room_at(cell.x, cell.y)
	var mine: Dictionary = view.room_at(p["x"], p["y"])
	var look := "Look around"
	if not room.is_empty():
		look = "Look around the room" if room == mine else "Look around %s" % room.get("name", "")
	opts.append([look, "look_room", cell])
	return {"head": head, "opts": opts}


## "the bell", but "Tally's desk" and names that already start with "the" as they are.
static func the_name(t: Dictionary, id: String) -> String:
	var name := str(t.get("name", id))
	return name if name.to_lower().begins_with("the ") or name.to_lower().begins_with("tally's ") else "the " + name


## What you learn by inspecting a spot.
static func describe(view: Node2D, cell: Vector2i) -> String:
	var t := Walking.tile_at(view.world, cell.x, cell.y)
	if t.is_empty():
		return ""
	var id: String = view.id_at(cell.x, cell.y)
	if id in ["shelf", "archive_shelf"]:
		return Shelves.describe(view.world, Shelves.label(view.world), cell.x, cell.y)
	if id == "graph_node":
		var note := Shelves.graph_note(view.world, cell.x, cell.y)
		if note != "":
			return note
	var name := str(t.get("name", ""))
	name = name.substr(0, 1).to_upper() + name.substr(1)
	return "%s. %s" % [name, t["desc"]] if t.has("desc") else name


static func look_around(view: Node2D, cell: Vector2i) -> String:
	var room: Dictionary = view.room_at(cell.x, cell.y)
	if room.is_empty():
		return "The vault."
	return "%s. %s" % [room.get("name", ""), room.get("desc", "")] if room.has("desc") else str(room.get("name", ""))
