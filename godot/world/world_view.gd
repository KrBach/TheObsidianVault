extends Node2D
## Draws the vault from /api/world, in world pixels (zoom 1; the window's whole-step scaling and the
## camera do the rest). Follows the old browser client's iso.js: floors first, then flat things on them, then everything
## that stands up, back to front by footprint (view.gd).
##
## Art comes from the game's web/ folder, as the browser loads it: drop-in sprites from art/assets/
## (docs/tile-spec.md, the files listed in world.assets) win over a tile's `iso.sprite`. A tile with
## neither is a shaded placeholder box from its iso `h`, `f` and `color`; the browser's hand-drawn
## shapes come later (docs/godot-plan.md).
##
## Light (lighting.gd): each cell's room light plus the light sources in reach, flickering over time;
## sprites take it brighter, placeholders as it is. A drop-in's _glow.png marks pixels drawn at full
## colour regardless (flames, flecks). Flames and lit pieces also get an additive glow, drawn in its
## place in depth order (the Slice children), so what stands in front of a fire covers its glow.

const View := preload("res://world/view.gd")
const Palette := preload("res://world/palette.gd")
const Lighting := preload("res://world/lighting.gd")
const Walking := preload("res://world/walking.gd")
const Poses := preload("res://world/poses.gd")
const Walls := preload("res://world/walls.gd")
const Frames := preload("res://world/frames.gd")
const Fidgets := preload("res://world/fidgets.gd")
const Floors := preload("res://world/floors.gd")
const STEP_RATE := 0.35  # how fast a figure eased onto its cell, per 60th of a second (main.js); now Walking.glide
var walk_keys := false  # on from a walking key press the world took (main.gd) until the keys are let go
const OWNER_STEP_MS := 300.0  # one of the owner's steps, walking: the glide takes this long, then the next step starts
const OWNER_RUN_MS := 170.0  # and running (R toggles, GameSettings.running)
const TALLY_STEP_MS := 380.0  # Tally's (TallyMind.STEP_MS)
const TH := 32
## Flat things are drawn with the floor; only things that stand up are depth-sorted (as in iso.js).
const CUT_FIGURE_W := 20.0  # how wide the owner is on screen, for what a wall in front hides (_cut_at)
const STUMP := 6.0  # how high a wall cut away in front of the owner still stands, in pixels
const FLAT := ["floor", "glint", "inlay", "door", "edge", "mat", "rug", "papers", "pool", "stairs"]
const MAX_VARIANTS := 9
const BASE_WEIGHT := 3  # the plain floor.png is this many times as common as each _vN file

var world := {}  # the floor shown (the owner's): a world dictionary with that level's map, rooms and lighting
var full := {}  # the world as the server sent it: the ground floor, with every level and the stairs
var floors := {}  # level -> that floor's world (floors.gd)
var shown := 0  # the level drawn
var on_level := func(_level: int): pass  # the owner took the stairs: main.gd closes the talk line, says where
var on_exit := func(_from: Vector2i): pass  # the owner stepped onto the front door from inside: main.gd asks "Leave the vault?"
var web_dir := ""
var _tex := {}  # path under art/ -> Texture2D, or null when it would not load
var _feet := {}  # a character picture's path -> the point under its feet (character_frame)
var _walks := {}  # "name/facing" -> its walk frames, [[texture, feet], …] (character_walk)
var _frames := {}  # tile id or sprite path -> {"loop": [Texture2D…], "rare": [Texture2D…]} (frames.gd)
var _moving_art := false  # some art has frames, so the view redraws every frame
var _order := []  # the standing items, back to front (rebuilt when the world changes)
var _base := []  # the room light per cell (Vector3)
var _lights := []  # fixed light sources
var _light_by_cell := {}  # Vector2i -> the fixed light on that cell, for its halo
var _paintings := {}  # Vector2i (a wall cell) -> {id, caption, date, face}: Tally's paintings (atelier.py)
var painting_tex := {}  # painting id -> Texture2D, fetched by main.gd from /api/paintings/<id>.png
var _on := {}  # Vector2i -> the id of what stands on the furniture there (world.on)
var _on_light := {}  # Vector2i -> that thing's light, for its halo
var _wall_variants := {}  # "x,y" -> the wall piece by its neighbours (walls.gd)
var _jambs_mirrored := {}  # "x,y" -> true: a jamb whose door is on its screen-left end (walls.gd jamb_mirrored)
var _jambs_hidden := {}  # "x,y" -> true: a jamb whose door side faces away from the camera (walls.gd jamb_hidden)
var extra_lights := []  # moving ones (the owner's lantern…): Lighting.make_light() dictionaries
var time := 0.0  # seconds, for the flicker; stands still in test runs, so pictures repeat exactly
var _light := []  # this frame's light per cell
var _glows := []
const FLOOR_SHADER := preload("res://world/floor_light.gdshader")
const CHUNK := 8  # floor chunks: bands of CHUNK rows the map's width, drawn once, culled whole by the engine
## (bands, not squares: tiles touch at their corners, so they must keep the old row-by-row order)
const MAX_SHADER_LIGHTS := 64  # floor_light.gdshader MAX_LIGHTS
var _floor_mat: ShaderMaterial  # lights the floor chunks on the graphics card
const STAND_SHADER := preload("res://world/standing_light.gdshader")
var _stand_mat: ShaderMaterial  # lights the standing things on the graphics card (standing_light.gdshader)
var _shading := false  # drawing a shaded slice: draws carry a code (_code), not a light
var _shade_cell := Vector2i.ZERO  # the cell the draws being made take their light from
var _pal_img: Image  # the colours drawn shapes use, one texel each, for the standing shader
var _pal_tex: ImageTexture
var _pal := {}  # Color -> its texel
const LIT_MARK := Color(0.5, 0.5, 0.5)  # a lit sprite's factor in a shaded slice: the shader lights it
var _sig_epoch := 0  # counts world and level changes: every slice draws again after one
var _floor_levels := {}  # level -> {"chunks": [FloorChunk], "order": standing order}: built on the first visit, kept
var _stand_atlas := {}  # the level shown: {"tex": ImageTexture, "at": {Texture2D: Rect2}}, its standing art in one texture
var _floor_choices := {}  # room ("" for the vault-wide art) -> the floor pictures a cell there picks from (floor_at)
var _art_rooms := {}  # "x,y" -> the room whose own walls/floor a cell shows ("" for the vault-wide art), per level shown
var _art_key := ""  # the art the loaded textures came from: kept across a reload unless it changes
var _floor_atlas := {}  # the level being built: {"tex": ImageTexture, "at": {Texture2D: Rect2}}: one texture, so a band batches
var _script_lit := {}  # of those, the cells still lit by script: flat pieces, walls with a window or a painting
var _special := []  # cells of the level shown holding anything but plain floor: lit by script each frame
var stats := {}  # the last _draw: light_us, draw_us, cells, lights, slices; draws counts them (Debug mode)  # this frame's flame glows: [centre, radius, colour, alpha]
var _self_lit := {}  # texture -> its glowing pixels only, from <id>_glow.png (or null)
var _unlit := {}  # texture -> it without those pixels (a dark_only flame by day), or null
var _canvas: CanvasItem = self  # where the drawing helpers draw: this view, or the Slice being drawn
var _slices := []  # this frame's slices of the standing scene (see _draw)
var _slice_nodes := []  # the Slice children that draw them, in order
## The owner: where they stand (x, y), where they are drawn (rx, ry, easing toward x, y), and the
## cells still to walk. Tall things in front of them are drawn faded, as in the browser.
var player := {"kind": "player", "x": 0, "y": 0, "level": 0, "rx": 0.0, "ry": 0.0, "moving": false, "path": [], "pose": {},
		"want_pose": "", "declined": "", "last_auto": ""}
var on_log := func(_text: String): pass  # what the owner does, for the log (main.gd says it)
## Tally, where the game last saved them (tally_saved), else at their desk (world.tally). They stand
## in the owner's way like anyone. Their own walking (rounds, intents) comes later.
var tally := {"kind": "tally", "x": 0, "y": 0, "level": 0, "rx": 0.0, "ry": 0.0, "moving": false, "path": []}
var residents: RefCounted = null  # world/residents.gd: Vellum and Brass (set by main.gd)
var sample_id := ""  # the test room (ui/testroom.gd): when set, this view draws only samples of this tile
var no_assets := false  # drawing a sample "as the game draws it without" its drop-in file
var no_glow := false  # drawing a sample without its _glow.png mask


func _ready() -> void:
	pass  # the standing scene is drawn by Slice children (see _draw)


func _process(delta: float) -> void:
	if (GameSettings.testing and not GameSettings.flag("bench")) or sample_id != "":
		return  # --bench: run as in the game (flicker, redraws), for timing with --debug
	var t_start := Time.get_ticks_usec()
	time += delta
	_daylight_clock(delta)
	var was := Vector2(player["rx"], player["ry"])
	Walking.glide(player, OWNER_RUN_MS if GameSettings.running else OWNER_STEP_MS, delta)  # each at its own pace, one cell per step: no hop and wait
	var tally_was := Vector2(tally["rx"], tally["ry"])
	Walking.glide(tally, float(tally.get("pace", TALLY_STEP_MS)), delta)
	if Vector2(tally["rx"], tally["ry"]) != tally_was:
		queue_redraw()
	if residents:
		for e in [residents.cat, residents.brass, residents.imp]:
			var e_was := Vector2(e["rx"], e["ry"])
			var pace: float = e.get("pace", {"brass": residents.BRASS_STEP_MS, "imp": residents.IMP_STEP_MS}.get(e["kind"], 450))
			Walking.glide(e, pace, delta)
			if Vector2(e["rx"], e["ry"]) != e_was:
				queue_redraw()
	if not player["moving"] and player["path"].is_empty():
		_walk_on_held_key()
	if not player["moving"] and not player["path"].is_empty():
		var next: Vector2i = player["path"].pop_front()
		step(next.x - player["x"], next.y - player["y"], true)
	if player["moving"]:
		player["declined"] = ""
		player["last_auto"] = ""
	elif player["path"].is_empty():
		settle_player()
	if _moving_art or _lights.any(func(l): return l["flicker"]) or Vector2(player["rx"], player["ry"]) != was:
		queue_redraw()
	stats["process_us"] = Time.get_ticks_usec() - t_start


var _clock_check := 0.0


## Daylight follows the local clock: once a minute set Lighting.hour, and when the floor has windows
## or a daylit room, work its base light out again.
func _daylight_clock(delta: float) -> void:
	_clock_check -= delta
	if _clock_check > 0.0:
		return
	_clock_check = 60.0
	var now := Time.get_datetime_dict_from_system()
	var h := float(now["hour"]) + float(now["minute"]) / 60.0
	if absf(h - Lighting.hour) < 0.01:
		return
	Lighting.hour = h
	if _lights.any(func(l): return l["kind"] == "daylight") or JSON.stringify(world.get("lighting", {})).contains("daylight"):
		_base = Lighting.ambient_grid(world)
		_bake_floor_light()


## Put the owner on a cell at once (the start, a load).
func place_player(cell: Vector2i, level: int = -999) -> void:
	if level != -999 and level != shown:
		player["level"] = level
		show_level(level)
	player.merge({"x": cell.x, "y": cell.y, "rx": float(cell.x), "ry": float(cell.y), "moving": false, "path": [], "pose": {}}, true)
	queue_redraw()


## A walking key still held when a step's glide arrives takes the next step, so holding a key walks at
## the owner's own pace (OWNER_STEP_MS) in one smooth movement.
func _walk_on_held_key() -> void:
	if not walk_keys:
		return
	for key in Walking.KEYS:
		if Input.is_key_pressed(key):
			var d: Vector2i = Walking.KEYS[key]
			step(d.x, d.y)
			return
	walk_keys = false  # let go: the next walk starts with a press the world takes


## One step by (dx, dy), if the cell is walkable. A key press drops any path being walked.
func step(dx: int, dy: int, along_path: bool = false) -> bool:
	if not along_path:
		player["path"] = []
	var nx: int = player["x"] + dx
	var ny: int = player["y"] + dy
	if not Walking.walkable(world, nx, ny, _others()):
		return false
	player["x"] = nx
	player["y"] = ny
	if not player["pose"].is_empty():
		player["pose"] = {}  # a step gets up
	var flight := Floors.stair_at(full, nx, ny, int(player["level"]))
	if not flight.is_empty():
		take_stairs(player, flight)
	elif at_front_door(nx, ny):
		player["path"] = []
		on_exit.call(Vector2i(nx - dx, ny - dy))
	return true


## The front door (the world's exit), on the ground floor: it is in the outer wall, so any step onto it
## is from inside (main.js atTheDoor).
func at_front_door(x: int, y: int) -> bool:
	var e = full.get("exit", [])
	return e is Array and e.size() == 2 and int(player["level"]) == int(full.get("level", Floors.GROUND)) \
		and x == int(e[0]) and y == int(e[1])


## "No" at the door: back onto the welcome mat just inside, or where the owner came from if the mat is taken.
func step_back_from_door(from: Vector2i) -> void:
	var mat := spawn_cell()
	var back := Vector2i(mat) if Walking.walkable(world, int(mat.x), int(mat.y), _others()) else from
	place_player(back)
	on_log.call("You step back onto the mat.")


## Down (or up) the stairs, to the landing on the other level (main.js takeStairs). The view goes with
## the owner; Tally's mind takes Tally's own flights (tally_mind.gd) and says so through its on_log.
func take_stairs(e: Dictionary, flight: Dictionary) -> void:
	var way := Floors.land(e, flight)
	if e == player:
		player["path"] = []
		player["want_pose"] = ""
		show_level(int(player["level"]))
		on_log.call("You go %s the stairs." % way)
		on_level.call(int(player["level"]))


## Whether the owner may walk over a cell on the way somewhere: stairs only as the goal itself, so a
## click across a room never sends the owner down a flight by the way.
func _owner_may_cross(c: Vector2i, goals: Array, others: Array) -> bool:
	return Walking.walkable(world, c.x, c.y, others) and (c in goals or not Floors.is_stair(full, c, shown))


