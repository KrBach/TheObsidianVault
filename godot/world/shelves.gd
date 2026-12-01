extends RefCounted
## What is on the shelves: a port of labelShelves, describe and listText in web/js/main.js (keep them
## in step). For the owner the server has matched shelves to the real vault already (vault_rooms.py,
## the world's `vault_shelves`); otherwise neighbouring shelf cells in a row make one shelf, labelled
## with the vault's theme folders (`shelves`), the Scriptorium's with the outputs folder, the
## Archive's with archive/.

const Walking := preload("res://world/walking.gd")
const LIST_MAX := 25


static func _room_id(w: Dictionary, x: int, y: int) -> String:
	for r in w.get("rooms", []):
		var rect: Array = r.get("rect", [0, 0, 0, 0])
		if x >= rect[0] and x < rect[0] + rect[2] and y >= rect[1] and y < rect[1] + rect[3]:
			return str(r.get("id", ""))
	return ""


## "x,y" -> {label, notes, kb, list}: every shelf cell's shelf.
static func label(w: Dictionary) -> Dictionary:
	var at := {}
	var real = w.get("vault_shelves")
	if real is Dictionary:
		for key in real.get("at", {}):
			at[key] = real["shelves"][int(real["at"][key])]
	var shelves: Array = w.get("shelves", [])
	var themes := shelves.filter(func(s): return str(s.get("name")) not in ["archive", "templates"] and not "output" in str(s.get("name")).to_lower())
	var archive = null
	var outputs = null
	for s in shelves:
		if s.get("name") == "archive":
			archive = s
		if "output" in str(s.get("name")).to_lower() and outputs == null:
			outputs = s
	var map: Array = w.get("map", [])
	var legend: Dictionary = w.get("legend", {})
	var n := 0
	for y in map.size():
		var row := String(map[y])
		for x in row.length():
			var id := str(legend.get(row[x], ""))
			if id not in ["shelf", "archive_shelf"] or at.has("%d,%d" % [x, y]):
				continue
			var info := {}
			if id == "shelf" and _room_id(w, x, y) == "scriptorium":  # what has been written up
				info = {"label": outputs["name"], "notes": outputs.get("notes", 0)} if outputs != null else {"label": "finished pages", "notes": 0}
			elif id == "shelf":
				info = {"label": themes[n]["name"], "notes": themes[n].get("notes", 0)} if n < themes.size() else {"label": "an empty shelf", "notes": 0}
				n += 1
			else:
				info = {"label": "archive", "notes": archive.get("notes", 0) if archive != null else 0}
			var xx := x
			while xx < row.length() and row[xx] == row[x]:
				at["%d,%d" % [xx, y]] = info
				xx += 1
	return at


## "a, b and 3 more" past LIST_MAX.
static func list_text(xs: Array) -> String:
	if xs.size() > LIST_MAX:
		return "%s and %d more" % [", ".join(xs.slice(0, LIST_MAX).map(func(v): return str(v))), xs.size() - LIST_MAX]
	return ", ".join(xs.map(func(v): return str(v)))


## "shelf: games (12 notes). On it: chess, go, …", or the tile's name when the shelf is unknown.
static func describe(w: Dictionary, at: Dictionary, x: int, y: int) -> String:
	var name := str(Walking.tile_at(w, x, y).get("name", "shelf"))
	var s = at.get("%d,%d" % [x, y])
	if not s is Dictionary:
		return name
	var head := "%s: %s" % [name, s.get("label", "")]
	if int(s.get("notes", 0)) > 0:
		head += " (%d notes)" % int(s["notes"])
	elif int(s.get("kb", 0)) > 0:
		head += " (%d KB)" % int(s["kb"])
	var list: Array = s.get("list", []) if s.get("list") is Array else []
	return "%s. On it: %s." % [head, list_text(list)] if not list.is_empty() else head


## A note on the graph room's floor: "A note: X. Linked with Y, Z." (main.js describe).
static func graph_note(w: Dictionary, x: int, y: int) -> String:
	var node = w.get("graph", {}).get("nodes", {}).get("%d,%d" % [x, y]) if w.get("graph") is Dictionary else null
	if not node is Dictionary:
		return ""
	var links: Array = node.get("links", [])
	return "A note: %s.%s" % [node.get("name", ""), " Linked with %s." % list_text(links) if not links.is_empty() else " No links to the other notes here."]
