extends "res://tests/test_case.gd"
## world_view.gd character_frame: a character's picture per facing, standing on its feet.

const WorldView := preload("res://world/world_view.gd")


func test_the_mage_and_tally_have_all_eight_facings_and_stand_on_their_feet() -> void:
	var v = WorldView.new()
	v.web_dir = repo().path_join("art")
	for who in ["mage", "tally"]:
		_stands_in_eight_facings(v, who)
	v.free()


func _stands_in_eight_facings(v, who: String) -> void:
	for f in Walking_facings():
		var cf: Array = v.character_frame(who, f)
		check(cf[0] != null, "%s %s" % [who, f])
		var anchor: Vector2 = cf[1]
		var img: Image = cf[0].get_image()
		check(not img.get_region(Rect2i(0, int(anchor.y) - 1, img.get_width(), 1)).is_invisible(), "the feet row is drawn (%s %s)" % [who, f])
		check(int(anchor.y) == img.get_height() or img.get_region(Rect2i(0, int(anchor.y), img.get_width(), img.get_height() - int(anchor.y))).is_invisible(), "nothing below the feet (%s %s)" % [who, f])


func test_a_missing_facing_falls_back_to_south_and_a_missing_character_to_none() -> void:
	var v = WorldView.new()
	v.web_dir = repo().path_join("art")
	eq(v.character_frame("mage", "sideways")[0], v.character_frame("mage", "south")[0], "an unknown facing shows south")
	eq(v.character_frame("nobody", "south")[0], null, "no folder, no picture")
	v.free()


func Walking_facings() -> Array:
	return preload("res://world/walking.gd").FACINGS.values()


## Walk frames (docs/tile-spec.md, "Walking figures"): 8 per facing, a cycle every two cells walked.
func test_the_mage_walks_with_eight_frames_a_facing_paced_by_distance() -> void:
	var v = WorldView.new()
	v.web_dir = repo().path_join("art")
	for f in Walking_facings():
		eq(v.character_walk("mage", f).size(), 8, "8 walk frames, %s" % f)
	var frames: Array = v.character_walk("mage", "south-east")
	eq(WorldView.walk_frame(frames, 0.0), frames[0], "a contact pose at the start")
	eq(WorldView.walk_frame(frames, 0.25), frames[1], "a frame every quarter cell")
	eq(WorldView.walk_frame(frames, 1.0), frames[4], "the other foot at one cell")
	eq(WorldView.walk_frame(frames, 2.0), frames[0], "round again after two cells")
	eq(v.character_walk("nobody", "south"), [], "no walk frames: the standing picture")
	v.free()


func test_vellum_sleeps_curled_up_and_breathes_every_three_seconds() -> void:
	var dir := repo().path_join("art/characters/vellum/sleep/")
	var a := Image.load_from_file(dir + "sleep_f1.png")
	var b := Image.load_from_file(dir + "sleep_f2.png")
	eq(a.get_size(), b.get_size(), "both frames the same size")
	var changed := 0
	var lowest := 0
	for y in a.get_height():
		for x in a.get_width():
			if a.get_pixel(x, y) != b.get_pixel(x, y):
				changed += 1
				lowest = maxi(lowest, y)
	check(changed > 0 and lowest <= 9, "only the top edge moves (%d px, down to row %d)" % [changed, lowest])
	eq(a.get_used_rect().end.y, b.get_used_rect().end.y, "the ball stays on the floor")
	var frames := [["f1"], ["f2"]]
	eq(WorldView.sleep_frame(frames, 0.2), ["f1"], "out")
	eq(WorldView.sleep_frame(frames, 1.7), ["f2"], "in after 1.5 s")
	eq(WorldView.sleep_frame(frames, 3.1), ["f1"], "a breath every 3 s")
