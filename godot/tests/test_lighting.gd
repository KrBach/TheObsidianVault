extends "res://tests/test_case.gd"
## world/lighting.gd against values from the old browser client's palette.js (run in macOS's JavaScript runner).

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


## Light kinds (docs/tile-spec.md): the same numbers as lightNow() in the old browser client's palette.js, run in
## macOS's JavaScript runner, for a light at (3, 4) coloured (60, 120, 255) and (160, 255, 100).
func _kind(l: Dictionary) -> Dictionary:
	var spec := {"color": "#3c78ff", "color2": "#a0ff64", "radius": 4, "strength": 1.0}
	spec.merge(l, true)
	return Lighting.make_light(3, 4, spec)


func test_light_kinds_match_the_browser() -> void:
	var cases := [
		[{"kind": "flicker"}, 1.3, 0.8239580431076231],
		[{"kind": "pulse", "period": 5, "depth": 0.4}, 0.0, 0.6171233703529361],
		[{"kind": "pulse", "period": 5, "depth": 0.4}, 2.2, 0.9998414292506168],
		[{"kind": "strobe", "every": 8}, 2.22, 2.242336155189494],
		[{"kind": "strobe", "every": 8}, 2.9, 1.0],
		[{"kind": "shift", "period": 7}, 3.1, 1.0],
		[{}, 9.0, 1.0],
	]
	for c in cases:
		var now := Lighting.light_now(_kind(c[0]), c[1])
		check(absf(float(now[0]) - float(c[2])) < 1e-6, "%s at %s: %s, browser %s" % [c[0], c[1], now[0], c[2]])
	var shifted: Vector3 = Lighting.light_now(_kind({"kind": "shift", "period": 7}), 3.1)[1]
	near(shifted * 255.0, Vector3(159.91657290696264, 254.88737342439956, 100.12931199420791) , "the shifted colour")


func test_an_old_flicker_flag_is_the_flicker_kind_and_kinds_move() -> void:
	eq(_kind({"flicker": true})["kind"], "flicker")
	eq(_kind({})["kind"], "steady")
	check(not _kind({})["flicker"], "a steady light needs no redraw")
	check(_kind({"kind": "pulse"})["flicker"], "a pulse does")
	var lo := 9.0
	var hi := 0.0
	for i in 80:
		var k: float = Lighting.light_now(_kind({"kind": "pulse", "period": 4, "depth": 0.35}), i * 0.05)[0]
		lo = minf(lo, k)
		hi = maxf(hi, k)
	check(lo < 0.7 and hi > 0.99, "a pulse swells and fades: %s to %s" % [lo, hi])
	var lights := [_kind({"kind": "shift", "period": 7})]
	Lighting.flicker(lights, 3.1)
	check(lights[0]["rgb_t"] != lights[0]["rgb"], "a shift's colour now moves the light it gives")


func test_daylight_follows_the_hour() -> void:
	var was: float = Lighting.hour
	var l := Lighting.make_light(0, 0, {"color": "#ffffff", "color2": "#0000ff", "kind": "daylight", "radius": 5, "strength": 1})
	Lighting.hour = 12.0
	eq(Lighting.dayness(), 1.0, "noon is day")
	var noon := Lighting.light_now(l, 0.0)
	eq(noon[0], 1.0)
	near(noon[1], Vector3(1, 1, 1), "white at noon")
	Lighting.hour = 23.0
	var night := Lighting.light_now(l, 0.0)
	check(absf(night[0] - 0.3) < 1e-5, "dim at night: %s" % night[0])
	near(night[1], Vector3(0, 0, 1), "moonlight's colour at night")
	Lighting.hour = 19.0
	check(Lighting.dayness() > 0.0 and Lighting.dayness() < 1.0, "dusk is between")
	var day := Lighting.room_light({"daylight": {"day": {"preset": "bright"}, "night": {"preset": "gloom"}}}, PRESETS)
	check(day["level"] > 0.3 and day["level"] < 2.05, "a daylit room at dusk is between gloom and bright: %s" % day["level"])
	Lighting.hour = was


## A dark_only light (the reading candles): out at noon, fading in through dusk, fully lit at midnight,
## but only in a room that follows the day; in a room with no daylight it stays lit at noon.
func test_dark_only_follows_the_room_daylight() -> void:
	var was: float = Lighting.hour
	var w := {"map": ["....", "...."], "rooms": [{"id": "atelier", "rect": [0, 0, 2, 2]}, {"id": "hall", "rect": [2, 0, 2, 2]}],
			"lighting": {"rooms": {"atelier": {"daylight": {"day": {"level": 2}, "night": {"level": 0.5}}}, "hall": {"level": 1}}}}
	var spec := {"color": "#ffffff", "radius": 5, "strength": 1.0, "flicker": true, "dark_only": true}
	var day_room := Lighting.light_in(w, 1, 1, spec)
	var dark_room := Lighting.light_in(w, 3, 1, spec)
	var plain := Lighting.light_in(w, 1, 1, {"color": "#ffffff", "radius": 5, "strength": 1.0, "flicker": true})
	check(day_room["dark"] and not dark_room["dark"] and not plain["dark"], "dark only where the room follows the day")
	Lighting.hour = 12.0
	eq(Lighting.dark_share(day_room), 0.0, "out at noon")
	eq(Lighting.light_now(day_room, 1.0)[0], 0.0, "no light at noon")
	var plain_hall := Lighting.light_in(w, 3, 1, {"color": "#ffffff", "radius": 5, "strength": 1.0, "flicker": true})
	eq(Lighting.light_now(dark_room, 1.0)[0], Lighting.light_now(plain_hall, 1.0)[0], "a room with no daylight: lit as before")
	Lighting.hour = 19.0
	var dusk := Lighting.dark_share(day_room)
	check(dusk > 0.0 and dusk < 1.0, "half lit at dusk: %s" % dusk)
	Lighting.hour = 18.5
	check(Lighting.dark_share(day_room) < dusk, "the fade grows through dusk, not a snap")
	Lighting.hour = 0.0
	eq(Lighting.dark_share(day_room), 1.0, "fully lit at midnight")
	eq(Lighting.light_now(day_room, 1.0)[0], Lighting.light_now(plain, 1.0)[0], "at midnight as a plain flame")
	Lighting.hour = 7.0
	check(Lighting.dark_share(day_room) > 0.0 and Lighting.dark_share(day_room) < 1.0, "fading out at dawn")
	Lighting.hour = was