## The owner sits, lies down or gets up (main.js setPose); says so in the log.
func set_player_pose(how: String) -> void:
	var before: Dictionary = player["pose"]
	player["pose"] = Poses.pose_on(world, player["x"], player["y"], how) if how != "" else {}
	var place := Poses.rest_place(world, player["x"], player["y"])
	if how != "":
		var verb: String = {"walk": "step onto the belt and walk, going nowhere", "lie": "lie down"}.get(how, "sit down")
		on_log.call("You %s %s." % [verb, place])
	elif not before.is_empty():
		on_log.call("You get up.")
	queue_redraw()


func _here() -> String:
	return "%d,%d" % [player["x"], player["y"]]


## Standing still: take the pose asked for, or sit on furniture you stopped on (main.js frame: "stopping
## on furniture, or where a pose was asked for, takes one"). Getting up on a seat declines it until you
## move.
func settle_player() -> void:
	if not player["pose"].is_empty():
		return
	var here := _here()
	var want: String = player["want_pose"]
	player["want_pose"] = ""
	if want != "" and Poses.can_pose(world, player["x"], player["y"], want):
		set_player_pose(want)
		return
	var use = Walking.tile_at(world, player["x"], player["y"]).get("use")
	if use is Dictionary and player["declined"] != here and player["last_auto"] != here and not use.get("poses", []).is_empty():
		player["last_auto"] = here
		set_player_pose(str(use["poses"][0]))


## x sits, z lies down: here, or at the nearest seat that suits (main.js restKey); again to get up.
## Returns what to say when nothing happens, else "".
func rest_key(how: String) -> String:
	if not player["path"].is_empty():
		return ""
	if not player["pose"].is_empty():
		player["declined"] = _here()
		set_player_pose("")
		return ""
	if Poses.can_pose(world, player["x"], player["y"], how):
		set_player_pose(how)
		return ""
	var use = Walking.tile_at(world, player["x"], player["y"]).get("use")
	if how == "sit" and use is Dictionary and not use.get("poses", []).is_empty():
		set_player_pose(str(use["poses"][0]))
		return ""
	var others := _others()
	var free := Poses.rest_tiles(world, how).filter(func(c): return c not in others)
	var path = Walking.bfs(Vector2i(player["x"], player["y"]), free, func(c): return _owner_may_cross(c, free, others))
	if path == null or path.size() > 12:
		return "There is nowhere to lie down here." if how == "lie" else "There is nowhere to sit here."
	player["want_pose"] = how
	player["path"] = path
	return ""


## The menu's "Sit on the couch", "Lie down there": walk to that cell and take the pose (main.js restAt).
func rest_at(cell: Vector2i, how: String) -> String:
	if Vector2i(player["x"], player["y"]) == cell:
		player["declined"] = ""
		set_player_pose(how)
		return ""
	if cell in _others():
		return "Tally is there."
	var others := _others()
	var path = Walking.bfs(Vector2i(player["x"], player["y"]), [cell], func(c): return _owner_may_cross(c, [cell], others))
	if path == null:
		return "You can't find a way there."
	player["want_pose"] = how
	player["path"] = path
	return ""


## Get up where you are (the menu's "Get up").
func get_up() -> void:
	player["declined"] = _here()
	set_player_pose("")


## Walk to a cell by the shortest way; to a solid one (furniture), to the nearest cell beside it.
## Returns false when there is no way.
func walk_to(cell: Vector2i) -> bool:
	var goals := [cell]
	var others := _others()
	if cell in others or Walking.tile_at(world, cell.x, cell.y).get("solid", false):
		# furniture or a person: the nearest free cell beside them
		goals = Walking.STEPS4.map(func(d): return cell + d).filter(func(c): return Walking.walkable(world, c.x, c.y, others))
	var path = Walking.bfs(Vector2i(player["x"], player["y"]), goals, func(c): return _owner_may_cross(c, goals, others))
	if path == null:
		return false
	player["path"] = path
	return true


## The room holding a cell (the first whose rect does, as the server's room_at), or {}.
func room_at(x: int, y: int) -> Dictionary:
	for q in world.get("rooms", []):
		var r: Array = q["rect"]
		if x >= r[0] and x < r[0] + r[2] and y >= r[1] and y < r[1] + r[3]:
			return q
	return {}


## The grid cell under a point in this node's coordinates (world pixels).
func cell_at(point: Vector2) -> Vector2i:
	return View.pick_cell(point)


