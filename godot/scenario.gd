extends Node
## Screenshots for checking the look (scripts/godot_check.py):
## `godot --path godot --resolution 960x540 -- --offline <tests/api_examples> --scenario shell --shot out.png`
## loads the scenario (`shell` is the main screen; others are res://scenarios/<name>.tscn), waits for
## it to settle, saves the window as a PNG and quits. Without --shot it does nothing.
## `--scenarios a,b,c --shots <folder>` takes them all in one launch (<folder>/<name>.png each), so the
## window comes up once instead of once a picture (OWNER, 9 Dec: Godot takes the screen's focus when it
## starts). Each scenario gets a fresh scene; what an autoload remembers may differ from a launch of its
## own, so godot_check.py takes any picture that does not match again on its own.

const SETTLE_FRAMES := 20
const PortraitCard := preload("res://ui/portrait_card.gd")
const MAIN_SCENE := ["world", "shell", "talk", "menu", "ledger", "ledger_entry", "settle", "settle_sit", "board", "board_image", "game_menu", "owner_sit", "character", "settings", "testroom", "atelier", "testroom_art", "imp", "lap", "cellar", "atelier_room", "atelier_night", "painting_open", "bench", "scale", "scale_now"]


func _ready() -> void:
	var shots := GameSettings.arg("shots")
	var names := GameSettings.arg("scenarios")
	if shots != "" and names != "":
		_batch(names.split(",", false), shots)
		return
	var shot := GameSettings.arg("shot")
	if shot == "":
		return
	PortraitCard.still = true  # the talk box's portraits hold still, so a picture is the same every run
	var scenario := GameSettings.arg("scenario")
	if scenario != "" and scenario not in MAIN_SCENE:
		get_tree().change_scene_to_file.call_deferred("res://scenarios/%s.tscn" % scenario)
	var err := await _take(shot, scenario)
	get_tree().quit(0 if err == OK else 1)


## Every scenario in turn in this one launch, each in a fresh scene.
func _batch(names: PackedStringArray, folder: String) -> void:
	PortraitCard.still = true
	var failed := 0
	for i in names.size():
		var scenario := names[i]
		GameSettings.overrides["scenario"] = scenario
		var own := "res://scenarios/%s.tscn" % scenario  # a scene of its own, if there is one; else the main scene handles it
		var scene := own if scenario not in MAIN_SCENE and ResourceLoader.exists(own) else "res://main.tscn"
		if i > 0 or scene != "res://main.tscn":  # the first main-scene one is already loading
			get_tree().change_scene_to_file.call_deferred(scene)
			await get_tree().process_frame
		if await _take(folder.path_join(scenario + ".png"), scenario) != OK:
			failed += 1
	get_tree().quit(0 if failed == 0 else 1)


func _take(shot: String, scenario: String) -> Error:
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(shot)
	print("SHOT %s %dx%d %s" % [scenario, img.get_width(), img.get_height(), "ok" if err == OK else "error %d" % err])
	return err
