extends Node
## The client's own settings, kept on this computer in user://settings.cfg: how the window is shown,
## and where Python is if it is not found by itself. The game's settings (vault folders, names) stay
## with the server.

const PATH := "user://settings.cfg"
const WINDOW_MODES := ["windowed", "borderless", "fullscreen"]
## The base picture: everything is laid out for 960x540 and scaled up in whole steps (x2 fills a
## 1920x1080 screen). A window that is not a whole multiple gets dark bars round the picture.
const BASE := Vector2i(960, 540)
const MIN_WINDOW := Vector2i(480, 270)

var window_mode := "windowed"
var window_size := BASE  # the windowed size, remembered between runs
## Test runs (scenarios, unit tests) ignore the saved settings and keep the window as it starts.
var testing := false
var python := ""  # empty: Backend looks in the usual places
var debug := false  # Debug mode (Esc menu): the performance readout in the top right, and user://perf.log
var running := false  # the owner runs rather than walks (R toggles it)
var log_height := 78  # the talk box's log strip, dragged taller or shorter by its top edge (OWNER, 9 Dec)

var _cfg := ConfigFile.new()


## Arguments set while running (scenario.gd's batch sets "scenario" for each picture in turn); they win
## over the command line.
static var overrides := {}


## The value after `--name` among the arguments after `--` on the command line ("" if absent).
static func arg(name: String) -> String:
	if overrides.has(name):
		return overrides[name]
	var args := OS.get_cmdline_user_args()
	var i := args.find("--" + name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


static func flag(name: String) -> bool:
	return ("--" + name) in OS.get_cmdline_user_args()


func _ready() -> void:
	testing = flag("no-server") or flag("offline") or arg("scenario") != ""
	debug = flag("debug")  # --debug: Debug mode for this run (pictures of the readout)
	if testing:
		return
	_cfg.load(PATH)  # a missing file is fine: the defaults stand
	window_mode = str(_cfg.get_value("window", "mode", "windowed"))
	if window_mode not in WINDOW_MODES:
		window_mode = "windowed"
	python = str(_cfg.get_value("server", "python", ""))
	debug = debug or bool(_cfg.get_value("debug", "on", false))
	running = bool(_cfg.get_value("walk", "running", false)) if not testing else false
	log_height = int(_cfg.get_value("talk", "log_height", 78)) if not testing else 78
	var saved = _cfg.get_value("window", "size", BASE)
	if saved is Vector2i:
		window_size = saved.max(MIN_WINDOW)
	apply_window()


## Whole steps while the window holds at least one 960x540 picture; below that the picture is shrunk
## to fit (not cropped), the one case where pixels are not whole.
static func stretch_for(window: Vector2i) -> int:
	if window.x >= BASE.x and window.y >= BASE.y:
		return Window.CONTENT_SCALE_STRETCH_INTEGER
	return Window.CONTENT_SCALE_STRETCH_FRACTIONAL


## How many times the base picture is scaled up in a window of this size (1 when smaller: shrunk to fit).
static func whole_scale(window: Vector2i) -> int:
	return maxi(1, mini(window.x / BASE.x, window.y / BASE.y))


func _enter_tree() -> void:
	get_tree().root.size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	var root := get_tree().root
	var s := stretch_for(root.size)
	if root.content_scale_stretch != s:
		root.content_scale_stretch = s


## Closing the game remembers the windowed size for next time.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_remember_size()


func _remember_size() -> void:
	if testing or window_mode != "windowed" or DisplayServer.get_name() == "headless":
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return
	window_size = DisplayServer.window_get_size().max(MIN_WINDOW)
	_cfg.set_value("window", "size", window_size)
	_cfg.save(PATH)


func set_log_height(h: int) -> void:
	log_height = h
	if testing:
		return
	_cfg.set_value("talk", "log_height", h)
	_cfg.save(PATH)


func set_running(on: bool) -> void:
	running = on
	if testing:
		return
	_cfg.set_value("walk", "running", on)
	_cfg.save(PATH)


func set_debug(on: bool) -> void:
	debug = on
	if testing:
		return
	_cfg.set_value("debug", "on", on)
	_cfg.save(PATH)


func set_window_mode(mode: String) -> void:
	if mode not in WINDOW_MODES:
		return
	_remember_size()  # leaving the window: keep its size for coming back
	window_mode = mode
	if testing:
		return
	_cfg.set_value("window", "mode", mode)
	_cfg.save(PATH)
	apply_window()


## windowed: a normal window with a frame, at the size it had last time (960x540 the first time). borderless: a frameless window covering the screen, so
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
			var was_windowed := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED \
					and not DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_min_size(MIN_WINDOW)
			var room := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			var size := window_size.min(room.size)
			if was_windowed and DisplayServer.window_get_size() == size:
				return  # already right (the first start): leave it where the system put it
			DisplayServer.window_set_size(size)
			DisplayServer.window_set_position(room.position + (room.size - size) / 2)