## The cell a right-click means: what stands on a piece of furniture is drawn above its cell, over the
## cells behind it, so a click on it lands behind (on a small table or a crate the item was missed).
## The cells in front are tried first; one whose raised item holds the point wins (Tally's handoff, 2 Dec).
## A painting is drawn 16-48 px up its wall's face, so the plain pick lands on the wall cell behind it
## (the Atelier's painting at (1,8) offered only the wall, 2 Dec): a point inside a painting's frame on
## the shown floor means that painting.
func thing_at(point: Vector2) -> Vector2i:
	for pc in _paintings:
		if Geometry2D.is_point_in_polygon(point, painting_frame(pc)):
			return pc
	var c := View.pick_cell(point)
	for d in [Vector2i(1, 1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(2, 2), Vector2i(2, 1), Vector2i(1, 2)]:
		var f: Vector2i = c + d
		if on_at(f) == "":
			continue
		var top := surface_top(f)
		var base := View.to_screen(f.x, f.y) - Vector2(0, top)
		var h := float(iso_of(on_at(f)).get("h", 12)) + 10.0  # its height, and a little over for a sprite's
		if absf(point.x - base.x) <= View.TW / 4.0 and point.y <= base.y + 4.0 and point.y >= base.y - h:
			return f
	return c


func set_world(w: Dictionary, web: String) -> void:
	full = w
	floors = Floors.all(w)
	var art_key := JSON.stringify([web, w.get("asset_paths", {}), w.get("assets", []), w.get("room_art", {})])
	if art_key != _art_key:  # the art changed (a version chosen, a file added): load it afresh
		_art_key = art_key
		_tex.clear()
		_frames.clear()
		_self_lit.clear()
		_unlit.clear()
		_floor_choices = {}
	web_dir = web
	_moving_art = w.get("assets", []).any(func(n): return Frames.is_frame_name(str(n)))
	_drop_floors()
	show_level(int(player.get("level", 0)))
	var saved = w.get("tally_saved")
	var at: Array = w.get("tally", [0, 0])
	var t_level := int(w.get("level", 0))
	var s_level := int(saved.get("level", 0)) if saved is Dictionary else t_level
	if saved is Dictionary and floors.has(s_level) and Walking.walkable(floors[s_level], int(saved["x"]), int(saved["y"])):
		at = [int(saved["x"]), int(saved["y"])]
		t_level = s_level
	tally.merge({"x": int(at[0]), "y": int(at[1]), "rx": float(at[0]), "ry": float(at[1]), "level": t_level}, true)
	queue_redraw()


## Draw (and walk) level n: the shown map, rooms and lighting are that floor's (main.js showLevel).
func show_level(n: int) -> void:
	shown = n if floors.has(n) else int(full.get("level", 0))
	world = floors.get(shown, full)
	_art_rooms.clear()  # rooms are per level
	var w: Dictionary = world
	if _floor_levels.has(shown) and _floor_levels[shown].has("order"):
		_order = _floor_levels[shown]["order"]  # worked out on the first visit (the stairs hitch)
	else:
		_order = _standing_order()
		_floor_levels[shown] = {"order": _order}
	_base = Lighting.ambient_grid(w)
	_lights = Lighting.find_lights(w)
	_paintings.clear()
	for p in w.get("paintings", []):
		if int(p.get("level", 0)) == int(w.get("level", 0)) and p.get("at") is Array:
			_paintings[Vector2i(int(p["at"][0]), int(p["at"][1]))] = p
	_light_by_cell.clear()
	for l in _lights:
		_light_by_cell[Vector2i(int(l["x"]), int(l["y"]))] = l
	# what stands on furniture on this level (a small orb on a table): world.on, with its own light
	_on.clear()
	_on_light.clear()
	for o in w.get("on", []):
		if int(o.get("level", 0)) != int(w.get("level", 0)):
			continue
		var cell := Vector2i(int(o["x"]), int(o["y"]))
		_on[cell] = str(o["item"])
		var lit = w.get("tiles", {}).get(str(o["item"]), {}).get("iso", {}).get("light")
		if lit is Dictionary:
			var l := Lighting.light_in(w, cell.x, cell.y, lit)
			_lights.append(l)
			_on_light[cell] = l
	_wall_variants = Walls.all(w)
	_jambs_mirrored = {}
	_jambs_hidden = {}
	for key in _wall_variants:
		if str(_wall_variants[key]).ends_with("_door"):
			var xy: PackedStringArray = key.split(",")
			if Walls.jamb_mirrored(w.get("map", []), w.get("legend", {}), int(xy[0]), int(xy[1])):
				_jambs_mirrored[key] = true
			if Walls.jamb_hidden(w.get("map", []), w.get("legend", {}), int(xy[0]), int(xy[1])):
				_jambs_hidden[key] = true
	_special.clear()
	_script_lit.clear()
	var map: Array = w["map"]
	for y in map.size():
		for x in String(map[y]).length():
			var id := id_at(x, y)
			var shape := str(iso_of(id).get("shape", ""))
			if id != "" and shape not in ["floor", "inlay", "glint"]:  # motes: lit with the floor, drawn by _draw_flat
				_special.append(Vector2i(x, y))
				if shape in FLAT or id == "window" or _paintings.has(Vector2i(x, y)):
					_script_lit[Vector2i(x, y)] = true
	_light = _base.map(func(row): return row.duplicate())
	_show_floor(shown)
	queue_redraw()


## The ghost of the vault (ghost/ghost_bench.gd): {kind: "ghost", x, y, rx, ry, level}, or {} when there
## is none. main.gd places it at Tally's `haunt` spot.
var ghost := {}


## Everyone standing on the map: the owner and Tally (more residents later).
func figures() -> Array:
	var out := [player, tally]
	if not ghost.is_empty():
		out.append(ghost)
	if residents:
		out.append(residents.cat)
		if not residents.brass["hidden"]:
			out.append(residents.brass)
		if not residents.imp["hidden"]:
			out.append(residents.imp)
	return out.filter(func(e): return int(e.get("level", 0)) == shown)


## Where the others stand, for the owner's walking.
func _others() -> Array:
	return [Vector2i(tally["x"], tally["y"])] if int(tally.get("level", 0)) == shown else []


## The room holding a cell on any level (room_at reads the level shown), or {}.
func room_on(x: int, y: int, level: int) -> Dictionary:
	for q in floors.get(level, world).get("rooms", []):
		var r: Array = q["rect"]
		if x >= r[0] and x < r[0] + r[2] and y >= r[1] and y < r[1] + r[3]:
			return q
	return {}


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


## A character's picture for a facing (iso.character: a folder under art/characters/ with one file per
## facing, south.png … north-west.png), and the point under its feet: [texture, anchor], or [null, …]
## when the folder or the facing is missing. The feet are the lowest opaque row, found once per file.
func character_frame(name: String, facing: String) -> Array:
	var rel := "characters/%s/%s.png" % [name, facing]
	var tex := texture(rel)
	if tex == null and facing != "south":
		return character_frame(name, "south")
	if tex == null:
		return [null, Vector2.ZERO]
	return [tex, _feet_of(rel, tex)]


## A character's walk frames for a facing (characters/<name>/walk/<facing>_f1.png …), each
## [texture, feet]; empty when it has none. A walk cycle is iso "walk_cells" cells, two by default (docs/tile-spec.md).
func character_walk(name: String, facing: String) -> Array:
	var key := "%s/%s" % [name, facing]
	if not _walks.has(key):
		var out := []
		var i := 1
		while true:
			var rel := "characters/%s/walk/%s_f%d.png" % [name, facing, i]
			var tex := texture(rel)
			if tex == null:
				break
			out.append([tex, _feet_of(rel, tex)])
			i += 1
		_walks[key] = out
	return _walks[key]


## A character's breath for a facing (art/characters/<name>/breath.json, docs/tile-spec.md): [spec, the
## breathing-in picture], or [{}, null] without one. The picture is made from the standing one: the body
## above the waist ("split", a share of the figure's height from the top) rises a pixel and the waist row
## stretches to meet it, so the feet stay on the floor (no more hovering).
func character_breath(name: String, facing: String) -> Array:
	var key := "%s/breath/%s" % [name, facing]
	if not _walks.has(key):
		var out := [{}, null]
		var path := web_dir.path_join("characters/%s/breath.json" % name)
		var spec = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		var cf := character_frame(name, facing)
		if spec is Dictionary and cf[0]:
			var img := breathe_in((cf[0] as Texture2D).get_image(), float(spec.get("split", 0.55)))
			if img:
				out = [spec, ImageTexture.create_from_image(img)]
		_walks[key] = out
	return _walks[key]


## The standing picture breathing in: rows above `split` (a share of the drawn height from its top) one
## pixel higher, the row at the split doubled. null when there is no room above the figure.
static func breathe_in(img: Image, split: float) -> Image:
	var used := img.get_used_rect()
	if used.size.y < 4 or used.position.y < 1:
		return null
	var cut := used.position.y + int(round(used.size.y * split))
	var out := img.duplicate() as Image
	for y in range(used.position.y - 1, cut):
		for x in range(used.position.x, used.end.x):
			out.set_pixel(x, y, img.get_pixel(x, y + 1))
	return out


## Whether a standing figure is breathing in at `t`: in for about 40% of each breath ("every" seconds,
## 4 by default), the clock gently warped per figure (`seed`) so no two breaths are quite the same
## length (OWNER: nothing alive keeps exact time). Never at t = 0, so test pictures stand still.
static func breathing_in(t: float, seed: int, spec: Dictionary) -> bool:
	if t <= 0.0:
		return false
	var p := float(seed % 1000) / 1000.0 * TAU
	var bt := t + 0.7 * (sin(t * 0.31 + p) - sin(p)) + 0.35 * (sin(t * 0.83 + p * 2.0) - sin(p * 2.0))
	var phase := fposmod(bt / float(spec.get("every", 4.0)), 1.0)
	return phase >= 0.15 and phase < 0.55


## A character's idle fidgets for a facing (art/characters/<name>/fidgets.json, docs/tile-spec.md):
## [spec, {fidget: {order, hold}}, {"<fidget>/<frame>": texture}]; the clips empty when it has none there.
func character_fidgets(name: String, facing: String) -> Array:
	var key := "%s/fidgets/%s" % [name, facing]
	if not _walks.has(key):
		var spec = null
		var path := web_dir.path_join("characters/%s/fidgets.json" % name)
		if FileAccess.file_exists(path):
			spec = JSON.parse_string(FileAccess.get_file_as_string(path))
		var clips := {}
		var tex := {}
		if spec is Dictionary:
			for fidget in spec.get("fidgets", {}):
				var c = spec["fidgets"][fidget].get(facing)
				if not c is Dictionary:
					continue
				clips[fidget] = c
				for f in c.get("order", []):
					if int(f) > 0 and not tex.has("%s/%d" % [fidget, int(f)]):
						tex["%s/%d" % [fidget, int(f)]] = texture("characters/%s/fidgets/%s/%s_f%d.png" % [name, fidget, facing, int(f)])
		_walks[key] = [spec if spec is Dictionary else {}, clips, tex]
	return _walks[key]


## A character's sleeping frames (characters/<name>/sleep/sleep_f1.png …), each [texture, feet]; empty
## when it has none. Vellum's: curled up, breathing (Tally's design, 9 Dec).
func character_sleep(name: String) -> Array:
	var key := "%s/sleep" % name
	if not _walks.has(key):
		var out := []
		var i := 1
		while true:
			var rel := "characters/%s/sleep/sleep_f%d.png" % [name, i]
			var tex := texture(rel)
			if tex == null:
				break
			out.append([tex, _feet_of(rel, tex)])
			i += 1
		_walks[key] = out
	return _walks[key]


## The sleeping frame at `t` seconds: each held about `hold` seconds in turn (a breath about every 3 s).
## The clock is gently warped so breaths come a little faster or slower, never exactly in time, and
## still the same picture at the same `t` (the warp's slope stays above 0.5: it never runs backwards).
static func sleep_frame(frames: Array, t: float, hold := 1.5) -> Array:
	var bt := t + 0.6 * sin(t * 0.37) + 0.3 * sin(t * 0.91)
	return frames[int(floorf(bt / hold)) % frames.size()]


## The walk frame for a figure that has walked `walked` cells: a cycle of the frames per `cells` cells
## (two for a person, one for Vellum's shorter stride: tiles.json iso "walk_cells"), so the feet keep to
## the floor at any pace.
static func walk_frame(frames: Array, walked: float, cells := 2.0) -> Array:
	return frames[int(floorf(walked * frames.size() / cells)) % frames.size()]


func _feet_of(rel: String, tex: Texture2D) -> Vector2:
	if not _feet.has(rel):
		var img := tex.get_image()
		var feet := img.get_height() - 1
		while feet > 0 and img.get_region(Rect2i(0, feet, img.get_width(), 1)).is_invisible():
			feet -= 1
		_feet[rel] = Vector2(img.get_width() / 2.0, feet + 1)
	return _feet[rel]


## A cell drawn by a bigger sprite on another cell (iso.hideWhenSprite: the desk's ends, while the desk
## has a sprite), unless it has its own drop-in (an art version cut into cells, like the fireplace).
func hidden_by_sprite(id: String) -> bool:
	var hide_for := str(iso_of(id).get("hideWhenSprite", ""))
	return hide_for != "" and sprite_for(hide_for)[0] != null and asset(id) == null


## The drop-in file from art/assets/ for a tile id, if the world lists one.
func asset(id: String) -> Texture2D:
	if no_assets:
		return null
	var from := asset_id(id)
	return texture(asset_path(from + ".png")) if from != "" else null


## Where a drop-in file is, under art/: art/assets/, or the chosen art version's folder
## (world.asset_paths, obsidian_vault/art.py).
func asset_path(name: String) -> String:
	var room := _room_of_name(name)
	if room != "":
		return str(world.get("room_art", {}).get(room, {}).get(name.get_slice("|", 1), "assets/" + name.get_slice("|", 1)))
	return str(world.get("asset_paths", {}).get(name, "assets/" + name))


## Art names can be a room's own: "hearth|wall_left" is the Hearth's wall_left (world.room_art, art.py);
## a plain name is the vault-wide one. Returns the room, or "".
static func _room_of_name(name: String) -> String:
	return name.get_slice("|", 0) if "|" in name else ""


func _on_map(x: int, y: int) -> bool:
	return y >= 0 and y < world["map"].size() and x >= 0 and x < String(world["map"][y]).length()


func _is_wall(x: int, y: int) -> bool:
	return _on_map(x, y) and id_at(x, y) in ["wall", "window"]


## `name` as the room `room` shows it: its own art when the room has a set of its own, else the plain name.
func in_room(name: String, room: String) -> String:
	return room + "|" + name if room != "" else name


## The room whose own walls and floor the cell at (x, y) shows, or "" for the vault-wide art. A floor
## cell is in its room; a wall shows the room its visible face looks into (south, then east, of it), so
## the far walls of a room take that room's walls.
func art_room_at(x: int, y: int) -> String:
	var room_art: Dictionary = world.get("room_art", {})
	if room_art.is_empty():
		return ""
	var key := "%d,%d" % [x, y]
	if _art_rooms.has(key):
		return _art_rooms[key]
	var out := ""
	var looks: Array = [Vector2i(x, y)]
	if _is_wall(x, y):  # the cell its face looks into: south, then east (not another wall or a door); else its own
		looks = [Vector2i(x, y + 1), Vector2i(x + 1, y)].filter(func(c): return _on_map(c.x, c.y) and not _is_wall(c.x, c.y) and id_at(c.x, c.y) != "door") + looks
	for c in looks:
		var r := str(room_at(c.x, c.y).get("id", ""))
		if r != "":
			out = r if room_art.has(r) else ""
			break
	_art_rooms[key] = out
	return out


## The id whose file a tile draws: its own, else its iso.assetFrom's (the fireplace's right cheek uses
## the left one's when it has none), else "".
func asset_id(id: String) -> String:
	var room := _room_of_name(id)
	if room != "":
		var own: Dictionary = world.get("room_art", {}).get(room, {})
		var plain := id.get_slice("|", 1)
		if own.has(plain + ".png"):
			return id
		var own_from := str(world.get("tiles", {}).get(plain, {}).get("iso", {}).get("assetFrom", ""))
		return room + "|" + own_from if own_from != "" and own.has(own_from + ".png") else ""
	var have: Array = world.get("assets", [])
	if id + ".png" in have:
		return id
	var from := str(world.get("tiles", {}).get(id, {}).get("iso", {}).get("assetFrom", ""))
	return from if from != "" and from + ".png" in have else ""


## The wall piece at (x, y) by its neighbours (walls.gd), or "wall".
func wall_variant_at(x: int, y: int) -> String:
	return str(_wall_variants.get("%d,%d" % [x, y], "wall"))


## The drop-in file for a wall cell: its variant, then the plain run for a jamb, then wall.png; null
## means the drawn wall (or the wall's iso.sprite). As iso.js wallAssetAt.
func wall_asset_at(x: int, y: int) -> Texture2D:
	var name := wall_name_at(x, y)
	return asset(name) if name != "" else null


## The name of the drop-in a wall cell uses (wall_left, wall…), or "" when there is none.
func wall_name_at(x: int, y: int) -> String:
	var room := art_room_at(x, y)
	for name in Walls.chain(wall_variant_at(x, y)):
		if asset(in_room(name, room)):
			return in_room(name, room)
	return ""


## The wall file drawn at (x, y) and whether it is mirrored: [name, mirrored]. A jamb whose door side
## faces away from the camera draws its `_back` file when the set has one; otherwise a jamb whose door
## is on its screen-left end is mirrored (walls.gd). While the wall is faded (`cut`, the owner just
## behind it) a jamb is drawn as its plain run, so the door frame never shows through the wall.
func wall_drawn_at(x: int, y: int, cut: bool) -> Array:
	var name := wall_name_at(x, y)
	if not name.ends_with("_door"):
		return [name, false]
	if cut:
		var plain := name.trim_suffix("_door")
		if asset(plain):
			return [plain, false]
	var key := "%d,%d" % [x, y]
	if _jambs_hidden.has(key) and asset(name + "_back"):
		return [name + "_back", false]
	return [name, _jambs_mirrored.has(key)]


## A tile's sprite: its drop-in asset, else its iso.sprite. [texture, is_asset]
func sprite_for(id: String) -> Array:
	var a := asset(id)
	if a:
		return [a, true]
	var iso := iso_of(id)
	return [texture(str(iso.get("sprite", ""))), false]


## A tile's sprite as drawn at `cell` now: the frame of its drop-in that is playing there
## (frames.gd), else sprite_for(). `cell` is the place whose phase it takes: a piece's first cell, so
## all of a fireplace's cells move together. [texture, is_asset]
func sprite_at(id: String, cell: Vector2i) -> Array:
	var s := sprite_for(id)
	if s[1]:
		var t := Frames.pick(frames_of(id), time, cell)
		if t:
			s[0] = t
	return s


## The first cell of the piece `cell` belongs to (a footprint group), else the cell itself: the place
## whose phase its frames take.
func piece_of(cell: Vector2i) -> Vector2i:
	for item in _order:
		if item.get("group", false) and cell in item["cells"]:
			return item["cells"][0]
	return cell


## Seconds since the tile at `cell` last played its rare frames, or INF (none, or it has none).
func since_rare(cell: Vector2i) -> float:
	var id := id_at(cell.x, cell.y)
	if id == "" or not asset(id):
		return INF
	var piece := piece_of(cell)
	return Frames.since_rare(time, frames_of(id)["rare"].size(), piece.x, piece.y)


## A drop-in's frames: the loop (<id>.png, <id>_f1.png…) and the rare ones (<id>_r1.png…).
func frames_of(id: String) -> Dictionary:
	if not _frames.has(id):
		var from := asset_id(id)
		if from == "":
			from = id
		_frames[id] = {"loop": [asset(from)] + _numbered(func(n): return asset("%s_f%d" % [from, n])),
			"rare": _numbered(func(n): return asset("%s_r%d" % [from, n]))}
	return _frames[id]


## A sprite file's frames, found beside it on disk (a figure's iso.sprite: tally.png, tally_f1.png…).
func frames_of_path(rel: String) -> Dictionary:
	if not _frames.has(rel):
		var stem := rel.get_basename()
		var loop := [texture(rel)] + _numbered(func(n): return texture("%s_f%d.png" % [stem, n]))
		var rare := _numbered(func(n): return texture("%s_r%d.png" % [stem, n]))
		_frames[rel] = {"loop": loop, "rare": rare}
		if loop.size() > 1 or not rare.is_empty():
			_moving_art = true
	return _frames[rel]


## get(1), get(2)… until one is null.
func _numbered(get: Callable) -> Array:
	var out := []
	for n in range(1, Frames.MAX_FRAMES + 1):
		var t = get.call(n)
		if t == null:
			break
		out.append(t)
	return out


## The floor art at (x, y): a drop-in floor.png with its _vN variety picked by position, else the
## tile's iso.variants, else its sprite.
func floor_at(x: int, y: int) -> Texture2D:
	if no_assets:  # the test room's "without its file": the drawn floor
		_floor_choices = {}
		var variants: Array = iso_of("floor").get("variants", [])
		if not variants.is_empty():
			var vt := texture(variants[int(floor(Palette.cell_hash(x, y) * variants.size())) % variants.size()])
			if vt:
				return vt
		return sprite_for("floor")[0]
	var room := art_room_at(x, y)
	if not _floor_choices.has(room):  # worked out once per room for the art loaded (set_world clears it with the art)
		var base := asset(in_room("floor", room))
		var choices := [null]
		if base:
			choices = []
			for i in BASE_WEIGHT:
				choices.append(base)
			for n in range(1, MAX_VARIANTS + 1):
				var v := asset(in_room("floor_v%d" % n, room))
				if v:
					choices.append(v)
		_floor_choices[room] = choices
	if _floor_choices[room][0] != null:
		var list: Array = _floor_choices[room]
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
	if sample_id != "":
		_draw_samples()
		return
	var map: Array = world["map"]
	var t0 := Time.get_ticks_usec()
	stats["standing_us"] = 0  # the slices add theirs as they draw, after this
	stats["sig_us"] = 0
	Lighting.flicker(_lights, time)
	_floor_uniforms_now()
	# The floor itself is drawn once per level (FloorChunk) and lit by floor_light.gdshader. Here only
	# the cells holding something else (walls, furniture, flat pieces) and those under the figures are
	# lit, and only those on screen. A cell off screen keeps the light it had.
	var view := visible_rect()
	var seen := {}
	var c0 := View.pick_cell(view.position)
	var c1 := View.pick_cell(view.end)
	var bl := View.pick_cell(Vector2(view.position.x, view.end.y))
	var tr := View.pick_cell(Vector2(view.end.x, view.position.y))
	var near := _lights.filter(func(l):  # a light whose reach touches the cells on screen
		var r := float(l.get("radius", 0)) + 2.0
		var lx := float(l["x"])
		var ly := float(l["y"])
		return lx + ly >= c0.x + c0.y - r and lx + ly <= c1.x + c1.y + r and lx - ly >= bl.x - bl.y - r and lx - ly <= tr.x - tr.y + r)
	for c in _special:
		if view.has_point(View.to_screen(c.x, c.y)):
			seen[c] = true
			if _script_lit.has(c):  # the rest is lit on the graphics card (standing_light.gdshader)
				_light[c.y][c.x] = Lighting.light_at(c.x, c.y, _base[c.y][c.x], near, extra_lights)
	for e in figures():
		var fc := Vector2i(roundi(e["rx"]), roundi(e["ry"]))
		if fc.y >= 0 and fc.y < _light.size() and fc.x >= 0 and fc.x < _light[fc.y].size():
			_light[fc.y][fc.x] = Lighting.light_at(fc.x, fc.y, _base[fc.y][fc.x], near, extra_lights)
	stats["light_us"] = Time.get_ticks_usec() - t0
	var t_items := Time.get_ticks_usec()
	stats["cells"] = seen.size()
	stats["lights"] = near.size()
	_glows.clear()
	for c in seen:
		var id := id_at(c.x, c.y)
		var iso := iso_of(id)
		var shape: String = str(iso.get("shape", ""))
		if shape in FLAT and shape not in ["floor", "inlay"]:
			_draw_flat(c.x, c.y, id, iso)
	var items := []
	for it in _order:
		for c in it["cells"]:
			if seen.has(c):
				items.append(it)
				break
	for e in figures():
		var fig := {"depth": e["rx"] + e["ry"] + 0.5, "x": e["rx"], "figure": true, "e": e, "box": View.cell_box(e["rx"], e["ry"])}
		var at := items.size()
		for i in items.size():
			if items[i]["depth"] > fig["depth"] or (items[i]["depth"] == fig["depth"] and items[i]["x"] > fig["x"]):
				at = i
				break
		items.insert(at, fig)
		View.place_among_near(items, fig)
	# Standing things go to slices drawn in order after the floor: a run of pieces, then the glow of the
	# last one if it glows (added to what is beneath), then the next run. So a glow lights what is
	# behind its source and is covered by what stands in front of it.
	stats["items_us"] = Time.get_ticks_usec() - t_items
	var t_build := Time.get_ticks_usec()
	build_slices(items)
	stats["build_us"] = Time.get_ticks_usec() - t_build
	while _slice_nodes.size() < _slices.size():
		var n := Slice.new()
		n.view = self
		add_child(n)
		_slice_nodes.append(n)
	for i in _slice_nodes.size():
		var n: Slice = _slice_nodes[i]
		n.data = _slices[i] if i < _slices.size() else {"glow": false, "items": []}
		n.set_glow(bool(n.data["glow"]))
		if n.data.get("shaded", false):
			n.material = _stand_mat
			var ts := Time.get_ticks_usec()
			var sig := _slice_sig(n.data)
			stats["sig_us"] = int(stats.get("sig_us", 0)) + Time.get_ticks_usec() - ts
			if sig == n.sig:
				continue  # nothing in it changed: the light moves on the graphics card
			n.sig = sig
		else:
			n.sig = ""
		n.queue_redraw()
	stats["draw_us"] = Time.get_ticks_usec() - t0  # the map's own part; the slices draw after it
	stats["slices"] = _slices.size()
	stats["draws"] = int(stats.get("draws", 0)) + 1


# ---------- the floor, drawn once per level and lit on the graphics card ----------

## Forget every built floor (a new world, new art): they are built again when shown.
func _drop_floors() -> void:
	for lv in _floor_levels.values():
		for n in lv.get("chunks", []):
			n.queue_free()
	_floor_levels.clear()


## Show level n's floor (building it the first time) and give the shader its light.
func _show_floor(n: int) -> void:
	if _floor_mat == null:
		_floor_mat = ShaderMaterial.new()
		_floor_mat.shader = FLOOR_SHADER
		_stand_mat = ShaderMaterial.new()
		_stand_mat.shader = STAND_SHADER
		_pal_img = Image.create(256, 1, false, Image.FORMAT_RGBA8)
		_pal_tex = ImageTexture.create_from_image(_pal_img)
		_pal.clear()
	_sig_epoch += 1
	var lv: Dictionary = _floor_levels.get(n, {})
	_floor_levels[n] = lv
	if not lv.has("chunks"):
		lv["chunks"] = _build_floor_chunks()
		lv["atlas"] = _make_stand_atlas()
	_stand_atlas = lv.get("atlas", {})
	for other in _floor_levels:
		for c in _floor_levels[other].get("chunks", []):
			c.visible = other == n
	_bake_floor_light()


## The floor of the level shown, cut into bands of CHUNK rows: a shaded node (the floor, lit by the
## shader) and an unshaded one (the self-lit masks of glinting tiles) each.
func _build_floor_chunks() -> Array:
	var groups := {}
	var map: Array = world["map"]
	for y in map.size():
		for x in String(map[y]).length():
			var id := id_at(x, y)
			if id == "" or str(iso_of(id).get("shape", "")) == "block":
				continue
			var key := y / CHUNK
			if not groups.has(key):
				groups[key] = []
			# the id and picture with it, worked out once: a chunk may redraw while another level is shown
			groups[key].append([Vector2i(x, y), id, _floor_tex(Vector2i(x, y), id)])
	_floor_atlas = _make_floor_atlas(groups)
	var out := []
	for key in groups:
		var glows: bool = not no_glow and groups[key].any(func(c): return c[2] != null and _self_lit_of(c[2]) != null)
		for glow in ([false, true] if glows else [false]):
			var n := FloorChunk.new()
			n.view = self
			n.cells = groups[key]
			n.glow = glow
			n.show_behind_parent = true
			n.material = null if glow else _floor_mat
			if not glow and not _floor_atlas.is_empty():
				n.set_meta("atlas", _floor_atlas["tex"])
				n.set_meta("atlas_at", _floor_atlas["at"])
			add_child(n)
			out.append(n)
	return out


## The standing art of the level shown (every frame of every piece, wall piece and thing on furniture,
## with their self-lit masks) in one texture, so a shaded slice draws from one texture and batches.
func _make_stand_atlas() -> Dictionary:
	var texs := []
	var add := func(t):
		if t is Texture2D and t not in texs and t.get_width() <= 2040:
			texs.append(t)
			var g := _self_lit_of(t)
			if g and g not in texs:
				texs.append(g)
	var add_frames := func(id: String):
		if id == "":
			return
		add.call(sprite_for(id)[0])
		var f: Dictionary = frames_of(id)
		for t in f["loop"] + f["rare"]:
			add.call(t)
	for c in _special:
		var id := id_at(c.x, c.y)
		add_frames.call(id)
		if id == "wall" or id == "window":
			add_frames.call(wall_name_at(c.x, c.y))
		if _on.has(c):
			add_frames.call(_on[c])
	var out := _pack_atlas(texs, 2048, 4)
	if not out.is_empty():
		out["pal"] = {}  # Color -> its texel in the palette row at the bottom (drawn shapes' colours)
	return out


## Textures packed in rows (a 2-pixel gap round each, so nearest sampling never reaches a neighbour)
## into one: {"tex": ImageTexture, "at": {Texture2D: Rect2}}, or {} with nothing to pack.
func _pack_atlas(texs: Array, width: int, spare_rows: int = 0) -> Dictionary:
	var places := {}
	var x := 0
	var y := 0
	var row_h := 0
	for t in texs:
		var w := int(t.get_width())
		var h := int(t.get_height())
		if x + w + 2 > width:
			x = 0
			y += row_h + 2
			row_h = 0
		places[t] = Vector2i(x, y)
		x += w + 2
		row_h = maxi(row_h, h)
	if places.is_empty() and spare_rows == 0:
		return {}
	var img := Image.create(width, y + row_h + 2 + spare_rows, false, Image.FORMAT_RGBA8)
	var at := {}
	for t in texs:
		var src: Image = t.get_image()
		if src == null:
			continue
		src.convert(Image.FORMAT_RGBA8)
		img.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), places[t])
		at[t] = Rect2(places[t], src.get_size())
	return {"tex": ImageTexture.create_from_image(img), "img": img, "at": at, "pal_y": y + row_h + 2}


