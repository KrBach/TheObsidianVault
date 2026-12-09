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


func test_tallys_fidgets_play_now_and_then_and_never_at_time_zero() -> void:
	var spec = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("art/characters/tally/fidgets.json")))
	check(spec is Dictionary, "the fidget file")
	var F := preload("res://world/fidgets.gd")
	eq(F.pick(0.0, 7, spec["fidgets"]["ink_rub"].duplicate(), spec), [], "test pictures (time 0) show the standing picture")
	var south := {}
	for f in spec["fidgets"]:
		if spec["fidgets"][f].has("south"):
			south[f] = spec["fidgets"][f]["south"]
	eq(south.size(), 3, "all three play facing south")
	var starts := []
	var seen := {}
	var was := false
	var t := 0.0
	while t < 600.0:
		var now: Array = F.pick(t, 7, south, spec)
		if not now.is_empty() and not was:
			starts.append(t)
			seen[now[0]] = true
		was = not now.is_empty()
		t += 0.05
	check(starts.size() >= 600 / 40 and starts.size() <= 600 / 20 + 1, "one every 20-40 s: %d in ten minutes" % starts.size())
	for i in range(1, starts.size()):
		check(starts[i] - starts[i - 1] >= 19.9 and starts[i] - starts[i - 1] <= 40.1, "the gap %.1f s" % (starts[i] - starts[i - 1]))
	eq(seen.size(), 3, "all three come up")
	var north := {}
	for f in spec["fidgets"]:
		if spec["fidgets"][f].has("north"):
			north[f] = true
	eq(north.keys(), ["ink_rub"], "from behind only the ink rub plays (Tally: the loupe would read as a wave)")


func test_every_fidget_frame_is_drawn_and_on_the_standing_feet() -> void:
	for who in ["tally", "vellum"]:
		_fidget_frames(repo().path_join("art/characters/%s/" % who))


func _fidget_frames(dir: String) -> void:
	var spec = JSON.parse_string(FileAccess.get_file_as_string(dir + "fidgets.json"))
	for fidget in spec["fidgets"]:
		for facing in spec["fidgets"][fidget]:
			var order: Array = spec["fidgets"][fidget][facing]["order"]
			eq(int(order[0]), 0, "%s %s starts standing" % [fidget, facing])
			eq(int(order[-1]), 0, "%s %s ends standing" % [fidget, facing])
			var stand := Image.load_from_file(dir + facing + ".png")
			for f in order:
				if int(f) == 0:
					continue
				var path := dir + "fidgets/%s/%s_f%d.png" % [fidget, facing, int(f)]
				check(FileAccess.file_exists(path), path.get_file())
				var img := Image.load_from_file(path)
				eq(img.get_size(), stand.get_size(), path.get_file() + " is the standing picture's size")
				var lift := stand.get_used_rect().end.y - img.get_used_rect().end.y  # Vellum's wash lifts the white paw
				check(lift == 0 or (lift == 1 and fidget == "wash"), "%s stands on the same feet (%d px higher)" % [path.get_file(), lift])


func test_vellum_fidgets_out_of_step_with_tally_and_never_from_behind() -> void:
	var F := preload("res://world/fidgets.gd")
	var specs := {}
	for who in ["tally", "vellum"]:
		specs[who] = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("art/characters/%s/fidgets.json" % who)))
	var vs: Dictionary = specs["vellum"]
	eq(vs["fidgets"].keys().size(), 2, "a wash and a tail flick")
	for f in vs["fidgets"]:
		check(not vs["fidgets"][f].has("north"), "%s does not play from behind (Tally: neither reads)" % f)
	eq(F.pick(0.0, 7, vs["fidgets"]["wash"].duplicate(), vs), [], "test pictures (time 0) show the sitting picture")
	var clips := {}
	for who in specs:
		clips[who] = {}
		for f in specs[who]["fidgets"]:
			if specs[who]["fidgets"][f].has("south"):
				clips[who][f] = specs[who]["fidgets"][f]["south"]
	var vellum_played := 0
	var t := 0.0
	while t < 3600.0:  # an hour, with each one's own seed (its kind's hash, as world_view)
		var a: Array = F.pick(t, absi("tally".hash()), clips["tally"], specs["tally"])
		var b: Array = F.pick(t, absi("cat".hash()), clips["vellum"], vs)
		check(a.is_empty() or b.is_empty(), "never together, at %.2f s" % t)
		if not b.is_empty():
			vellum_played += 1
		t += 0.05
	check(vellum_played > 0, "Vellum does fidget")


func test_standing_figures_breathe_with_their_feet_on_the_floor() -> void:
	var img := Image.load_from_file(repo().path_join("art/characters/mage/south.png"))
	var inn: Image = WorldView.breathe_in(img, 0.55)
	check(inn != null, "a breathing-in picture")
	eq(inn.get_size(), img.get_size(), "the same size, so the same anchor")
	var used := img.get_used_rect()
	var cut := used.position.y + int(round(used.size.y * 0.55))
	var same := true
	for y in range(cut, used.end.y):
		for x in range(used.position.x, used.end.x):
			same = same and inn.get_pixel(x, y) == img.get_pixel(x, y)
	check(same, "below the waist nothing moves: the feet stay on the floor")
	eq(inn.get_used_rect().position.y, used.position.y - 1, "the head rises one pixel")
	check(not WorldView.breathing_in(0.0, 7, {}), "never at t = 0 (test pictures)")
	var spans := []
	var was := false
	var start := 0.0
	var inside := 0
	for i in 60 * 120:
		var t := (i + 1) / 60.0
		var now := WorldView.breathing_in(t, 7, {"every": 4.0})
		inside += 1 if now else 0
		if now and not was:
			start = t
		if was and not now:
			spans.append(snappedf(t - start, 0.05))
		was = now
	check(spans.size() >= 20 and spans.size() <= 40, "a breath every few seconds: %d in two minutes" % spans.size())
	var kinds := {}
	for sp in spans:
		kinds[sp] = true
	check(kinds.size() >= 5, "breaths of different lengths: %s" % [kinds.keys()])
	var share := float(inside) / (60 * 120)
	check(share > 0.25 and share < 0.55, "breathing in about 40%% of the time: %.2f" % share)
