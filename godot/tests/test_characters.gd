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