## Every floor picture this level uses, side by side in one texture, and where each lies in it.
func _make_floor_atlas(groups: Dictionary) -> Dictionary:
	var texs := []
	for key in groups:
		for c in groups[key]:
			var t: Texture2D = c[2]
			if t and t not in texs:
				texs.append(t)
	if texs.is_empty():
		return {}
	var w := 0
	var h := 0
	for t in texs:
		w += int(t.get_width()) + 2
		h = maxi(h, int(t.get_height()))
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var at := {}
	var x := 0
	for t in texs:
		var src: Image = t.get_image()
		if src == null:
			continue
		src.convert(Image.FORMAT_RGBA8)
		img.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i(x, 0))
		at[t] = Rect2(x, 0, src.get_width(), src.get_height())
		x += src.get_width() + 2  # a gap, so nearest sampling never picks up a neighbour
	return {"tex": ImageTexture.create_from_image(img), "at": at}


## The base light per cell (the room, plus every steady light), one pixel per cell, for the shader;
## and the lights that move, as its arrays. Again when the level, the world or the daylight changes.
func _bake_floor_light() -> void:
	if _floor_mat == null:
		return
	var map: Array = world["map"]
	var size := Vector2i(0, map.size())
	for row in map:
		size.x = maxi(size.x, String(row).length())
	if size.x == 0 or size.y == 0:
		return
	var baked := _base.map(func(row): return row.duplicate())
	var moving := []
	for l in _lights:
		if str(l.get("kind", "steady")) != "steady":
			moving.append(l)
			continue
		var r: float = l["radius"]
		for y in range(maxi(0, int(l["y"] - r)), mini(size.y, int(l["y"] + r) + 1)):
			for x in range(maxi(0, int(l["x"] - r)), mini(String(map[y]).length(), int(l["x"] + r) + 1)):
				baked[y][x] = Lighting.add_light(baked[y][x], l, l["strength"] * Lighting.dark_share(l), x, y)
	var img := Image.create(size.x, size.y, false, Image.FORMAT_RGBF)
	for y in size.y:
		for x in String(map[y]).length():
			var v: Vector3 = baked[y][x]
			img.set_pixel(x, y, Color(v.x, v.y, v.z))
	_light_param("base_light", ImageTexture.create_from_image(img))
	_light_param("grid_size", size)
	_light_param("outside", Lighting.AMBIENT)
	var kinds := {"flicker": 1, "pulse": 2, "strobe": 3, "shift": 4, "daylight": 5}
	var pos := []
	var rgb := []
	var rgb2 := []
	var par := []
	for l in moving.slice(0, MAX_SHADER_LIGHTS):
		pos.append(Vector4(l["x"], l["y"], l["radius"], l["strength"]))
		rgb.append(Vector4(l["rgb"].x, l["rgb"].y, l["rgb"].z, kinds.get(str(l["kind"]), 0)))
		rgb2.append(Vector4(l["rgb2"].x, l["rgb2"].y, l["rgb2"].z, l["period"]))
		par.append(Vector4(l["depth"], l["every"], l["flash"], 1.0 if l.get("dark", false) else 0.0))
	while pos.size() < MAX_SHADER_LIGHTS:
		for a in [pos, rgb, rgb2, par]:
			a.append(Vector4.ZERO)
	_light_param("n_lights", mini(moving.size(), MAX_SHADER_LIGHTS))
	_light_param("l_pos", pos)
	_light_param("l_rgb", rgb)
	_light_param("l_rgb2", rgb2)
	_light_param("l_par", par)


## One light value on both shaders (the floor's and the standing things').
func _light_param(name: String, value) -> void:
	if _floor_mat:
		_floor_mat.set_shader_parameter(name, value)
	if _stand_mat:
		_stand_mat.set_shader_parameter(name, value)


## What changes every frame: the clock, the daylight, and the lights that move with someone.
func _floor_uniforms_now() -> void:
	if _floor_mat == null:
		return
	_light_param("t", time)
	_light_param("day", Lighting.dayness())
	var pos := []
	var rgb := []
	for l in extra_lights.slice(0, 4):
		pos.append(Vector4(l["x"], l["y"], l["radius"], l["strength"]))
		rgb.append(Vector4(l["rgb"].x, l["rgb"].y, l["rgb"].z, 0.0))
	while pos.size() < 4:
		pos.append(Vector4.ZERO)
		rgb.append(Vector4.ZERO)
	_light_param("n_extra", mini(extra_lights.size(), 4))
	_light_param("e_pos", pos)
	_light_param("e_rgb", rgb)


## One floor cell, unlit (the shader lights it), on a chunk: its tile with the cell's small brightness
## difference in the vertex colour; or, for the glow pass, only its self-lit mask.
## The picture a floor cell draws with (as _draw_floor), or null for the drawn diamond.
func _floor_tex(c: Vector2i, id: String) -> Texture2D:
	var shape: String = str(iso_of(id).get("shape", ""))
	var tex: Texture2D = null
	if shape == "inlay":
		tex = sprite_for(id)[0]
	return tex if tex else floor_at(c.x, c.y)  # glint: the room's floor; its motes lie on it (_draw_flat)


func _draw_floor_cell(canvas: CanvasItem, c: Vector2i, id: String, tex: Texture2D, glow: bool) -> void:
	var iso := iso_of(id)
	var at := View.to_screen(c.x, c.y)

	if glow:
		var g := _self_lit_of(tex) if tex else null
		if g:
			canvas.draw_texture_rect(g, Rect2(at - tex.get_size() / 2.0, tex.get_size()), false)
		return
	var k := 0.93 + 0.14 * Palette.cell_hash(c.x * 3 + 1, c.y * 7 + 2)
	var code := Color(k, c.x / 256.0, c.y / 256.0)  # for floor_light.gdshader: brightness, then the cell
	if tex:
		var dest := Rect2(at - tex.get_size() / 2.0, tex.get_size())
		var region = canvas.get_meta("atlas_at", {}).get(tex)
		if region is Rect2:
			canvas.draw_texture_rect_region(canvas.get_meta("atlas"), dest, region, code)
		else:
			canvas.draw_texture_rect(tex, dest, false, code)
		return
	var was := _canvas
	_canvas = canvas
	var base := Palette.col(iso.get("floor", "glass"))
	_diamond(at, 1.0, Color((0.85 + Palette.cell_hash(c.x, c.y) * 0.3) * (base.r + base.g + base.b) / 4.8, c.x / 256.0, c.y / 256.0))
	_canvas = was


