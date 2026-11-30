extends "res://tests/test_case.gd"
## world/lighting.gd against values from the real web/js/palette.js (run in macOS's JavaScript runner).

const Lighting := preload("res://world/lighting.gd")
const PRESETS := {"bright": {"level": 2.05, "warm": 0.1, "white": 1.0}, "gloom": {"level": 0.3, "warm": 0}}


func near(a: Vector3, b: Vector3, what: String) -> void:
	check(a.distance_to(b) < 1e-5, "%s: %s, browser %s" % [what, a, b])  # Vector3 holds 32-bit floats


func test_room_base_light_matches_the_browser() -> void:
	near(Lighting.base_light(Lighting.room_light({"level": 1.7, "warm": 0.7}, PRESETS)), Vector3(0.4913, 0.2975, 0.2482), "hearth")
	near(Lighting.base_light(Lighting.room_light({"preset": "bright"}, PRESETS)), Vector3(0.6232, 0.59245, 0.5699), "bright preset")
	near(Lighting.base_light(Lighting.room_light({"preset": "gloom", "warm": 0.5}, PRESETS)), Vector3(0.0765, 0.0495, 0.057), "a row's own key wins over its preset")


func test_sprite_factor_matches_the_browser() -> void:
	eq(Lighting.sprite_factor(Vector3(0.1, 0.5, 0.9)), Color(0.1875, 0.8125, 1.125))


func test_a_light_fades_with_distance_and_stops_at_its_radius() -> void:
	var l := Lighting.make_light(0, 0, {"color": "#ffffff", "radius": 4, "strength": 1.0})
	var base := Vector3.ZERO
	var at0 := Lighting.light_at(0, 0, base, [l], [])
	var at2 := Lighting.light_at(2, 0, base, [l], [])
	near(at0, Vector3.ONE, "full strength on its own cell")
	check(at2.x < at0.x and at2.x > 0, "fades")
	near(Lighting.light_at(5, 0, base, [l], []), Vector3.ZERO, "nothing past the radius")


func test_rooms_in_the_recorded_world_get_their_own_light() -> void:
	var w: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]
	var grid := Lighting.ambient_grid(w)
	var hearth: Vector3 = grid[3][25]  # inside the Hearth's rect [18, 0, 17, 9]
	var archive: Vector3 = grid[10][5]  # inside the Archive's [0, 8, 18, 7]
	check(hearth.x > archive.x * 2, "the warm Hearth is much brighter than the Archive")
	check(Lighting.find_lights(w).size() >= 4, "braziers, candles, the fireplace…")
