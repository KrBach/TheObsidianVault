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
	v.free()