## A piece of the floor, drawn once (its cells, unlit) and lit by floor_light.gdshader; the engine
## leaves it out when it is off screen.
class FloorChunk extends Node2D:
	var view: Node2D
	var cells := []
	var glow := false

	func _draw() -> void:
		for c in cells:
			view._draw_floor_cell(self, c[0], c[1], c[2], glow)


## The part of the map on screen, in this node's coordinates, with a margin for tall things (walls,
## shelves) whose cell is just below the bottom edge and for glows reaching in from the sides. Without a
## viewport (unit tests) it is everything.
func visible_rect() -> Rect2:
	var cam := get_viewport().get_camera_2d() if is_inside_tree() else null
	if cam == null:
		return Rect2(-1e6, -1e6, 2e6, 2e6)
	# where the camera is going (main.gd follows the owner), not where it is: it eases behind
	var centre := View.to_screen(player["rx"], player["ry"]) - Vector2(0, 20)
	var half := get_viewport_rect().size / (2.0 * cam.zoom)
	return Rect2(centre - half, half * 2.0).grow_individual(160, 96, 160, 200)


## Cut the standing things (back to front) into slices: runs of pieces, each glowing piece ending its
## run and followed by its glows. Sets _slices and _glows.
func build_slices(items: Array) -> void:
	_slices.clear()
	var run := []
	var shaded := true
	for item in items:
		var sh := _is_shaded(item)
		if sh != shaded and not run.is_empty():
			_slices.append({"glow": false, "shaded": shaded, "items": run})
			run = []
		shaded = sh
		run.append(item)
		var g := _glows_of(item)
		if not g.is_empty():
			_slices.append({"glow": false, "shaded": shaded, "items": run})
			_slices.append({"glow": true, "glows": g})
			run = []
	_slices.append({"glow": false, "shaded": shaded, "items": run})
	_glows.clear()
	for sl in _slices:
		if sl["glow"]:
			_glows.append_array(sl["glows"])


## Whether a standing thing is lit on the graphics card (a shaded slice): everything but the figures
## (they move every frame anyway) and walls with a window or a painting (lit by the floor in front of
## them, and the window by the hour), which keep script light.
func _is_shaded(item: Dictionary) -> bool:
	if item.has("e"):
		return false
	for cell in item["cells"]:
		if _paintings.has(cell) or id_at(cell.x, cell.y) == "window":
			return false
	return true


## What a shaded slice shows, as a string: it draws again only when this changes (a flame's frame, a
## wall fading as the owner passes behind it, a new piece), not when a light flickers.
func _slice_sig(sl: Dictionary) -> String:
	var parts := PackedStringArray([str(_sig_epoch), str(snappedf(Lighting.dayness(), 0.02))])
	for item in sl["items"]:
		if not item.has("moves"):  # once per floor: whether its art can change (frames, an unlit candle)
			item["moves"] = _item_moves(item)
			item["tall"] = item["cells"].any(func(c): return float(iso_of(id_at(c.x, c.y)).get("h", 0)) > 20)
		if not item["moves"]:
			parts.append(str(item["cells"][0]))
			if item["tall"]:  # a tall piece changes only by fading as the owner passes behind it
				for cell in item["cells"]:
					if _cut_at(cell.x, cell.y, 21.0):
						parts.append("cut%d,%d" % [cell.x, cell.y])
			continue
		var piece: Vector2i = item["cells"][0]
		for cell in item["cells"]:
			var id := id_at(cell.x, cell.y)
			parts.append("%d,%d:%s" % [cell.x, cell.y, id])
			var s := sprite_at(id, piece)
			if id == "wall" or id == "window":
				var name := wall_name_at(cell.x, cell.y)
				if name != "":
					s = [Frames.pick(frames_of(name), time, piece), true]
			if s[0]:
				parts.append(str(s[0].get_rid().get_id()))
			if _cut_at(cell.x, cell.y, float(iso_of(id).get("h", 0))):
				parts.append("cut")
			if _on.has(cell):
				var o := sprite_at(_on[cell], cell)
				parts.append(_on[cell] + (str(o[0].get_rid().get_id()) if o[0] else ""))
	return "|".join(parts)


## Whether a standing piece can look different from one frame to the next (not counting light, which
## the shader does): art with frames (its own, a wall piece's, what stands on it) or tall enough to be
## faded when the owner walks behind it.
func _item_moves(item: Dictionary) -> bool:
	for cell in item["cells"]:
		var id := id_at(cell.x, cell.y)
		if _animated(id):
			return true
		if (id == "wall" or id == "window") and _animated(wall_name_at(cell.x, cell.y)):
			return true
		if _on.has(cell) and _animated(_on[cell]):
			return true
		if _light_by_cell.has(cell) and _light_by_cell[cell].get("dark", false):
			return true  # a dark_only candle: unlit by day
	return false


## Whether a piece's art has frames (frames_of: more than its still, or rare ones).
func _animated(id: String) -> bool:
	if id == "":
		return false
	var f: Dictionary = frames_of(id)
	return f["loop"].size() > 1 or not f["rare"].is_empty()


## Whether a tall thing at (x, y) is faded and cut down because someone is just behind it: the owner,
## Tally, Vellum or Brass (Tally's bug list, 9 Dec item 7: the walls cut away only around the owner,
## so a talk with Tally beside a wall needed finagling).
func _cut_at(x: int, y: int, h: float) -> bool:
	if h <= 20:
		return false
	if _hides(x, y, h, player):
		return true
	if int(tally.get("level", 0)) == shown and _hides(x, y, h, tally):
		return true
	if not ghost.is_empty() and int(ghost.get("level", 0)) == shown and _hides(x, y, h, ghost):
		return true
	if residents:  # as figures(), without building its list once a tall cell
		for f in [residents.cat, residents.brass, residents.imp]:
			if not f.get("hidden", false) and int(f.get("level", 0)) == shown and _hides(x, y, h, f):
				return true
	return false


## Whether a tall thing at (x, y) hides figure f. Only what really hides them (OWNER, 8 Dec: the old
## cone, 7 cells deep and widening, cut walls that hid nothing): a tall thing drawn after the figure
## whose picture overlaps theirs on screen. Across: the piece is a cell wide (64 px) and the figure
## about CUT_FIGURE_W, so they overlap when their centres are under (64 + CUT_FIGURE_W) / 2 apart. Up:
## its top (h above its diamond's bottom corner) comes above the figure's feet.
static func _hides(x: int, y: int, h: float, f: Dictionary) -> bool:
	var ahead: float = x + y - (float(f["rx"]) + float(f["ry"]))
	if ahead <= 0:
		return false
	var across := absf(x - y - (float(f["rx"]) - float(f["ry"]))) * View.TW / 2.0
	return across < (View.TW + CUT_FIGURE_W) / 2.0 and ahead * View.TH / 2.0 < h + View.TH / 2.0


## How a draw in a shaded slice is lit (standing_light.gdshader): mode 0 unlit, 1 a sprite, or a
## drawn shape's k / 2; the cell being drawn; alpha.
func _code(mode: float, alpha: float = 1.0) -> Color:
	return Color(mode, _shade_cell.x / 256.0, _shade_cell.y / 256.0, alpha)


## Where a colour sits in the palette texture (a new one is added), as a UV.
func _pal_uv(c: Color) -> Vector2:
	var key := Color(c.r, c.g, c.b, 1.0)
	if not _stand_atlas.is_empty():  # the colour's texel in the atlas's palette row: one texture for the slice
		var pal: Dictionary = _stand_atlas["pal"]
		var img: Image = _stand_atlas["img"]
		if not pal.has(key):
			var i := pal.size() % img.get_width()
			pal[key] = i
			img.set_pixel(i, int(_stand_atlas["pal_y"]), key)
			_stand_atlas["tex"].update(img)
		return Vector2((float(pal[key]) + 0.5) / img.get_width(), (float(_stand_atlas["pal_y"]) + 0.5) / img.get_height())
	if not _pal.has(key):
		var i := _pal.size() % 256
		_pal[key] = i
		_pal_img.set_pixel(i, 0, key)
		_pal_tex.update(_pal_img)
	return Vector2((float(_pal[key]) + 0.5) / 256.0, 0.5)


## A drawn shape in a shaded slice: its colour lit by the cell's light times k (Lighting.lit).
func _shaded_polygon(points: PackedVector2Array, base: Color, k: float, alpha: float) -> void:
	var uv := _pal_uv(base)
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var code := _code(k / 2.0, alpha)
	for i in points.size():
		uvs.append(uv)
		cols.append(code)
	if points.size() <= 4 and not _stand_atlas.is_empty():
		_canvas.draw_primitive(points, cols, uvs, _stand_atlas["tex"])  # batches with the slice's sprites
		return
	_canvas.draw_colored_polygon(points, code, uvs, _pal_tex)


## One standing thing (a piece's cells and what stands on them, or a figure), drawn on _canvas.
func _draw_item(item: Dictionary) -> void:
	if item.has("e"):
		_draw_figure(item["e"])
		return
	for cell in item["cells"]:
		_draw_standing(cell.x, cell.y, id_at(cell.x, cell.y), item["cells"][0])
		if id_at(cell.x, cell.y) == "window":
			_draw_window(cell)
		if _paintings.has(cell):
			_draw_painting(cell)
		if _on.has(cell):
			_draw_on(cell)


## The glows a standing thing gives this frame: a flame's (iso.js glow()) and the halos of lit pieces
## and of lit things standing on it. [[centre, radius, colour, alpha]]
func _glows_of(item: Dictionary) -> Array:
	var out := []
	if item.has("e"):
		return out
	if not item.has("glows"):  # once per floor: a flame, a lit piece with a halo, or a lit thing on it
		item["glows"] = item["cells"].any(func(c): return iso_of(id_at(c.x, c.y)).get("shape") == "flame" or _light_by_cell.has(c) or _on.has(c))
	if not item["glows"]:
		return out
	for cell in item["cells"]:
		var id := id_at(cell.x, cell.y)
		var iso := iso_of(id)
		var at := View.to_screen(cell.x, cell.y)
		var h := float(iso.get("h", 0))
		var share := Lighting.dark_share(_light_by_cell.get(cell))  # a dark_only light by day: 0
		if iso.get("shape") == "flame" and not hidden_by_sprite(id) and share > 0.0:
			var flick := 0.8 + 0.2 * sin(time * 13 + cell.x) * sin(time * 9 + cell.y)
			out.append([at - Vector2(0, float(iso.get("glowAt", (h if h > 0 else 14.0) + 6))), 30.0 * flick, Palette.col("emberGlow"), 0.5 * share])
		var lit = iso.get("light")
		if lit is Dictionary and lit.get("halo") and _light_by_cell.has(cell):
			out.append(halo_of(_light_by_cell[cell], lit, at, h))
		if _on.has(cell):
			var top := surface_top(cell)
			var on_iso := iso_of(_on[cell])
			var on_lit = on_iso.get("light")
			if top >= 0.0 and on_lit is Dictionary and on_lit.get("halo") and _on_light.has(cell):
				out.append(halo_of(_on_light[cell], on_lit, at - Vector2(0, top), float(on_iso.get("h", 0))))
	return out


## A slice of the standing scene, drawn in order after the floor (see _draw): a run of pieces drawn
## normally, or one piece's glows drawn added to what is beneath.
class Slice extends Node2D:
	var view: Node2D
	var data := {"glow": false, "items": []}
	var sig := ""  # what it last drew, for a shaded slice (world_view._slice_sig)
	var _tex: GradientTexture2D
	var _add: CanvasItemMaterial

	func _ready() -> void:
		_add = CanvasItemMaterial.new()
		_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_tex = GradientTexture2D.new()
		_tex.gradient = g
		_tex.fill = GradientTexture2D.FILL_RADIAL
		_tex.fill_from = Vector2(0.5, 0.5)
		_tex.fill_to = Vector2(1.0, 0.5)
		_tex.width = 64
		_tex.height = 64

	func set_glow(on: bool) -> void:
		material = _add if on else null

	func _draw() -> void:
		if data["glow"]:
			for g in data["glows"]:
				var r: float = g[1]
				var c: Color = g[2]
				c.a = g[3]
				draw_texture_rect(_tex, Rect2(g[0] - Vector2(r, r), Vector2(r, r) * 2), false, c)
			return
		var t0 := Time.get_ticks_usec()
		view._canvas = self
		view._shading = bool(data.get("shaded", false))
		for item in data["items"]:
			view._draw_item(item)
		view._shading = false
		view._canvas = view
		view.stats["standing_us"] = int(view.stats.get("standing_us", 0)) + Time.get_ticks_usec() - t0


func _draw_floor(x: int, y: int, id: String, iso: Dictionary) -> void:
	var at := View.to_screen(x, y)
	var shape: String = str(iso.get("shape", ""))
	var tex: Texture2D = null
	if shape == "inlay":
		tex = sprite_for(id)[0]
	if tex == null:
		tex = floor_at(x, y)  # glint: the room's floor; its motes lie on it (_draw_flat)
	# a slight per-tile difference in brightness, so the floor never looks stamped (as iso.js)
	var k := 0.93 + 0.14 * Palette.cell_hash(x * 3 + 1, y * 7 + 2)
	var light: Vector3 = _light[y][x]
	if tex:
		_draw_lit(tex, at - tex.get_size() / 2.0, 1.0, Lighting.sprite_factor(light * k))
		return
	var base := Palette.col(iso.get("floor", "glass"))
	_diamond(at, 1.0, Lighting.lit(base, light, 0.85 + Palette.cell_hash(x, y) * 0.3))


