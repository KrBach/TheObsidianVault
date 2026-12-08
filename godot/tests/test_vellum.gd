extends "res://tests/test_case.gd"
## Vellum's sprite (Tally's choice and approval, 8 Dec): eight facings standing on their feet, one white
## left forepaw where it can be seen, a black tail tip in every facing.

const WorldView := preload("res://world/world_view.gd")


func _whites(img: Image) -> int:
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and minf(c.r, minf(c.g, c.b)) > 200.0 / 255.0:
				n += 1
	return n


## Pixels lighter than the feet may be (#6e7784, one step above the body #616a77) in the bottom rows, the
## white paw aside: by firelight anything lighter reads as a second white paw (request 16, 8 Dec).
func _light_feet(img: Image) -> int:
	var bottom := img.get_used_rect().end.y - 1
	var n := 0
	for y in range(maxi(0, bottom - 5), bottom + 1):
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var lum := (c.r + c.g + c.b) / 3.0
			if c.a > 0.5 and minf(c.r, minf(c.g, c.b)) <= 200.0 / 255.0 and absf(c.r - c.b) < 40.0 / 255.0 and lum > (0x6e + 0x77 + 0x84) / 3.0 / 255.0 + 0.002:
				n += 1
	return n


func test_vellum_has_eight_facings_and_one_white_paw() -> void:
	var v = WorldView.new()
	v.web_dir = repo().path_join("art")
	var paw_shows := ["south", "south-west", "west", "north-west", "south-east"]
	for f in preload("res://world/walking.gd").FACINGS.values():
		var cf: Array = v.character_frame("vellum", f)
		check(cf[0] != null, "vellum %s" % f)
		var img: Image = cf[0].get_image()
		check(not img.get_region(Rect2i(0, int(cf[1].y) - 1, img.get_width(), 1)).is_invisible(), "the feet row is drawn (%s)" % f)
		eq(_whites(img), 2 if f in paw_shows else 0, "white pixels: the left forepaw only, where it shows (%s)" % f)
		eq(_light_feet(img), 0, "the other feet no lighter than #6e7784 (%s)" % f)
	v.free()
