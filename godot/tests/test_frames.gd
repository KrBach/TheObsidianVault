extends "res://tests/test_case.gd"
## world/frames.gd, and the world view drawing a drop-in's frames (docs/tile-spec.md, "Moving art").

const Frames := preload("res://world/frames.gd")
const WorldView := preload("res://world/world_view.gd")


func test_the_loop_goes_round_and_each_place_has_its_own_phase() -> void:
	eq(Frames.loop_index(0.0, 1, 0.3), 0, "one frame")
	var seen := {}
	for i in 12:
		seen[Frames.loop_index(i / Frames.LOOP_FPS, 4, 0.0)] = true
	eq(seen.size(), 4, "all four frames in two seconds")
	eq(Frames.loop_index(0.0, 4, 0.0), 0, "the plain file at time 0")
	eq(Frames.loop_index(1.0 / Frames.LOOP_FPS, 4, 0.0), 1, "then _f1")
	eq(Frames.loop_index(0.0, 4, 0.5), 2, "half a phase on: two frames on")
	check(Frames.phase_of(Vector2i(3, 4)) != Frames.phase_of(Vector2i(4, 3)), "two candles differ")


func test_rare_frames_play_once_now_and_then() -> void:
	eq(Frames.rare_index(10.0, 0, 1, 1), -1, "no rare frames")
	var playing := 0.0
	var plays := 0
	var was := -1
	var step := 1.0 / 32.0
	var t := 0.0
	while t < 600.0:
		var r := Frames.rare_index(t, 6, 7, 2)
		if r >= 0:
			playing += step
			check(r < 6, "frame in range")
		if r == 0 and was == -1:
			plays += 1
		was = r
		t += step
	check(plays >= int(600.0 / Frames.RARE_EVERY_MAX) and plays <= int(600.0 / Frames.RARE_EVERY_MIN) + 1, "plays in ten minutes: %d" % plays)
	check(absf(playing - plays * 6 / Frames.RARE_FPS) < 0.2, "each play shows the six frames once (%.2f s)" % playing)


func test_frame_names() -> void:
	for n in ["fireplace_f1.png", "wall_mouse_r3.png", "candle_f2_glow.png"]:
		check(Frames.is_frame_name(n), n)
	for n in ["fireplace.png", "floor_v2.png", "wall_left.png", "fireplace_glow.png"]:
		check(not Frames.is_frame_name(n), n)


func _tex(c: Color) -> Texture2D:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


func test_the_view_draws_the_frame_playing_at_a_place() -> void:
	var v = WorldView.new()
	v.world = {"assets": ["candle.png", "candle_f1.png", "candle_f2.png", "candle_r1.png"], "tiles": {}}
	var plain := _tex(Color.RED)
	var f1 := _tex(Color.GREEN)
	var f2 := _tex(Color.BLUE)
	var r1 := _tex(Color.WHITE)
	v._tex = {"assets/candle.png": plain, "assets/candle_f1.png": f1, "assets/candle_f2.png": f2, "assets/candle_r1.png": r1}
	var fr: Dictionary = v.frames_of("candle")
	eq(fr["loop"], [plain, f1, f2], "the loop")
	eq(fr["rare"], [r1], "the rare frame")
	var cell := Vector2i(5, 5)
	var seen := {}
	for i in 30:
		v.time = i * 0.05
		if Frames.rare_index(v.time, 1, cell.x, cell.y) < 0:
			seen[v.sprite_at("candle", cell)[0]] = true
	eq(seen.size(), 3, "every loop frame shows")
	v.time = 0.0
	check(v.sprite_at("candle", cell)[0] in [plain, f1, f2], "a frame of the loop at time 0")
	v.world["assets"] = ["lamp.png"]
	v._tex["assets/lamp.png"] = plain
	eq(v.sprite_at("lamp", cell)[0], plain, "no frames: the plain file")
	v.free()


func test_since_rare_counts_from_the_latest_play() -> void:
	eq(Frames.since_rare(50.0, 0, 3, 3), INF, "no rare frames")
	var t := 0.0
	var last_start := -1.0
	var was := -1
	while t < 400.0:
		var r := Frames.rare_index(t, 4, 3, 3)
		if r == 0 and was == -1:
			last_start = t
		if last_start >= 0.0:
			check(absf(Frames.since_rare(t, 4, 3, 3) - (t - last_start)) < 0.05, "at %.2f" % t)
		was = r
		t += 1.0 / 32.0


func test_inspecting_a_moving_piece_mentions_what_it_just_did() -> void:
	const Menu := preload("res://world/context_menu.gd")
	var v = WorldView.new()
	v.world = {"assets": ["window.png", "window_r1.png", "window_r2.png"], "map": ["w"], "legend": {"w": "window"},
		"tiles": {"window": {"name": "window", "desc": "You feel a slight draft.", "descStir": "The curtain is still settling.", "solid": true}}}
	v._tex = {"assets/window.png": _tex(Color.RED), "assets/window_r1.png": _tex(Color.GREEN), "assets/window_r2.png": _tex(Color.BLUE)}
	var cell := Vector2i(0, 0)
	var after := -1.0
	var before := -1.0
	var t := 0.0
	while t < 400.0 and (after < 0.0 or before < 0.0):
		var s := Frames.since_rare(t, 2, 0, 0)
		if s < 5.0 and after < 0.0:
			after = t
		if s > 60.0 and s < INF and before < 0.0:
			before = t
		t += 0.5
	v.time = after
	eq(Menu.describe(v, cell), "Window. You feel a slight draft. The curtain is still settling.", "just after it stirred")
	v.time = before
	eq(Menu.describe(v, cell), "Window. You feel a slight draft.", "long after")
	v.free()