func _draw_flat(x: int, y: int, id: String, iso: Dictionary) -> void:
	var s := sprite_at(id, Vector2i(x, y))
	if s[0]:
		_draw_sprite(s[0], at_anchor(id, s), View.to_screen(x, y), _factor(id, s, _light[y][x]))
		return
	# placeholder: a smaller diamond in the tile's colour (doors, mats, papers, the pool, stairs)
	_diamond(View.to_screen(x, y), 0.8, Lighting.lit(Palette.col(iso.get("color", "iron")), _light[y][x]))


## `piece` is the first cell of the piece this cell belongs to (its own cell when alone): the
## place whose phase its frames take.
func _draw_standing(x: int, y: int, id: String, piece: Vector2i = Vector2i(-1, -1)) -> void:
	var iso := iso_of(id)
	if hidden_by_sprite(id):
		return
	var at := View.to_screen(x, y)
	var light: Vector3 = _light[y][x]
	var h := float(iso.get("h", 0))
	_shade_cell = Vector2i(x, y)
	# Tall things in front of the owner are faded and cut down, so the owner never vanishes behind a wall.
	var cut := _cut_at(x, y, h)
	var place := piece if piece.x >= 0 else Vector2i(x, y)
	var s := sprite_at(id, place)
	var mirrored := false
	if id == "wall" or id == "window":  # the wall piece by its neighbours (walls.gd), with its own frames (a mouse hole)
		var piece_drawn := wall_drawn_at(x, y, cut)
		var name: String = piece_drawn[0]
		if name != "":
			s = [Frames.pick(frames_of(name), time, place), true]
			mirrored = piece_drawn[1]
	if s[0] and cut and (id == "wall" or id == "window"):  # cut away to a stump, its cut face on top (Tally's 8 Dec item 11)
		_draw_sprite(s[0], at_anchor(id, s), at, _factor(id, s, light), 1.0, mirrored, at.y - STUMP)
		_stump_cap(s[0], at_anchor(id, s), at, _factor(id, s, light), mirrored)
		return
	if s[0]:
		var factor := _factor(id, s, light)
		if cut:
			factor.a = 0.3
		# a dark_only light (a candle in a room that follows the day): its flame's glow fades with the
		# light, and by full day the flame stands still on its first frame
		var share := Lighting.dark_share(_light_by_cell.get(Vector2i(x, y)))
		if share < 1.0 and s[1]:
			if share <= 0.0:
				s[0] = sprite_for(id)[0]
			var unlit := _unlit_of(s[0])  # the sprite with its flame (_glow.png pixels) taken out
			if unlit:
				_draw_sprite(unlit, at_anchor(id, s), at, factor, 0.0)
				if share <= 0.0:
					return
				factor.a *= share  # the flame fading in over it
		_draw_sprite(s[0], at_anchor(id, s), at, factor, share, mirrored)
		return
	var f := 1.0 if iso.get("shape") == "block" else float(iso.get("f", 0.6))
	var alpha := 1.0
	if cut:
		alpha = 0.55 if iso.get("shape") == "block" else 0.28
		h = minf(h, 10)
	_box(at, f, h, Palette.col(iso.get("color", "iron")), light, alpha)


## The top of a wall cut down to a stump: the wall's own stone cap (the top TH rows of its sprite),
## lowered onto the stump, so a cut wall reads as a low wall of the same stone and a thick block of
## walls as a low plinth, not a dark slab (OWNER, 8 Dec, after #153).
func _stump_cap(tex: Texture2D, anchor_scale: Array, at: Vector2, factor: Color, mirrored: bool) -> void:
	var k: float = anchor_scale[1]
	var a: Vector2 = anchor_scale[0]
	if mirrored:
		a.x = tex.get_width() - a.x
	var pos := at - a * k
	var drop := (tex.get_height() - View.TH) * k - STUMP  # the wall's height above its floor, less the stump
	pos.y += drop
	_draw_lit(tex, pos, k, factor, pos.y + View.TH * k, 1.0, mirrored)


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


## How a sprite is tinted by its cell's light; `iso.lit: false` opts an iso.sprite out (drop-ins never).
func _factor(id: String, s: Array, light: Vector3) -> Color:
	if not s[1] and iso_of(id).get("lit", true) == false:
		return Color.WHITE
	if _shading:
		return LIT_MARK  # the shader lights it (_draw_lit turns this into a code)
	return Lighting.sprite_factor(light)


func _draw_sprite(tex: Texture2D, anchor_scale: Array, at: Vector2, factor: Color, glow: float = 1.0, mirrored: bool = false, below: float = -INF) -> void:
	var k: float = anchor_scale[1]
	var a: Vector2 = anchor_scale[0]
	if mirrored:  # flipped about the anchor (a jamb: the anchor is the picture's middle)
		a.x = tex.get_width() - a.x
	_draw_lit(tex, at - a * k, k, factor, INF, glow, mirrored, below)


## A sprite multiplied by `factor` (above 1 brightens, as the browser's "lighter" pass), then its
## self-lit pixels, if it has a _glow.png, at full colour on top.
## A sprite at `pos`, scaled by k and lit; with `cut`, only what lies above that screen y (a seat's
## front edge).
## `glow` (0 to 1) scales the self-lit pass: a dark_only flame by day shows none of it.
func _draw_lit(tex: Texture2D, pos: Vector2, k: float, factor: Color, cut: float = INF, glow: float = 1.0, mirrored: bool = false, below: float = -INF) -> void:
	var size := tex.get_size() * k
	var lit_sprite := factor != Color.WHITE  # an unlit piece needs no self-lit pass on top
	var glow_mod := Color(1, 1, 1, minf(glow, 1.0))
	if _shading:  # in a shaded slice the colour carries a code, and standing_light.gdshader lights it
		factor = _code(1.0 if Color(factor.r, factor.g, factor.b) != Color(1, 1, 1) else 0.0, factor.a)
		glow_mod = _code(0.0, minf(glow, 1.0))
	var dest := Rect2(pos, size)
	var src := Rect2(Vector2.ZERO, tex.get_size())
	if cut < pos.y + size.y:
		var keep := maxf(cut - pos.y, 0.0)
		dest = Rect2(pos, Vector2(size.x, keep))
		src = Rect2(Vector2.ZERO, Vector2(tex.get_width(), keep / k))
	if below > pos.y:  # only what lies below that screen y (a wall cut down to a stump)
		var drop := minf(below - pos.y, size.y)
		dest = Rect2(Vector2(pos.x, pos.y + drop), Vector2(size.x, size.y - drop))
		src = Rect2(Vector2(0, drop / k), Vector2(tex.get_width(), (size.y - drop) / k))
	if mirrored:  # a negative width draws the picture flipped left to right
		dest = Rect2(dest.position.x + dest.size.x, dest.position.y, -dest.size.x, dest.size.y)
	_draw_region(tex, dest, src, factor)
	var g := _self_lit_of(tex)
	if g and lit_sprite and glow > 0.0:
		_draw_region(g, dest, src, glow_mod)


## Part of a texture into dest: from the level's standing atlas in a shaded slice (so the slice batches),
## else from the texture itself.
func _draw_region(tex: Texture2D, dest: Rect2, src: Rect2, modulate: Color) -> void:
	if dest.size.x < 0:  # flipped left to right: a negative width draws nothing in a lit slice, so mirror
		# the canvas about the picture's middle and draw it the right way round
		var mid := dest.position.x + dest.size.x / 2.0
		_canvas.draw_set_transform(Vector2(2.0 * mid, 0.0), 0.0, Vector2(-1.0, 1.0))
		_draw_region(tex, Rect2(dest.position.x + dest.size.x, dest.position.y, -dest.size.x, dest.size.y), src, modulate)
		_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	if _shading and not _stand_atlas.is_empty():
		var r = _stand_atlas["at"].get(tex)
		if r is Rect2:
			_canvas.draw_texture_rect_region(_stand_atlas["tex"], dest, Rect2(r.position + src.position, src.size), modulate)
			return
	if src.size == tex.get_size() and src.position == Vector2.ZERO:
		_canvas.draw_texture_rect(tex, dest, false, modulate)
	else:
		_canvas.draw_texture_rect_region(tex, dest, src, modulate)


## The sprite cut to its _glow.png mask's alpha, or null. Only drop-ins have masks (tile-spec.md);
## a mask of another size is ignored, as in the browser.
func _self_lit_of(tex: Texture2D) -> Texture2D:
	if no_glow:
		return null
	if _self_lit.has(tex):
		return _self_lit[tex]
	_self_lit[tex] = null
	for name in world.get("assets", []):
		if not name.ends_with("_glow.png") or texture(asset_path(name.replace("_glow.png", ".png"))) != tex:
			continue
		var mask := Image.load_from_file(web_dir.path_join(asset_path(name)))
		var img := tex.get_image()
		if mask == null or mask.get_size() != img.get_size():
			break
		img.convert(Image.FORMAT_RGBA8)
		mask.convert(Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				c.a *= mask.get_pixel(x, y).a
				img.set_pixel(x, y, c)
		_self_lit[tex] = ImageTexture.create_from_image(img)
		break
	return _self_lit[tex]


## The sprite with its self-lit pixels (_glow.png mask) taken out, or null when it has no mask: an
## unlit candle (a dark_only light by day).
func _unlit_of(tex: Texture2D) -> Texture2D:
	if _unlit.has(tex):
		return _unlit[tex]
	_unlit[tex] = null
	var was := no_glow
	no_glow = false
	var lit_px := _self_lit_of(tex)
	no_glow = was
	if lit_px:
		var img := tex.get_image()
		img.convert(Image.FORMAT_RGBA8)
		var mask := lit_px.get_image()
		var w := img.get_width()
		var h := img.get_height()
		var bottom := -1  # the flame's lowest row
		for y in h:
			for x in w:
				if mask.get_pixel(x, y).a > 0.0:
					bottom = y
		for y in h:
			for x in w:
				var c := img.get_pixel(x, y)
				var m := mask.get_pixel(x, y).a
				if y <= bottom and (c.r + c.g + c.b) / 3.0 > 0.45:
					m = 1.0  # a bright pixel up where the flame is (its pale edge, a spark): out too; the dark wick stays
				c.a *= 1.0 - m
				img.set_pixel(x, y, c)
		_unlit[tex] = ImageTexture.create_from_image(img)
	return _unlit[tex]


func _diamond(c: Vector2, f: float, colour: Color) -> void:
	var w := View.TW * f / 2.0
	var h := View.TH * f / 2.0
	_canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -h), c + Vector2(w, 0), c + Vector2(0, h), c + Vector2(-w, 0)]), colour)


## An upright box on the tile: south-west face, south-east face and top, shaded as iso.js box().
func _box(c: Vector2, f: float, height: float, base: Color, light: Vector3, alpha: float = 1.0) -> void:
	var w := View.TW * f
	var h := View.TH * f
	var L := c + Vector2(-w / 2, 0)
	var R := c + Vector2(w / 2, 0)
	var B := c + Vector2(0, h / 2)
	var up := Vector2(0, -height)
	if _shading:  # the shader lights the faces (Lighting.lit with k)
		var tw := View.TW * f / 2.0
		var th := View.TH * f / 2.0
		var top := c + up
		_shaded_polygon(PackedVector2Array([L, B, B + up, L + up]), base, 0.8, alpha)
		_shaded_polygon(PackedVector2Array([B, R, R + up, B + up]), base, 0.55, alpha)
		_shaded_polygon(PackedVector2Array([top + Vector2(0, -th), top + Vector2(tw, 0), top + Vector2(0, th), top + Vector2(-tw, 0)]), base, 1.25, alpha)
		return
	var faded := func(k: float) -> Color:
		var col := Lighting.lit(base, light, k)
		col.a = alpha
		return col
	_canvas.draw_colored_polygon(PackedVector2Array([L, B, B + up, L + up]), faded.call(0.8))
	_canvas.draw_colored_polygon(PackedVector2Array([B, R, R + up, B + up]), faded.call(0.55))
	_diamond(c + up, f, faded.call(1.25))


