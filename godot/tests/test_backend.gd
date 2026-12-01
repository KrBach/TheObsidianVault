extends "res://tests/test_case.gd"
## The Backend's offline mode and the recorded examples it answers from (tests/api_examples/).


func examples() -> String:
	return repo().path_join("tests/api_examples")


func test_repo_root_holds_the_server() -> void:
	check(FileAccess.file_exists(repo().path_join("obsidian_vault/server.py")), "no obsidian_vault/server.py in " + repo())


func test_offline_answers_from_the_owner_examples() -> void:
	var backend = load("res://backend.gd").new()
	backend.load_examples(examples())
	eq(backend.state, "ready")
	check(backend.offline.has("GET /api/world"), "no world example")
	check(backend.offline.has("GET /api/health"), "no health example")
	eq(int(backend.offline["GET /api/health"]["body"]["api_version"]), backend.API_VERSION, "api_version")
	eq(backend.offline["GET /api/world"]["body"]["role"], "owner", "the owner's world, not the guest's")
	backend.free()


func test_the_world_example_has_what_a_renderer_needs() -> void:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(examples().path_join("world_owner.json")))
	var w: Dictionary = ex["body"]
	for key in ["map", "legend", "tiles", "creatures", "rooms", "lighting", "assets"]:
		check(w.has(key), "world has no " + key)
	check(w["map"] is Array and w["map"].size() > 10, "map rows")
	var missing := {}
	for row in w["map"]:
		for glyph in row:
			if not w["legend"].has(glyph):
				missing[glyph] = true
	eq(missing.keys(), [], "map glyphs missing from the legend")


func test_settings_window_modes() -> void:
	var gs = load("res://game_settings.gd")
	eq(gs.WINDOW_MODES, ["windowed", "borderless", "fullscreen"])


func test_settings_base_scaling() -> void:
	var gs = load("res://game_settings.gd")
	eq(gs.BASE, Vector2i(960, 540))
	eq(gs.whole_scale(Vector2i(960, 540)), 1)
	eq(gs.whole_scale(Vector2i(1920, 1080)), 2)  # borderless on his screen: x2, no bars
	eq(gs.whole_scale(Vector2i(1700, 1000)), 1)  # a dragged window: x1 with bars
	eq(gs.whole_scale(Vector2i(2000, 1100)), 2)
	eq(gs.whole_scale(Vector2i(2880, 1620)), 3)
	eq(gs.whole_scale(Vector2i(600, 340)), 1)
	eq(gs.stretch_for(Vector2i(960, 540)), Window.CONTENT_SCALE_STRETCH_INTEGER)
	eq(gs.stretch_for(Vector2i(1500, 900)), Window.CONTENT_SCALE_STRETCH_INTEGER)
	eq(gs.stretch_for(Vector2i(800, 600)), Window.CONTENT_SCALE_STRETCH_FRACTIONAL)  # smaller: fit, not crop
	eq(gs.stretch_for(Vector2i(1200, 500)), Window.CONTENT_SCALE_STRETCH_FRACTIONAL)
