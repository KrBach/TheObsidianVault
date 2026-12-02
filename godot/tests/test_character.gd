extends "res://tests/test_case.gd"
## ui/character.gd: what Save sends, and how a picture is checked (the old browser client's character.js).

const Character := preload("res://ui/character.gd")
const SamplePng := preload("res://tests/sample_png.gd")


func test_names_and_time_zone_go_as_typed() -> void:
	eq(Character.request_body("Kristian", "Tally", " Europe/Copenhagen ", null, "", "", ""),
		{"owner": "Kristian", "companion": "Tally", "timezone": "Europe/Copenhagen"})


func test_a_new_portrait_or_removing_it() -> void:
	eq(Character.request_body("a", "b", "", "data:image/png;base64,xx", "", "", "")["portrait"], "data:image/png;base64,xx")
	var gone := Character.request_body("a", "b", "", "", "", "", "")
	eq(gone["portrait"], "")
	eq(gone["remove_portrait"], true)


func test_a_password_change_needs_the_new_one_twice() -> void:
	eq(Character.request_body("a", "b", "", null, "old", "new1", "new2"), {"error": "The two new passwords differ."})
	var ok := Character.request_body("a", "b", "", null, "old", "new", "new")
	eq([ok["old_password"], ok["new_password"]], ["old", "new"])


func test_a_picture_becomes_a_data_url() -> void:
	var png: PackedByteArray = SamplePng.cushion()
	check(Character.data_url(png).begins_with("data:image/png;base64,"), "a PNG")
	eq(Character.data_url(PackedByteArray([1, 2, 3])), "!That is not a PNG, JPEG or WebP picture.")