## A character: a ring under the owner, a shadow, then the sprite or the browser's placeholder
## figure (a robe and a head, or a hood). Lit by its cell, never darker than CREATURE_MIN.
func _draw_figure(e: Dictionary) -> void:
	var def: Dictionary = world.get("creatures", {}).get(e["kind"], {})
	var iso: Dictionary = def.get("iso", {})
	var at := View.to_screen(e["rx"], e["ry"])
	var cell := Vector2i(roundi(e["rx"]), roundi(e["ry"]))
	var light: Vector3 = _light[cell.y][cell.x] if cell.y >= 0 and cell.y < _light.size() and cell.x >= 0 and cell.x < _light[cell.y].size() else Lighting.AMBIENT
	light = light.max(Lighting.CREATURE_MIN)
	if e["kind"] == "cat":
		_draw_cat(e, at - Vector2(0, float(e.get("lift", 0))), iso, light)
		return
	if e["kind"] == "imp":
		_draw_imp(e, at, iso, light)
		return
	if e["kind"] == "ghost":
		_draw_ghost(e, at)
		return
	# Poses are placeholders until there are sprites for them (as iso.js drawCreature): sitting sinks
	# the figure onto the seat and cuts what would show below its front edge; lying turns the figure on
	# its side; walking in place bobs.
	var pose: Dictionary = e.get("pose", {}) if e.get("pose") is Dictionary and not e["moving"] else {}
	var how := str(pose.get("how", ""))
	var h := float(pose.get("h", 0.0))
	var cut := INF
	if how == "sit":
		cut = at.y - h + (2.0 if pose["floor"] else 4.0)
	if iso.has("ring") and how != "lie":
		var ring := Palette.col(iso["ring"])
		ring.a = 0.85
		_ellipse_outline(at, Vector2(15, 7.5), ring, 2.0)
	_ellipse(at, Vector2(10, 5), Color(0, 0, 0, 0.4))
	if how == "sit":
		at.y += 17.0 if pose["floor"] else roundf(h * 1.1)
	elif how == "walk":
		at.y += -h - absf(sin(time * 9)) * 2.0
	elif how == "lie":
		var pivot := Vector2(at.x, at.y - h - 3)
		_canvas.draw_set_transform_matrix(Transform2D(-PI / 2 * 0.86, Vector2(0.92, 0.92), 0.0, pivot) * Transform2D(0.0, -Vector2(at.x, at.y - 22)))
	var tex := texture(str(iso.get("sprite", "")))
	var char_anchor = null
	if iso.has("character"):  # a character: its picture for the way it faces (docs/tile-spec.md, "Characters")
		var cf := character_frame(str(iso["character"]), str(e.get("facing", "south")))
		var walking: bool = e["moving"] or how == "walk"  # the treadmill walks in place at the figure's own pace
		var frames := character_walk(str(iso["character"]), str(e.get("facing", "south"))) if walking else []
		if not frames.is_empty():
			var walked := float(e.get("walked", 0.0)) if e["moving"] else time * 1000.0 / OWNER_STEP_MS
			cf = walk_frame(frames, walked, float(iso.get("walk_cells", 2.0)))
		elif how == "":  # standing: now and then a fidget when not talking, and always breathing
			var fidgeting := false
			if e.get("quiet", true):
				var fd := character_fidgets(str(iso["character"]), str(e.get("facing", "south")))
				var now := Fidgets.pick(time, absi(str(e["kind"]).hash()), fd[1], fd[0])
				if not now.is_empty() and now[1] > 0 and fd[2].get("%s/%d" % now):
					cf = [fd[2]["%s/%d" % now], cf[1]]  # the same feet as the standing picture
					fidgeting = true
			if not fidgeting:  # the upper body rises a pixel, the feet stay on the floor
				var br := character_breath(str(iso["character"]), str(e.get("facing", "south")))
				if br[1] and breathing_in(time, absi(str(e["kind"]).hash()), br[0]):
					cf = [br[1], cf[1]]
		if cf[0]:
			tex = cf[0]
			char_anchor = cf[1]
	if tex and char_anchor == null and not e["moving"]:  # standing still, a figure breathes and blinks (its sprite's frames)
		var t := Frames.pick(frames_of_path(str(iso["sprite"])), time, Vector2i(absi(str(e["kind"]).hash()) % 997, 1))
		if t:
			tex = t
	var bob := absf(sin(time * 14)) * 2.0 if e["moving"] else 0.0  # standing, a figure breathes (character_breath), it does not hover
	if tex:
		var k := float(iso.get("scale", 1.0))
		var a = iso.get("anchor")
		var anchor: Vector2 = char_anchor if char_anchor != null else (Vector2(a[0], a[1]) if a is Array else Vector2(tex.get_width() / 2.0, tex.get_height()))
		_draw_lit(tex, at - Vector2(0, 0 if e["moving"] else bob) - anchor * k, k, Lighting.sprite_factor(light), cut)
		_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	var base := Palette.col(iso.get("color", "#cccccc"))
	var top := at.y - 34 - bob
	var sx := at.x
	_canvas.draw_colored_polygon(PackedVector2Array([Vector2(sx - 9, at.y - 2), Vector2(sx + 9, at.y - 2), Vector2(sx + 5, top + 12), Vector2(sx - 5, top + 12)]), Lighting.lit(base, light, 0.75))
	_canvas.draw_colored_polygon(PackedVector2Array([Vector2(sx + 2, at.y - 2), Vector2(sx + 9, at.y - 2), Vector2(sx + 5, top + 12), Vector2(sx + 1, top + 12)]), Lighting.lit(base, light, 0.5))
	_canvas.draw_circle(Vector2(sx, top + 7), 5, Lighting.lit(Palette.col(iso.get("skin", "#d9b48a")), light, 1.0))
	_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


func _ellipse(c: Vector2, r: Vector2, colour: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var t := TAU * i / 24.0
		pts.append(c + Vector2(cos(t) * r.x, sin(t) * r.y))
	_canvas.draw_colored_polygon(pts, colour)


func _ellipse_outline(c: Vector2, r: Vector2, colour: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in 33:
		var t := TAU * i / 32.0
		pts.append(c + Vector2(cos(t) * r.x, sin(t) * r.y))
	_canvas.draw_polyline(pts, colour, width)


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


## Vellum, drawn small in its own colours (iso: color, eyes, paw, tip): curled up asleep, else sitting
## with its tail up. Awake, a cat with iso.character stands in its picture (docs/tile-spec.md, "Characters").
## The ghost of the vault: the old placeholder figure (a robe and a head), pale and see-through, its
## hem trailing off into wisps instead of feet. It hovers, and the hover never keeps exact time (body
## timings vary, OWNER 9 Dec). Its own faint glow, not lit by the room: it is the light.
func _draw_ghost(e: Dictionary, at: Vector2) -> void:
	var seed_t := time + float(absi(str(e.get("persona", "")).hash()) % 97)
	var hover := 5.0 + 2.5 * sin(seed_t * 1.3 + 0.8 * sin(seed_t * 0.37)) + 0.6 * sin(seed_t * 3.1)
	var pale := Color(0.80, 0.88, 0.98, 0.42)
	var rim := Color(0.90, 0.95, 1.0, 0.60)
	_ellipse(at, Vector2(13, 6), Color(0.55, 0.70, 0.95, 0.16))  # its glow on the floor
	_ellipse(at, Vector2(7, 3), Color(0.70, 0.82, 1.0, 0.14))
	var base := at.y - hover
	var top := base - 34
	var sway := sin(seed_t * 0.9) * 1.5
	var robe := PackedVector2Array([
		Vector2(at.x - 5, top + 12), Vector2(at.x + 5, top + 12), Vector2(at.x + 9 + sway, base - 4),
		Vector2(at.x + 6 + sway, base), Vector2(at.x + 3, base - 3), Vector2(at.x + 0 - sway, base + 1),
		Vector2(at.x - 3, base - 3), Vector2(at.x - 6 - sway, base), Vector2(at.x - 9 - sway, base - 4)])
	_canvas.draw_colored_polygon(robe, pale)
	_canvas.draw_polyline(robe + PackedVector2Array([robe[0]]), rim, 1.0)
	_canvas.draw_circle(Vector2(at.x, top + 7), 5.5, Color(pale, 0.55))
	_canvas.draw_arc(Vector2(at.x, top + 7), 5.5, 0, TAU, 20, rim, 1.0)
	_canvas.draw_rect(Rect2(at.x - 3, top + 6, 1.5, 1.5), Color(0.10, 0.12, 0.25, 0.75))  # eyes
	_canvas.draw_rect(Rect2(at.x + 1.5, top + 6, 1.5, 1.5), Color(0.10, 0.12, 0.25, 0.75))


## The errand imp until it has a sprite (iso.js drawImp): small, soot-coloured, horned, in a hurry; a
## rolled report when it brings one back, and a hop with the paper fluttering up at the board.
func _draw_imp(e: Dictionary, at: Vector2, iso: Dictionary, light: Vector3) -> void:
	var a := clampf(float(e.get("alpha", 1.0)), 0.0, 1.0)
	var fl := (time * 1000.0 - float(e["flourish_at"])) / 1400.0 if float(e.get("flourish_at", -1.0)) >= 0.0 else -1.0
	var flourish := fl >= 0.0 and fl < 1.0
	var hop := absf(sin(fl * PI * 2)) * 6.0 if flourish else (absf(sin(time * 20)) * 3.0 if e["moving"] else sin(time * 3) * 0.5)
	_ellipse(at, Vector2(6, 3), Color(0, 0, 0, 0.35 * a))
	var y0 := at.y - hop
	var body := Lighting.lit(Palette.col(iso.get("color", "#6a2a20")), light, 1.3)
	body.a = a
	_ellipse(Vector2(at.x, y0 - 7), Vector2(4.5, 6), body)
	_canvas.draw_circle(Vector2(at.x, y0 - 15), 3.6, body)
	var horn := Lighting.lit(Color8(200, 180, 150), light, 1.0)
	horn.a = a
	_canvas.draw_colored_polygon(PackedVector2Array([Vector2(at.x - 3, y0 - 17), Vector2(at.x - 4.5, y0 - 22), Vector2(at.x - 1.5, y0 - 18)]), horn)
	_canvas.draw_colored_polygon(PackedVector2Array([Vector2(at.x + 3, y0 - 17), Vector2(at.x + 4.5, y0 - 22), Vector2(at.x + 1.5, y0 - 18)]), horn)
	var eye := Palette.col("emberCore")
	eye.a = a
	_canvas.draw_rect(Rect2(at.x - 2, y0 - 16, 1.3, 1.3), eye)
	_canvas.draw_rect(Rect2(at.x + 0.8, y0 - 16, 1.3, 1.3), eye)
	var paper := Lighting.lit(Color8(226, 216, 192), light, 1.0)
	paper.a = a
	if e.get("carrying", false):
		_canvas.draw_set_transform(Vector2(at.x + 5, y0 - 9), -0.6)
		_canvas.draw_rect(Rect2(-1.5, -5, 3, 10), paper)
		_canvas.draw_set_transform(Vector2.ZERO)
	if flourish:  # the report, unrolled, fluttering up and away from its paws
		paper.a = a * (1.0 - fl * 0.6)
		_canvas.draw_set_transform(Vector2(at.x + 4 + fl * 6, at.y - 14 - fl * 14), sin(fl * 18) * 0.5, Vector2(1, 0.6 + 0.4 * absf(cos(fl * 14))))
		_canvas.draw_rect(Rect2(-3, -4, 6, 8), paper)
		_canvas.draw_set_transform(Vector2.ZERO)


const LAP_SINK := 6.0  # Vellum's curled-up art is taller than the old loaf: on a lap it sits this much lower


func _draw_cat(e: Dictionary, at: Vector2, iso: Dictionary, light: Vector3) -> void:
	var body := Lighting.lit(Palette.col(iso.get("color", "#4a525c")), light, 1.6)
	var dark := Lighting.lit(Palette.col(iso.get("color", "#4a525c")), light, 1.1)
	var tip := Lighting.lit(Palette.col(iso.get("tip", "#141218")), light, 1.4)
	var paw := Lighting.lit(Palette.col(iso.get("paw", "#e8e2d6")), light, 1.0)
	_ellipse(at, Vector2(8, 4), Color(0, 0, 0, 0.35))
	if iso.has("character") and not e.get("sleeping", false):  # awake: Vellum's picture for the way it faces
		var cf := character_frame(str(iso["character"]), str(e.get("facing", "south")))
		var frames := character_walk(str(iso["character"]), str(e.get("facing", "south"))) if e["moving"] else []
		if not frames.is_empty():  # walking: a frame by the distance walked, one cycle per iso "walk_cells"
			cf = walk_frame(frames, float(e.get("walked", 0.0)), float(iso.get("walk_cells", 2.0)))
		elif not e["moving"] and e.get("quiet", true):  # sitting awake: now and then a wash or a tail flick
			var fd := character_fidgets(str(iso["character"]), str(e.get("facing", "south")))
			var now := Fidgets.pick(time, absi(str(e["kind"]).hash()), fd[1], fd[0])
			if not now.is_empty() and now[1] > 0 and fd[2].get("%s/%d" % now):
				cf = [fd[2]["%s/%d" % now], cf[1]]  # the same feet as the sitting picture
		if cf[0]:
			_draw_lit(cf[0], at - cf[1], 1.0, Lighting.sprite_factor(light))
			_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
			return
	var sleeps := character_sleep(str(iso["character"])) if iso.has("character") and e.get("sleeping", false) else []
	if not sleeps.is_empty():  # curled up, breathing
		var sf := sleep_frame(sleeps, time)
		var on_knees := Vector2(0, LAP_SINK if str(e.get("lap", "")) != "" else 0)  # in a lap, below the face
		_draw_lit(sf[0], at - sf[1] + on_knees, 1.0, Lighting.sprite_factor(light))
		_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	if e.get("sleeping", false):  # a loaf, nose to tail (for a cat without sleeping art)
		_ellipse(at + Vector2(0, -4), Vector2(8, 5), body)
		_ellipse(at + Vector2(4, -6), Vector2(4, 3.5), dark)
		_canvas.draw_line(at + Vector2(-7, -2), at + Vector2(3, -1), tip, 2.0)
		return
	var bob := absf(sin(time * 12)) * 1.5 if e["moving"] else 0.0
	_ellipse(at + Vector2(0, -6 - bob), Vector2(6, 6), body)  # sitting body
	_canvas.draw_circle(at + Vector2(2, -15 - bob), 4.5, body)  # head
	_canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-1, -18 - bob), at + Vector2(0, -23 - bob), at + Vector2(2, -18 - bob)]), dark)
	_canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(3, -18 - bob), at + Vector2(5, -23 - bob), at + Vector2(6, -17 - bob)]), dark)
	var swish := sin(time * 3.0) * 2.0
	_canvas.draw_polyline(PackedVector2Array([at + Vector2(-5, -3), at + Vector2(-9, -8 + swish), at + Vector2(-8, -15 + swish)]), dark, 2.0)
	_canvas.draw_circle(at + Vector2(-8, -15 + swish), 1.2, tip)
	_canvas.draw_circle(at + Vector2(3, -1 - bob), 1.6, paw)  # the white forepaw
	var eyes := Lighting.lit(Palette.col(iso.get("eyes", "#e0a030")), Vector3.ONE, 1.0)
	_canvas.draw_rect(Rect2(at + Vector2(0, -16 - bob), Vector2(1, 1)), eyes)
	_canvas.draw_rect(Rect2(at + Vector2(3, -16 - bob), Vector2(1, 1)), eyes)


# ---------- the test room (iso.js sampleLights, drawSample; the old browser client's testroom.js) ----------

const SAMPLE_LABEL := 26.0  # two lines: "2x dark, by a fire" and the column


## How high the top of the piece on `cell` is (tiles.json "surface": {"top"}), or -1 when nothing stands
## on it.
func surface_top(cell: Vector2i) -> float:
	var s = world.get("tiles", {}).get(id_at(cell.x, cell.y), {}).get("surface")
	return float(s.get("top", 0)) if s is Dictionary else -1.0


