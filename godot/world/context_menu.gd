extends RefCounted
## The right-click menu: what you can do with a spot. A port of ctxOptions and describe() in
## the old browser client's main.js. Returns {head, opts: [[label, action, cell]]}; main.gd carries
## the actions out. Sitting and lying: "rest:sit", "rest:lie", "rest:walk" (rest_at) and "get_up". A
## shelf says what is on it (world/shelves.gd), a note in the graph room its links.

const Walking := preload("res://world/walking.gd")
const Poses := preload("res://world/poses.gd")
const Shelves := preload("res://world/shelves.gd")
const POSE_VERB := {"sit": "Sit", "lie": "Lie down", "walk": "Walk"}

## Seconds after a piece's rare frames began in which inspecting it still says so (tiles' descStir).
const STIR_FRESH := 30.0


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
	if res and Vector2i(res.cat["x"], res.cat["y"]) == cell:  # Vellum: the word parser does the rest (vellum.py)
		var n: String = res.cat_name
		return {"head": n, "opts": [["Look at %s" % n, "look_cat", cell], ["Interact with %s…" % n, "interact:cat", cell]]}
	var g: Dictionary = view.ghost
	if not g.is_empty() and int(g.get("level", 0)) == view.shown and Vector2i(g["x"], g["y"]) == cell:  # the ghost test bench
		return {"head": "a ghost", "opts": [["Look at the ghost", "look_ghost", cell], ["Interact with the ghost…", "interact:ghost", cell], ["Reputation…", "ghost_panel", cell]]}
	if res and not res.imp["hidden"] and Vector2i(res.imp["x"], res.imp["y"]) == cell:
		return {"head": "an imp", "opts": [["Look at the imp", "look_imp", cell]]}
	if res and not res.brass["hidden"] and Vector2i(res.brass["x"], res.brass["y"]) == cell:
		return {"head": "Brass", "opts": [["Look at Brass", "look_brass", cell]]}
	if occupied:
		head = "Tally"
		opts.append(["Talk to Tally", "talk", cell])
		opts.append(["Look at Tally", "look_tally", cell])
	elif here:
		var pose: Dictionary = p.get("pose", {}) if p.get("pose") is Dictionary else {}
		head = "You, %s" % Poses.POSE_WORD.get(pose["how"], pose["how"]) if not pose.is_empty() else "You"
		if not pose.is_empty():
			opts.append(["Get up", "get_up", cell])
	else:
		head = describe(view, cell) if "shelf" in id else str(t.get("name", id))
	var painting: Dictionary = view.painting_at(cell) if view.has_method("painting_at") else {}
	if not painting.is_empty():  # Tally's painting heads the menu over its wall, on any floor
		head = "A painting: '%s'" % painting.get("caption", "")
		opts.append(["Look at the painting", "painting", cell])
	if not occupied and (t.has("desc") or "shelf" in id or _on_text(view, cell) != ""):
		opts.append(["Inspect %s" % ("the painting" if not painting.is_empty() else the_name(t, id)), "inspect", cell])
	if id == "bell":
		opts.append(["Ring the bell", "bell", cell])
	if id == "notice_board":
		opts.append(["Read the notice board", "board", cell])
	var desk: Array = w.get("tally", [])
	if id.begins_with("desk") and desk.size() == 2 and tally_cell == Vector2i(desk[0], desk[1]):
		opts.append(["Talk to Tally across the desk", "talk", tally_cell])
	var have: String = str(p["pose"]["how"]) if here and p.get("pose") is Dictionary and not p["pose"].is_empty() else ""
	if t.get("use") is Dictionary and not occupied:
		for how in t["use"].get("poses", []):
			if have == how:
				continue
			opts.append(["%s %s %s" % [POSE_VERB.get(how, how), "in" if id == "hammock" else "on", the_name(t, id)], "rest:" + str(how), cell])
	elif not occupied and Poses.can_pose(w, cell.x, cell.y, "sit"):
		if have != "sit":
			opts.append(["Sit down here" if here else "Sit on the floor there", "rest:sit", cell])
		if have != "lie":
			opts.append(["Lie down here" if here else "Lie down there", "rest:lie", cell])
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
		return Shelves.describe(view.world, Shelves.label(view.world), cell.x, cell.y) + _on_text(view, cell)
	if id == "graph_node":
		var note := Shelves.graph_note(view.world, cell.x, cell.y)
		if note != "":
			return note
	if view.has_method("painting_at") and not view.painting_at(cell).is_empty():  # Tally's painting on this wall
		var p: Dictionary = view.painting_at(cell)
		return "A painting: '%s', painted %s." % [p.get("caption", ""), p.get("date", "")]
	var name := str(t.get("name", ""))
	name = name.substr(0, 1).to_upper() + name.substr(1)
	var text := "%s. %s" % [name, t["desc"]] if t.has("desc") else name
	text += _on_text(view, cell)
	# a moving piece's own line, while what it did now and then is still fresh (the curtain stirred)
	if t.has("descStir") and view.has_method("since_rare") and view.since_rare(cell) < STIR_FRESH:
		text += " " + str(t["descStir"])
	return text


## " On it: a small scrying orb. <its desc>" for what stands on the piece of furniture at `cell`: on
## any of its cells (the map table is 18), or "".
static func _on_text(view: Node2D, cell: Vector2i) -> String:
	if not view.has_method("on_at"):
		return ""
	var cells: Array = view.piece_cells(cell) if view.has_method("piece_cells") else [cell]
	var parts := []
	for c in cells:
		var id: String = view.on_at(c)
		if id == "":
			continue
		var t: Dictionary = view.world.get("tiles", {}).get(id, {})
		var what := str(t.get("name", id))
		parts.append("%s %s%s" % ["an" if what.substr(0, 1) in ["a", "e", "i", "o", "u"] else "a", what,
				(". " + str(t["desc"]).trim_suffix(".")) if t.has("desc") and cells.size() == 1 else ""])
	return "" if parts.is_empty() else " On it: %s." % "; ".join(parts)


static func look_around(view: Node2D, cell: Vector2i) -> String:
	var room: Dictionary = view.room_at(cell.x, cell.y)
	if room.is_empty():
		return "The vault."
	return "%s. %s" % [room.get("name", ""), room.get("desc", "")] if room.has("desc") else str(room.get("name", ""))
