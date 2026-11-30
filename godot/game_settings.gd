extends Node
## The client's own settings, kept on this computer in user://settings.cfg: how the window is shown,
## and where Python is if it is not found by itself. The game's settings (vault folders, names) stay
## with the server.

const PATH := "user://settings.cfg"
const WINDOW_MODES := ["windowed", "borderless", "fullscreen"]

var window_mode := "windowed"
var python := ""  # empty: Backend looks in the usual places

var _cfg := ConfigFile.new()


func _ready() -> void:
	_cfg.load(PATH)  # a missing file is fine: the defaults stand
	window_mode = str(_cfg.get_value("window", "mode", "windowed"))
	if window_mode not in WINDOW_MODES:
		window_mode = "windowed"
	python = str(_cfg.get_value("server", "python", ""))
	apply_window()


func set_window_mode(mode: String) -> void:
	if mode not in WINDOW_MODES:
		return
	window_mode = mode
	_cfg.set_value("window", "mode", mode)
	_cfg.save(PATH)
	apply_window()


## windowed: a normal window with a frame. borderless: a frameless window covering the screen, so
## switching away is instant. fullscreen: the system's fullscreen mode.
func apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	match window_mode:
		"fullscreen":
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		"borderless":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			var screen := DisplayServer.window_get_current_screen()
			DisplayServer.window_set_position(DisplayServer.screen_get_position(screen))
			DisplayServer.window_set_size(DisplayServer.screen_get_size(screen))
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