## What stands on the furniture at `cell`: drawn right after it (so in its place among the rest),
## raised by its top, lit by the cell's light, with its own halo.
func _draw_on(cell: Vector2i) -> void:
	var item: String = _on[cell]
	var top := surface_top(cell)
	if top < 0.0:
		return
	var at := View.to_screen(cell.x, cell.y) - Vector2(0, top)
	var iso := iso_of(item)
	_shade_cell = cell
	var s := sprite_at(item, cell)
	if s[0]:
		_draw_sprite(s[0], at_anchor(item, s), at, _factor(item, s, _light[cell.y][cell.x]))
	else:
		_box(at, float(iso.get("f", 0.3)), float(iso.get("h", 8)), Palette.col(iso.get("color", "iron")), _light[cell.y][cell.x])


## The cells of the piece `cell` belongs to (a footprint group: the map table's 18), else just `cell`.
func piece_cells(cell: Vector2i) -> Array:
	for item in _order:
		if item.get("group", false) and cell in item["cells"]:
			return item["cells"]
	return [cell]


## What stands on the furniture at `cell`, or "".
func on_at(cell: Vector2i) -> String:
	return str(_on.get(cell, ""))


## The painting on the wall at `cell`, or {} (atelier.py: {id, caption, date, face}).
func painting_at(cell: Vector2i) -> Dictionary:
	return _paintings.get(cell, {})


## A painting on its wall's face toward the floor (south: the face toward lower left; east: lower
## right), skewed to the face, framed, and lit by the cell in front of it.
## A point on a wall cell's face toward the room (south, else east): s across it (0 to 1, left to
## right on screen), z up the wall.
func _face_point(cell: Vector2i, south: bool) -> Callable:
	var at := View.to_screen(cell.x, cell.y)
	return func(s: float, z: float) -> Vector2:
		var u := -0.5 + s if south else 0.5
		var v := 0.5 if south else 0.5 - s
		return at + Vector2((u - v) * 32.0, (u + v) * 16.0 - z)


## The light on the floor in front of a wall face.
func _light_before(cell: Vector2i, south: bool) -> Vector3:
	var front := cell + (Vector2i(0, 1) if south else Vector2i(1, 0))
	if front.y < 0 or front.y >= _base.size() or front.x < 0 or front.x >= _base[front.y].size():
		return Lighting.AMBIENT
	# the floor in front is lit on the graphics card, so work its light out here (lights at their flicker now)
	return Lighting.light_at(front.x, front.y, _base[front.y][front.x], _lights, extra_lights)


## A window (tiles.json: a piece of wall with glass in it): the glass on the face toward the room, in
## its own light now (white by day, gold at dawn and dusk, moon-blue at night: Lighting "daylight"),
## an arched frame and its bars; window.png drawn on the glass when there is one. A window with no
## floor south or east of it faces away from the view and shows only its wall.
func _draw_window(cell: Vector2i) -> void:
	var open := func(c: Vector2i) -> bool:
		var t := Walking.tile_at(world, c.x, c.y)
		return not t.is_empty() and not t.get("solid", false)
	var south: bool = open.call(cell + Vector2i(0, 1))
	if not south and not open.call(cell + Vector2i(1, 0)):
		return
	var on_face := _face_point(cell, south)
	var wall_light := _light_before(cell, south)
	var l = _light_by_cell.get(cell)
	var k := 1.0
	var rgb := Vector3(0.9, 0.95, 1.0)
	if l is Dictionary:
		var now := Lighting.light_now(l, time)
		k = float(now[0])
		rgb = now[1]
	var glass := Color(rgb.x, rgb.y, rgb.z) * (0.45 + 0.55 * k)
	glass.a = 1.0
	var s0 := 0.1
	var s1 := 0.9
	var z0 := 6.0
	var z1 := 44.0
	var arch := 9.0  # the round top
	var outline := func(a: float, b: float, lo: float, hi: float) -> PackedVector2Array:
		var pts := PackedVector2Array([on_face.call(a, lo)])
		for i in 9:
			var f := float(i) / 8.0
			pts.append(on_face.call(lerpf(a, b, f), hi + arch * sin(PI * f)))
		pts.append(on_face.call(b, lo))
		return pts
	_canvas.draw_colored_polygon(outline.call(s0 - 0.05, s1 + 0.05, z0 - 3, z1 + 2), Lighting.lit(Color("#2a2233"), wall_light))
	var pane: PackedVector2Array = outline.call(s0, s1, z0, z1)
	var tex: Texture2D = asset("window")
	if tex:
		var origin: Vector2 = on_face.call(s0, z1 + arch)
		var x_axis: Vector2 = (on_face.call(s1, z1 + arch) - origin) / float(tex.get_width())
		var y_axis: Vector2 = (on_face.call(s0, z0) - origin) / float(tex.get_height())
		_canvas.draw_set_transform_matrix(Transform2D(x_axis, y_axis, origin))
		_canvas.draw_texture(tex, Vector2.ZERO, glass)
		_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	_canvas.draw_colored_polygon(pane, glass)
	var bar := Lighting.lit(Color("#1c1724"), wall_light)
	_canvas.draw_line(on_face.call(0.5, z0), on_face.call(0.5, z1 + arch), bar, 1.0)
	_canvas.draw_line(on_face.call(s0, (z0 + z1) / 2.0), on_face.call(s1, (z0 + z1) / 2.0), bar, 1.0)


## Where a painting sits on its wall's face: s across it, z up it (pixels).
const PAINT_S0 := 0.14
const PAINT_S1 := 0.86
const PAINT_Z0 := 16.0
const PAINT_Z1 := 48.0


## The painting's frame at `cell` on screen (world pixels): what is drawn, and what a click on it means.
func painting_frame(cell: Vector2i) -> PackedVector2Array:
	var on_face := _face_point(cell, str(_paintings.get(cell, {}).get("face", "south")) == "south")
	return PackedVector2Array([on_face.call(PAINT_S0 - 0.05, PAINT_Z1 + 3), on_face.call(PAINT_S1 + 0.05, PAINT_Z1 + 3),
		on_face.call(PAINT_S1 + 0.05, PAINT_Z0 - 3), on_face.call(PAINT_S0 - 0.05, PAINT_Z0 - 3)])


func _draw_painting(cell: Vector2i) -> void:
	var p: Dictionary = _paintings[cell]
	var tex: Texture2D = painting_tex.get(str(p["id"]))
	var south := str(p.get("face", "south")) == "south"
	var light := _light_before(cell, south)
	var on_face := _face_point(cell, south)
	var s0 := PAINT_S0
	var s1 := PAINT_S1
	var z0 := PAINT_Z0
	var z1 := PAINT_Z1
	_canvas.draw_colored_polygon(painting_frame(cell), Lighting.lit(Color("#3a2414"), light))
	if tex == null:
		_canvas.draw_colored_polygon(PackedVector2Array([on_face.call(s0, z1), on_face.call(s1, z1), on_face.call(s1, z0), on_face.call(s0, z0)]),
			Lighting.lit(Color("#6a5a48"), light))
		return
	var origin: Vector2 = on_face.call(s0, z1)
	var x_axis: Vector2 = (on_face.call(s1, z1) - origin) / float(tex.get_width())
	var y_axis: Vector2 = (on_face.call(s0, z0) - origin) / float(tex.get_height())
	_canvas.draw_set_transform_matrix(Transform2D(x_axis, y_axis, origin))
	_canvas.draw_texture(tex, Vector2.ZERO, Lighting.sprite_factor(light))
	_canvas.draw_set_transform_matrix(Transform2D.IDENTITY)


## A lit piece's halo (iso.light.halo: true, or {radius, alpha, at}) as a glow: [centre, radius, colour,
## alpha], in the light's colour now and swelling with its strength now (its kind), so an orb's halo
## breathes with its light and a strobe's flashes. Drawn by a glow Slice right after its piece, added to what is beneath.
func halo_of(l: Dictionary, lit: Dictionary, at: Vector2, h: float) -> Array:
	var spec = lit.get("halo")
	var o: Dictionary = spec if spec is Dictionary else {}
	var k: float = float(l.get("k", l["strength"])) / maxf(float(l["strength"]), 0.001)
	var rgb: Vector3 = l.get("rgb_t", l["rgb"])
	var up := float(o.get("at", float(lit.get("glowAt", (h if h > 0 else 14.0) + 6))))
	return [at - Vector2(0, up), float(o.get("radius", 24.0)) * clampf(0.75 + 0.25 * k, 0.5, 1.6),
		Color(rgb.x, rgb.y, rgb.z), float(o.get("alpha", 0.45)) * clampf(k, 0.0, 2.0)]


## The lights the test room compares: the world's gloom and bright presets, and each with the first
## fire in the map one tile away. [[name, light]]
func sample_lights() -> Array:
	var presets := {"gloom": {"level": 0.3}, "bright": {"level": 2.05, "warm": 0.1, "white": 1}}
	presets.merge(world.get("lighting", {}).get("presets", {}), true)
	var dark := Lighting.base_light(Lighting.room_light({"preset": "gloom"}, presets))
	var bright := Lighting.base_light(Lighting.room_light({"preset": "bright"}, presets))
	var src = null
	for l in _lights:
		if l["kind"] == "flicker":
			src = l
			break
	if src == null and not _lights.is_empty():
		src = _lights[0]
	var by_fire := func(base: Vector3) -> Vector3:
		if src == null:
			return base
		var near: Dictionary = src.duplicate()
		near["x"] = 1.0
		near["y"] = 0.0
		return Lighting.add_light(base, near, src["strength"], 0, 0)
	return [["dark", dark], ["bright", bright], ["dark, by a fire", by_fire.call(dark)], ["bright, by a fire", by_fire.call(bright)]]


## The sample's columns: the file (with its mask), the file without its mask (only when it has one),
## and the art the game draws without the file. [[label, with the file, with the glow]]
func sample_columns(id: String) -> Array:
	var tex := asset(id)
	if tex and _self_lit_of(tex):
		return [["file", true, true], ["file, no glow", true, false], ["current", false, true]]
	return [["file", true, true], ["current", false, true]]


## One cell's size at zoom 1, sized for the sprite (or a wall-height tile without one).
func sample_cell(id: String) -> Vector2:
	var tex := asset(id)
	var w := 64.0 if tex == null else float(tex.get_width())
	var h := 88.0 if tex == null else float(tex.get_height())
	return Vector2(maxf(120.0, w + 16.0), maxf(110.0, h + 24.0))  # wider than the browser's 80: the labels fit


## The whole test-room picture's size, for the scroll area.
func sample_size(id: String) -> Vector2:
	var c := sample_cell(id)
	var cols := sample_lights().size() * sample_columns(id).size()
	var h := SAMPLE_LABEL
	for z in View.ZOOMS:
		h += c.y * z + SAMPLE_LABEL
	return Vector2(cols * c.x * View.ZOOMS[-1], h)


func _draw_samples() -> void:
	var id := sample_id
	var font := ThemeDB.fallback_font
	var dim := Palette.col("parchmentDim")
	var c := sample_cell(id)
	var lights := sample_lights()
	var cols := sample_columns(id)
	var size := sample_size(id)
	_canvas.draw_rect(Rect2(Vector2.ZERO, size), Palette.col("void"))
	if asset(id) == null:
		_canvas.draw_string(font, Vector2(4, 11), "no assets/%s.png: both columns show the current art" % id, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, dim)
	var y := SAMPLE_LABEL
	for z in View.ZOOMS:
		var h: float = c.y * z + SAMPLE_LABEL
		var x := 0.0
		for l in lights:
			for col in cols:
				var cw: float = c.x * z
				_canvas.draw_string(font, Vector2(x + 4, y + 11), "%dx %s" % [z, l[0]], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, dim)
				_canvas.draw_string(font, Vector2(x + 4, y + 23), str(col[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, dim)
				draw_sample(id, l[1], z, Vector2(x + cw / 2.0, y + h - 20.0 * z), col[1], col[2])
				x += cw
		y += h


## One tile on its own, its tile centre at `at`, at a whole zoom, under `light`: with its drop-in
## file or as the game draws it without, with or without the file's self-lit mask.
func draw_sample(id: String, light: Vector3, zoom: int, at: Vector2, with_file: bool, with_glow: bool) -> void:
	var keep := [no_assets, no_glow]
	no_assets = not with_file
	no_glow = not with_glow
	_canvas.draw_set_transform(at, 0.0, Vector2(zoom, zoom))
	var iso := iso_of(id)
	var shape: String = str(iso.get("shape", ""))
	var f := Lighting.sprite_factor(light)
	if shape != "block":
		var tex: Texture2D = sprite_for(id)[0] if shape == "inlay" else null
		if tex == null:
			tex = floor_at(0, 0)
		if tex:
			_draw_lit(tex, -tex.get_size() / 2.0, 1.0, f)
		else:
			_diamond(Vector2.ZERO, 1.0, Lighting.lit(Palette.col(iso.get("floor", "glass")), light))
	if shape in FLAT and shape not in ["floor", "inlay"]:
		var s := sprite_for(id)
		if s[0]:
			_draw_sprite(s[0], at_anchor(id, s), Vector2.ZERO, _factor(id, s, light))
		else:
			_diamond(Vector2.ZERO, 0.8, Lighting.lit(Palette.col(iso.get("color", "iron")), light))
	elif shape not in ["floor", "inlay"]:
		var s := sprite_for(id)
		if s[0]:
			_draw_sprite(s[0], at_anchor(id, s), Vector2.ZERO, _factor(id, s, light))
		else:
			_box(Vector2.ZERO, 1.0 if shape == "block" else float(iso.get("f", 0.6)), float(iso.get("h", 0)),
					Palette.col(iso.get("color", "iron")), light)
	_canvas.draw_set_transform(Vector2.ZERO)
	no_assets = keep[0]
	no_glow = keep[1]
