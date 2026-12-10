extends RefCounted
## Wall pieces by their neighbours: a port of wallVariant, wallChain and wallVariants in
## the old browser client's sprites.js (docs/tile-spec.md "Wall variants"). The map keeps one wall
## tile; each wall cell draws the file for its shape when there is one:
##   N = (x, y-1) up-right    E = (x+1, y) down-right    S = (x, y+1) down-left    W = (x-1, y) up-left
## A neighbour that is a wall or a door joins the wall; a door is a gap in a wall line, not its end.

const VARIANTS := ["wall_left", "wall_right", "wall_left_door", "wall_right_door",
	"wall_corner_inner", "wall_corner_outer", "wall_corner_left", "wall_corner_right",
	"wall_end", "wall_pillar", "wall_tee_ne", "wall_tee_se", "wall_tee_sw", "wall_tee_nw", "wall_cross"]
const JOINS := ["wall", "door", "window"]  # a window is a piece of wall with glass in it
const CORNERS := {"ES": "wall_corner_inner", "NW": "wall_corner_outer", "EN": "wall_corner_left", "SW": "wall_corner_right"}
const SCREEN := {"N": "ne", "E": "se", "S": "sw", "W": "nw"}
const OPPOSITE := {"N": "S", "S": "N", "E": "W", "W": "E"}


## The variant name for the wall at (x, y).
static func variant(map: Array, legend: Dictionary, x: int, y: int) -> String:
	var at := func(cx: int, cy: int):
		return legend.get(String(map[cy])[cx]) if cy >= 0 and cy < map.size() and cx >= 0 and cx < String(map[cy]).length() else null
	var near := {"N": at.call(x, y - 1), "E": at.call(x + 1, y), "S": at.call(x, y + 1), "W": at.call(x - 1, y)}
	var keys := ["E", "N", "S", "W"]  # sorted, as the browser's arms string
	var arms := ""
	for k in keys:
		if near[k] in JOINS:
			arms += k
	match arms.length():
		0:
			return "wall_pillar"
		1:
			return "wall_end"
		2:
			if arms == "EW":
				return "wall_right_door" if near["E"] == "door" or near["W"] == "door" else "wall_right"
			if arms == "NS":
				return "wall_left_door" if near["N"] == "door" or near["S"] == "door" else "wall_left"
			return CORNERS[arms]
		3:
			for k in ["E", "N", "S", "W"]:
				if not k in arms:
					return "wall_tee_" + SCREEN[OPPOSITE[k]]
	return "wall_cross"


## Whether the jamb at (x, y) is drawn mirrored: a jamb file has its door frame on the right, so a
## door on the screen-left end of the wall (W of an east-west run, S of a north-south one) mirrors it.
## A wall between two doors keeps the file as it is.
static func jamb_mirrored(map: Array, legend: Dictionary, x: int, y: int) -> bool:
	var at := func(cx: int, cy: int):
		return legend.get(String(map[cy])[cx]) if cy >= 0 and cy < map.size() and cx >= 0 and cx < String(map[cy]).length() else null
	match variant(map, legend, x, y):
		"wall_right_door":
			return at.call(x - 1, y) == "door" and at.call(x + 1, y) != "door"
		"wall_left_door":
			return at.call(x, y + 1) == "door" and at.call(x, y - 1) != "door"
	return false


## Whether the jamb at (x, y) turns its door side away from the camera: the east post of an east-west
## run (door W) or the south post of a north-south one (door N). Its frame stands on the hidden face,
## so a mirrored file shows it on the wrong face; its own `<jamb>_back` file (the plain run with the
## frame's top peeking over the back edge) is drawn instead when the wall set has one. 10 Dec, Tally's
## bug list item 1; docs/tile-spec.md "Hidden-side jambs".
static func jamb_hidden(map: Array, legend: Dictionary, x: int, y: int) -> bool:
	var at := func(cx: int, cy: int):
		return legend.get(String(map[cy])[cx]) if cy >= 0 and cy < map.size() and cx >= 0 and cx < String(map[cy]).length() else null
	match variant(map, legend, x, y):
		"wall_right_door":
			return at.call(x - 1, y) == "door" and at.call(x + 1, y) != "door"
		"wall_left_door":
			return at.call(x, y - 1) == "door" and at.call(x, y + 1) != "door"
	return false


## The names to try for a variant, best first: a jamb falls back to its plain run, then every variant
## to the one wall file. After the list comes the drawn wall.
static func chain(v: String) -> Array:
	var out := [v]
	if v.ends_with("_door"):
		out.append(v.trim_suffix("_door"))
	if v != "wall":
		out.append("wall")
	return out


## Every wall cell's variant, "x,y" -> name.
static func all(w: Dictionary) -> Dictionary:
	var out := {}
	var map: Array = w.get("map", [])
	var legend: Dictionary = w.get("legend", {})
	for y in map.size():
		for x in String(map[y]).length():
			if legend.get(String(map[y])[x]) in ["wall", "window"]:
				out["%d,%d" % [x, y]] = variant(map, legend, x, y)
	return out
