extends "res://tests/test_case.gd"
## Tally's and Vellum's walks (Tally approved, 8 Dec; docs/tile-spec.md, "Walking figures"): eight frames
## in all eight facings, Vellum a cycle per cell, and Vellum's standing rules in every frame.

const WorldView := preload("res://world/world_view.gd")
const FOOT_LUM := (0x6e + 0x77 + 0x84) / 3.0 / 255.0  # #6e7784, the lightest a foot other than the paw may be
const PAW_SHOWS := ["south", "south-west", "west", "north-west", "south-east"]
## where the tail rises, seen from each facing (from behind it lies along the back)
const TAIL := {"south": "top", "south-west": "right", "west": "right", "north-west": "right",
	"north-east": "left", "east": "left", "south-east": "left"}


func _facings() -> Array:
	return preload("res://world/walking.gd").FACINGS.values()


func test_tally_and_vellum_walk_in_eight_frames_in_all_eight_facings() -> void:
	var v = WorldView.new()
	v.web_dir = repo().path_join("art")
	for who in ["tally", "vellum"]:
		for f in _facings():
			var frames: Array = v.character_walk(who, f)
			eq(frames.size(), 8, "8 walk frames, %s %s" % [who, f])
			for fr in frames:
				var img: Image = fr[0].get_image()
				check(not img.get_region(Rect2i(0, int(fr[1].y) - 1, img.get_width(), 1)).is_invisible(), "the feet row is drawn (%s %s)" % [who, f])
	v.free()


func test_vellum_walks_a_cycle_per_cell() -> void:
	var tiles: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("world/tiles.json")))
	var iso: Dictionary = tiles["creatures"]["cat"]["iso"]
	eq(float(iso.get("walk_cells", 2.0)), 1.0, "Vellum's stride: a cycle per cell")
	var frames := [[0], [1], [2], [3], [4], [5], [6], [7]]
	eq(WorldView.walk_frame(frames, 0.5, 1.0), [4], "half a cell: the other feet")
	eq(WorldView.walk_frame(frames, 1.0, 1.0), [0], "round again after one cell")
	eq(WorldView.walk_frame(frames, 1.0), [4], "a person's cycle stays two cells")


func test_every_vellum_walk_frame_keeps_the_standing_rules() -> void:
	var v = WorldView.new()
	v.web_dir = repo().path_join("art")
	for f in _facings():
		var i := 0
		for fr in v.character_walk("vellum", f):
			i += 1
			var img: Image = fr[0].get_image()
			var used := img.get_used_rect()
			var bottom := used.end.y - 1
			var cx := used.position.x + used.size.x / 2.0
			var whites := 0
			var light_feet := 0
			var odd_amber := 0
			for y in img.get_height():
				for x in img.get_width():
					var c := img.get_pixel(x, y)
					if c.a < 0.5:
						continue
					var lo := minf(c.r, minf(c.g, c.b))
					if lo > 200.0 / 255.0:
						whites += 1
					elif y > bottom - 6 and (c.r + c.g + c.b) / 3.0 > FOOT_LUM + 0.002:
						light_feet += 1
					if c.r > 170.0 / 255.0 and c.b < 100.0 / 255.0 and not (c.to_html(false) in ["e0a030", "b87818"]):
						odd_amber += 1
			var name := "%s f%d" % [f, i]
			eq(whites, 2 if f in PAW_SHOWS else 0, "white: the left forepaw only, where it shows (%s)" % name)
			eq(light_feet, 0, "no other foot lighter than #6e7784 (%s)" % name)
			eq(odd_amber, 0, "the eyes in the two ambers (%s)" % name)
			check(_tail_tip_black(img, f, cx, bottom), "the black tail tip (%s)" % name)
	v.free()


## The tail's end: the two topmost pixels on the tail's side that are not the outline (#050506) are the
## tip black (#0d1018). From behind, the end of the tail along the back.
func _tail_tip_black(img: Image, facing: String, cx: float, bottom: int) -> bool:
	var pts := []
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a < 0.5 or maxf(c.r, maxf(c.g, c.b)) < 8.0 / 255.0:
				continue
			var side: String = TAIL.get(facing, "back")
			var inside := (side == "top") or (side == "right" and x > cx + 2) or (side == "left" and x < cx - 2) \
				or (side == "back" and absf(x - cx) <= 3 and y >= bottom - 11 and y <= bottom - 7)
			if inside:
				pts.append(Vector2i(x, y))
	if pts.is_empty():
		return false
	pts.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and absf(a.x - cx) < absf(b.x - cx)))
	if TAIL.get(facing, "back") == "back":  # some pixel at the tail's end on the back is the tip black
		for p in pts:
			if img.get_pixelv(p).to_html(false) == "0d1018":
				return true
		return false
	for p in pts.slice(0, 2):
		if img.get_pixelv(p).to_html(false) != "0d1018":
			return false
	return true
