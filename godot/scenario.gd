extends Node
## Screenshots for checking the look (scripts/godot_check.py):
## `godot --path godot --resolution 960x540 -- --offline <tests/api_examples> --scenario shell --shot out.png`
## loads the scenario (`shell` is the main screen; others are res://scenarios/<name>.tscn), waits for
## it to settle, saves the window as a PNG and quits. Without --shot it does nothing.

const SETTLE_FRAMES := 20
const PortraitCard := preload("res://ui/portrait_card.gd")


func _ready() -> void:
	var shot := GameSettings.arg("shot")
	if shot == "":
		return
	PortraitCard.still = true  # the talk box's portraits hold still, so a picture is the same every run
	var scenario := GameSettings.arg("scenario")
	if scenario != "" and scenario not in ["world", "shell", "talk", "menu", "ledger", "ledger_entry", "settle", "settle_sit", "board", "board_image", "game_menu", "owner_sit", "character", "settings", "testroom", "atelier", "testroom_art", "imp", "lap", "cellar", "atelier_room", "atelier_night", "painting_open", "bench", "scale", "scale_now"]:  # those are the main scene
		get_tree().change_scene_to_file.call_deferred("res://scenarios/%s.tscn" % scenario)
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(shot)
	print("SHOT %s %dx%d %s" % [scenario, img.get_width(), img.get_height(), "ok" if err == OK else "error %d" % err])
	get_tree().quit(0 if err == OK else 1)
