extends Control
## The client's screen: the vault once the server is ready, and a menu (Esc) with the connection's
## state and the window settings. While the server starts, or if it fails, the menu stays open.
##
## `godot --path godot -- --smoke` prints the outcome and quits: "SMOKE ready …" or "SMOKE failed …".

const WorldView := preload("res://world/world_view.gd")
const View := preload("res://world/view.gd")
const Lighting := preload("res://world/lighting.gd")
const Walking := preload("res://world/walking.gd")
const CAMERA_RATE := 0.12  # the camera eases toward the owner, per 60th of a second (iso.js)
const TALK_RANGE := 2  # how near Tally the owner must be to talk (main.js)
const TallyMind := preload("res://world/tally_mind.gd")
const Poses := preload("res://world/poses.gd")
const PortraitCard := preload("res://ui/portrait_card.gd")
const Ledger := preload("res://ui/ledger.gd")
const Board := preload("res://ui/board.gd")
const Character := preload("res://ui/character.gd")
const Settings := preload("res://ui/settings.gd")
const TestRoom := preload("res://ui/testroom.gd")
const ScaleRoom := preload("res://ui/scale_room.gd")
const GameMenu := preload("res://ui/game_menu.gd")
const Screenshot := preload("res://ui/screenshot.gd")
const QuitDialog := preload("res://ui/quit_dialog.gd")
const PaintingView := preload("res://ui/painting_view.gd")
const PerfReadout := preload("res://ui/perf_readout.gd")
const GhostBench := preload("res://ghost/ghost_bench.gd")
const ConsoleView := preload("res://systems/console/console_view.gd")
const ReputationPanel := preload("res://ghost/reputation_panel.gd")
const Bench := preload("res://bench.gd")
const Residents := preload("res://world/residents.gd")
const Floors := preload("res://world/floors.gd")
const RESIDENT_STEP := 0.15  # seconds: the residents' moments (denizens.js: every 150 ms)
const BRASS_POLL := 4.0
const CAT_SAVE := 5.0
const LEDGER_POLL := 20.0  # seconds between looks at what waits in the ledger
const DIALOG_HALF_WIDTH := 440  # the dialogue row: 880 of the 960 px drawing, portraits included
const DIALOG_HEIGHT := {false: 200, true: 290}  # normal, and the larger talk box (E)
const TALK_LINES_MAX := 4  # the talk line grows to this many lines, then scrolls
const SHOW_FOR := 12.0  # seconds the full box stays open after a look or an inspect
const LOG_HEIGHTS := Vector2i(46, 300)  # the log strip outside a conversation (OWNER, 9 Dec, like BG2): its
## height is dragged by the top edge between these, and remembered (GameSettings.log_height)
const Menu := preload("res://world/context_menu.gd")
const SAVE_EVERY := 5.0  # seconds between saves of Tally's place, when it changed
const IDLE_STOP_MS := 30 * 60 * 1000  # no check-ins after this long without input
const ARRIVAL_CHAIN := 8  # arrival check-ins in a row before the timer takes over (Tally's request, 1 Dec)

var _menu: Control  # the start screen: connecting, or why it failed
var _game_menu: PanelContainer  # ui/game_menu.gd: Esc in the game
var _game_menu_layer: CanvasLayer
var _quitting := false
var _quit_layer: CanvasLayer  # "Errands are currently running!" (ui/quit_dialog.gd)
var _quit_dialog: QuitDialog
var _painting_layer: CanvasLayer  # one of Tally's paintings, opened large (ui/painting_view.gd)
var _painting_view: PaintingView
var frame_times := {}  # this frame's parts in µs (tally, residents, rest): the bench reads them
var _quit_then: Callable  # what quitting means where it was asked for (the menu's Quit, the window's close)
var _quit_cue := ""
var _door_from = null  # Vector2i: where the owner stood before stepping onto the front door, while it asks
var _status: Label
var _mode: OptionButton
var _retry: Button
var _world: Node2D
var _camera: Camera2D
var _log: RichTextLabel
var _line: TextEdit  # Enter sends, Shift+Enter a new line; grows to TALK_LINES_MAX lines
var _hint: Label
var _tall := false  # the larger talk box (E, or the menu)
var _talking := false
var _mid_line := false  # Tally's reply is part way through a line in the log
var _full := false  # the talk box is open (a conversation, or a look for a moment); else the small log strip
var _close_btn: Button
var _grip: Control  # the log strip's top edge: drag it to make the strip taller or shorter
var _arrows: VBoxContainer  # the strip's scroll buttons, up and down
var _drag_h := -1.0  # the strip's height while its edge is being dragged, else -1
var _held_said := -100000  # when the "you are talking" note was last shown (ms)
var _interact_with := ""  # "cat" while the talk box is the word parser's (Interact in the right-click menu)
var _world_loading := false  # a "world" event is fetching the changed rooms: an intent waits for it
var _held_intent = null  # the intent that came while it did (a settle in the chair just placed)
var _busy := false
var _reply_from := -1  # where Tally's reply starts in the log's text, while it streams
var _mind: RefCounted  # Tally's own movement (world/tally_mind.gd)
var _dialog: Control  # [who or what you deal with] [the dialogue] [you]: only up while interacting
var _left: VBoxContainer  # PortraitCard
var _right: VBoxContainer  # PortraitCard: OWNER
var _hide_at := 0.0
var _tally_card := {}  # name, colour, image, clips: how Tally's card is shown
var _cat_card := {}  # Vellum's portrait, closed eyes and mrrp (_character_portrait) and frame colour
var _ledger: PanelContainer  # ui/ledger.gd, over the map while open
var _ledger_layer: CanvasLayer
var _ledger_flag: Button  # top right: how many entries wait
var _waiting := 0
var _ledger_acc := 0.0
var _res: RefCounted  # world/residents.gd: Vellum and Brass
var _res_acc := 0.0
var _brass_acc := 0.0
var _cat_acc := 0.0
var _shot_acc := 0.0  # Tally's take_screenshot: the client asks the server every SHOT_POLL seconds
var _shooting := false
const SHOT_POLL := 1.0
var _last_cat := ""
var _ctx: PanelContainer  # the right-click menu (a panel in the UI, not a popup window)
var _ctx_opts := []
var _character: PanelContainer  # ui/character.gd, over the map while open
var _character_layer: CanvasLayer
var _settings: PanelContainer  # ui/settings.gd, over the map while open
var _settings_layer: CanvasLayer
var _testroom: PanelContainer  # ui/testroom.gd, over the map while open
var _testroom_layer: CanvasLayer
var _console_layer: CanvasLayer  # the debug console (backtick): the ghost test bench's commands
var _console: Control
var _rep_layer: CanvasLayer  # the reputation panel (ghost/reputation_panel.gd)
var _rep_panel: Control
var ghost_bench  # ghost/ghost_bench.gd: the ghost's reputation, quests and talk, saved in user://ghost.json
var _ghost_thread: Thread = null  # the ghost's understanding, while a model tier thinks
## Where the ghost's model tier listens (scripts/ghost/model.sh start). Nothing there: rules alone.
const GHOST_MODEL_URL := "http://127.0.0.1:8091"
var _scale_layer: CanvasLayer  # ui/scale_room.gd, the grey-box room for the scale guide
var _board: PanelContainer  # ui/board.gd, over the map while open
var _board_layer: CanvasLayer
var _board_on_arrival := false  # "Read the notice board" from afar: open it once there
var _bell_on_arrival := false  # "Ring the bell" from afar: ring it once there
var _chime: AudioStreamPlayer  # the bell's note, made in code until there is a sound file
var _talk_on_arrival := false  # "Talk to Tally" from afar: open the talk line once beside them
var _step_acc := 0.0
var _save_acc := 0.0
var _check_acc := 0.0
var _check_every := 0.0  # seconds; 0: check-ins off
var _last_saved := ""
var _last_input := 0.0
var _last_ping := -1e12
var _checking := false
var _arrival_chain := 0  # arrival check-ins in a row so far (_arrival_check_in)
var _last_said := ""
var _last_reply := ""


## The game's lettering: Alagard by Hewett Tsoi (godot/fonts/README.md, CREDITS.md), a 16 px bitmap
## font, so 16 px with no smoothing. Loaded from the file, so it needs no import step.
static func game_theme() -> Theme:
	var font := FontFile.new()
	font.load_dynamic_font(ProjectSettings.globalize_path("res://fonts/alagard.ttf"))
	font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	font.hinting = TextServer.HINTING_NONE
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 16
	return theme


func _ready() -> void:
	if not GameSettings.testing:
		call_deferred("bench")  # the ghost's model starts loading now, not at the first word to it
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = game_theme()
	RenderingServer.set_default_clear_color(Color("#030206"))  # the void outside the map (PALETTE.void)

	get_tree().set_auto_accept_quit(false)  # closing the window asks first when errands run (request_quit)
	add_child(_vignette())
	add_child(_talk_box())
	var layer := CanvasLayer.new()  # the menu above everything
	layer.layer = 3
	add_child(layer)
	_menu = CenterContainer.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_menu)
	var panel := PanelContainer.new()
	panel.theme = game_theme()
	_menu.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := Label.new()
	title.text = "The Obsidian Vault"
	title.add_theme_font_size_override("font_size", 32)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(520, 0)
	box.add_child(_status)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	var label := Label.new()
	label.text = "Window:"
	row.add_child(label)
	_mode = OptionButton.new()
	for m in GameSettings.WINDOW_MODES:
		_mode.add_item(m.capitalize())
	_mode.selected = GameSettings.WINDOW_MODES.find(GameSettings.window_mode)
	_mode.item_selected.connect(func(i): GameSettings.set_window_mode(GameSettings.WINDOW_MODES[i]))
	row.add_child(_mode)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(buttons)
	_retry = Button.new()
	_retry.text = "Try again"
	_retry.pressed.connect(func(): Backend.start())
	buttons.add_child(_retry)
	var quit := Button.new()
	quit.text = "Quit"
	quit.pressed.connect(func(): request_quit(func(): get_tree().quit()))
	buttons.add_child(quit)

	Backend.state_changed.connect(_on_state)
	_on_state(Backend.state, Backend.message)


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton:
		_touched()


## Any input: check-ins may go on, and the server's idle timer starts again (at most once a minute).
func _touched() -> void:
	_last_input = Time.get_ticks_msec()
	if _last_input - _last_ping >= 60000 and _world:
		_last_ping = _last_input
		Backend.request("POST", "/api/activity", {})


func _unhandled_input(event: InputEvent) -> void:
	if _painting_layer and _painting_layer.visible:
		if (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed):
			_painting_layer.visible = false  # Esc, any key or a click puts it back on the wall
		get_viewport().set_input_as_handled()
		return
	if _quit_layer and _quit_layer.visible:
		if event.is_action_pressed("ui_cancel"):  # Esc: keep playing
			_quit_layer.visible = false
		get_viewport().set_input_as_handled()
		return
	if _character_layer and _character_layer.visible:
		if event.is_action_pressed("ui_cancel"):
			_character_layer.visible = false
			get_viewport().set_input_as_handled()
		return  # the character window is open: the map and keys wait
	if _settings_layer and _settings_layer.visible:
		if event.is_action_pressed("ui_cancel"):
			_settings_layer.visible = false
			get_viewport().set_input_as_handled()
		return  # the settings window is open: the map and keys wait
	if _scale_layer and _scale_layer.visible:
		if event.is_action_pressed("ui_cancel"):
			_scale_layer.visible = false
		get_viewport().set_input_as_handled()
		return  # the scale room is open: the map waits
	if _testroom_layer and _testroom_layer.visible:
		if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_F9):
			_testroom_layer.visible = false
			get_viewport().set_input_as_handled()
		return  # the test room is open: the map waits
	if _rep_layer and _rep_layer.visible:
		if event.is_action_pressed("ui_cancel"):
			_rep_layer.visible = false
			get_viewport().set_input_as_handled()
		return  # the reputation panel is open: the map waits
	if _world and not _talking and event is InputEventKey and event.pressed and event.keycode == KEY_QUOTELEFT:
		open_console()
		get_viewport().set_input_as_handled()
		return
	if _world and not _talking and event is InputEventKey and event.pressed and event.keycode == KEY_F9:
		open_testroom()
		get_viewport().set_input_as_handled()
		return
	if _board_layer and _board_layer.visible:
		if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_B):
			_board_layer.visible = false
			get_viewport().set_input_as_handled()
		return  # the board is open: the map waits
	if _ledger_layer and _ledger_layer.visible and event.is_action_pressed("ui_cancel"):
		_ledger_layer.visible = false
		get_viewport().set_input_as_handled()
		return
	if _ledger_layer and _ledger_layer.visible:
		return  # the ledger is open: the map waits
	if _world and not _talking and event is InputEventKey and event.pressed and event.keycode == KEY_P:
		open_ledger()
		get_viewport().set_input_as_handled()
		return
	if _world and not _talking and event is InputEventKey and event.pressed and event.keycode == KEY_B:
		open_board()
		get_viewport().set_input_as_handled()
		return
	if _ctx and _ctx.visible and (event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed)):
		_ctx.visible = false  # a click elsewhere, or Esc, closes the menu
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and _talking:
		close_dialog()
		get_viewport().set_input_as_handled()
		return
	if _world and not _talking and event is InputEventKey and event.pressed and event.keycode == KEY_E \
			and not _menu.visible and not _game_menu_layer.visible:
		set_tall(not _tall)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and _world:
		if _game_menu_layer.visible:
			_close_game_menu()
		else:
			open_game_menu()
		get_viewport().set_input_as_handled()
		return
	if _world == null or _menu.visible or _game_menu_layer.visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_N and not _talking:
		new_conversation()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_X, KEY_Z] and not _talking:
		var why: String = _world.rest_key("sit" if event.keycode == KEY_X else "lie")
		if why != "":
			say(why)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R and not _talking:
		GameSettings.set_running(not GameSettings.running)
		say("[color=#a89a78]%s[/color]" % ("You run. (R to walk)" if GameSettings.running else "You walk. (R to run)"))
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_T, KEY_ENTER]:
		start_talking()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and Walking.KEYS.has(event.keycode):
		if event.echo:  # a held key walks on as each glide arrives (WorldView._walk_on_held_key), not at the key-repeat rate
			get_viewport().set_input_as_handled()
			return
		var d: Vector2i = Walking.KEYS[event.keycode]
		_world.walk_keys = true  # the world has the keyboard: holding the key walks on
		if not _world.step(d.x, d.y) and _world.id_at(_world.player["x"] + d.x, _world.player["y"] + d.y) == "bell":
			ring_bell()  # walking into the bell rings it (main.js move)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _talking:  # in a conversation you stay put until it closes (OWNER, 9 Dec)
			_held_in_talk()
			get_viewport().set_input_as_handled()
			return
		_talk_on_arrival = false
		_board_on_arrival = false
		_bell_on_arrival = false
		var clicked: Vector2i = _world.cell_at(_world.get_local_mouse_position())
		if _world.id_at(clicked.x, clicked.y) == "bell":
			_go_ring(clicked)
		else:
			_world.walk_to(clicked)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		open_menu(_world.thing_at(_world.get_local_mouse_position()), get_viewport().get_mouse_position())
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _world == null:
		return
	var p: Dictionary = _world.player
	var target := View.to_screen(p["rx"], p["ry"]) - Vector2(0, 20)  # the owner a little below the middle
	if GameSettings.testing:
		_camera.position = target  # test runs: no easing, so the picture is the same every time
	else:
		_camera.position = Vector2(Walking.ease(_camera.position.x, target.x, CAMERA_RATE, delta),
				Walking.ease(_camera.position.y, target.y, CAMERA_RATE, delta))
	var t0 := Time.get_ticks_usec()
	_tally_life(delta)
	var t1 := Time.get_ticks_usec()
	_residents_life(delta)
	_screenshot_poll(delta)
	var t2 := Time.get_ticks_usec()
	frame_times["tally"] = t1 - t0
	frame_times["residents"] = t2 - t1
	_ledger_acc += delta
	if _ledger_acc >= LEDGER_POLL and not GameSettings.testing:
		_ledger_acc = 0.0
		_check_ledger(false)
		if _board:
			_board.check_errands()
	if _full and not _talking and not _busy and not GameSettings.testing and Time.get_ticks_msec() / 1000.0 > _hide_at:
		_set_box(false)
	if _board_on_arrival and _world.player["path"].is_empty() and not _world.player["moving"]:
		_board_on_arrival = false
		say("[color=#a89a78]You look over the notice board.[/color]")
		open_board()
	if _bell_on_arrival and _world.player["path"].is_empty() and not _world.player["moving"]:
		_bell_on_arrival = false
		ring_bell()
	if _talk_on_arrival and _world.player["path"].is_empty() and not _world.player["moving"]:
		_talk_on_arrival = false
		start_talking()
	_world.extra_lights[0]["x"] = p["rx"]  # the lantern goes where the owner goes
	_world.extra_lights[0]["y"] = p["ry"]
	if _world.extra_lights.size() > 1:  # Tally's faint glow, on the floor shown only
		var here: bool = int(_world.tally.get("level", 0)) == _world.shown
		_world.extra_lights[1]["x"] = _world.tally["rx"] if here else -1000.0
		_world.extra_lights[1]["y"] = _world.tally["ry"] if here else -1000.0


## The owner went up or down the stairs: the talk line closes, and the log says where they are.
func _on_level(level: int) -> void:
	_talk_on_arrival = false
	_board_on_arrival = false
	_bell_on_arrival = false
	if _talking:
		stop_talking()
	var p: Dictionary = _world.player
	var room: Dictionary = _world.room_at(p["x"], p["y"])
	var where := str(room.get("name", Floors.name_of(_world.full, level)))
	say("[color=#d8c890]%s[/color]" % _escape(where))
	if str(room.get("desc", "")) != "":
		say("[color=#a89a78]%s[/color]" % _escape(_fill(str(room["desc"]))))
	if int(_world.tally.get("level", 0)) == level and _mind and _mind.doing["kind"] != "follow":
		say("[color=#a89a78]Tally is here, %s.[/color]" % _escape(_mind.doing_text()))


func _on_state(state: String, message: String) -> void:
	_status.text = message
	_retry.visible = state == "failed"
	if "--smoke" in OS.get_cmdline_user_args() and state in ["ready", "failed"]:
		print("SMOKE %s %s" % [state, message.replace("\n", " ")])
		if state == "ready":  # one line to Tally through the real stream; the events' types, in order
			var types := []
			await Backend.talk("Hello from the smoke run.", "", {}, func(ev): types.append(str(ev.get("type"))))
			print("SMOKE talk %s" % " ".join(types))
		get_tree().quit(0 if state == "ready" else 1)
		return
	if state == "ready" and _world == null:
		_load_world()


func _load_world() -> void:
	var res := await Backend.get_world()
	if res["status"] != 200:
		_status.text = "The server did not send the world (%s)." % res["status"]
		return
	_world = WorldView.new()
	_world.on_log = func(t: String): say("[color=#a89a78]%s[/color]" % _escape(t))
	if _dialog and not _full:
		_set_box(false)  # the small log strip is always there once the world is
	_world.on_level = _on_level
	_world.on_exit = _at_the_door
	add_child(_world)
	move_child(_world, 0)  # below the menu
	_world.set_world(res["body"], Backend.repo_root().path_join("art"))
	var spawn := Vector2i(_world.spawn_cell())
	_world.place_player(spawn)
	# the owner carries a small lantern (moved with them in _process)
	var creatures: Dictionary = res["body"].get("creatures", {})
	var lantern = creatures.get("player", {}).get("iso", {}).get("light")
	_world.extra_lights = [Lighting.make_light(spawn.x, spawn.y, lantern if lantern is Dictionary else {})]
	var glow = creatures.get("tally", {}).get("iso", {}).get("light")  # Tally's faint glow
	if glow is Dictionary:
		_world.extra_lights.append(Lighting.make_light(_world.tally["rx"], _world.tally["ry"], glow))
	_camera = Camera2D.new()
	_camera.position = View.to_screen(spawn.x, spawn.y) - Vector2(0, 20)
	_world.add_child(_camera)
	_camera.make_current()
	_menu.visible = false
	_start_mind(res["body"])
	_setup_cards(res["body"])
	_start_residents(res["body"])
	_fetch_paintings()
	_setup_ledger()
	_setup_board()
	_setup_character()
	_setup_settings()
	if _res:  # the imp runs errands out and brings reports back as the board sees them change
		_board.errand_out.connect(_res.errand_out)
		_board.errand_back.connect(_res.errand_back)
	_setup_game_menu()
	var room: Dictionary = _world.room_at(spawn.x, spawn.y)
	say("[color=#f0b43a]%s[/color]" % room.get("name", "The vault"))
	say("[color=#8a8098]Walk with the arrow keys or by clicking; R runs. T talks to Tally when you are near. B opens the notice board. Esc opens the menu.[/color]")
	if GameSettings.flag("print-where"):  # the game-state line Tally would get now, for checking it
		print("WHERE " + _where())
		get_tree().quit()
		return
	if GameSettings.arg("scenario") == "menu":  # the right-click menu open on Tally
		_world.place_player(talk_spots()[0])
		open_menu(Vector2i(_world.tally["x"], _world.tally["y"]), Vector2(560, 180))
	if GameSettings.arg("scenario") == "ledger":
		open_ledger()
	if GameSettings.arg("scenario") == "ledger_entry":
		open_ledger()
		await get_tree().process_frame
		await _ledger.refresh()
		_ledger._show_entry(_ledger.items[0]["id"])
	if GameSettings.arg("scenario") in ["settle", "settle_sit"]:  # Tally lying on the couch (or sitting in the chair) by the pool
		var seat := Vector2i(39, 14) if GameSettings.arg("scenario") == "settle" else Vector2i(49, 14)
		_world.tally.merge({"x": seat.x, "y": seat.y, "rx": float(seat.x), "ry": float(seat.y)}, true)
		_mind.set_pose("lie" if seat.x == 39 else "sit")
		_world.place_player(Vector2i(seat.x + 2, seat.y - 2))
	if GameSettings.arg("scenario") == "owner_sit":  # the owner sitting in the chair by the pool, the menu open on them
		_world.place_player(Vector2i(49, 14))
		_world.settle_player()
		open_menu(Vector2i(49, 14), Vector2(560, 180))
	if GameSettings.arg("scenario") == "character":  # the Character window, from the recorded example
		await open_character()
	if GameSettings.arg("scenario") == "settings":  # the Settings window, with made-up values (no example: it shows the owner's paths)
		_settings_layer.visible = true
		_settings.fill({"core_dir": {"path": "~/Vault", "exists": true}, "work_dir": {"path": "", "exists": false},
				"browser": "safari", "browsers": ["safari", "chrome", "off"], "block_budget": 15, "daily_cap": null,
				"idle_minutes": 30, "config_file": "~/Library/Application Support/TheObsidianVault/config.toml"})
	if GameSettings.arg("scenario") in ["scale", "scale_now"]:  # the scale room, proposed or today's numbers
		open_scale_room()
		if GameSettings.arg("scenario") == "scale_now":
			_scale_layer.get_child(0).use("now")
	if GameSettings.arg("scenario") == "testroom":  # the test room on the glint floor (it has a glow mask), or --tile <id>
		await open_testroom(GameSettings.arg("tile") if GameSettings.arg("tile") != "" else "floor_glint")
	if GameSettings.arg("scenario") == "testroom_art":  # the test room on the fireplace: its art versions in a row
		await open_testroom("fireplace")
	if GameSettings.arg("scenario") in ["doorway", "cutaway"]:  # the Library's door in dressed stone: from the Entrance Hall (a jamb each side), or just inside (the wall in front cut to a stump)
		var w: Dictionary = _world.full.duplicate(true)
		for n in ["wall", "wall_left", "wall_right", "wall_left_door", "wall_right_door", "wall_left_door_back", "wall_right_door_back"]:
			w["asset_paths"][n + ".png"] = "assets/candidates/walls/dressed-stone/%s.png" % n
		w["assets"] = w["asset_paths"].keys()
		_world.set_world(w, Backend.repo_root().path_join("art"))
		_world.place_player(Vector2i(34, 16) if GameSettings.arg("scenario") == "doorway" else Vector2i(29, 10))
	if GameSettings.arg("scenario") == "interact":  # right-click Vellum, Interact, a line for the word parser
		_world.place_player(Vector2i(_res.cat["x"], _res.cat["y"]) + Vector2i(0, 1))
		_on_menu_opts(Menu.options(_world, Vector2i(_res.cat["x"], _res.cat["y"]))["opts"], 1)
		await send("look at the cat")
	if GameSettings.arg("scenario") == "imp":  # the imp crossing the Entrance Hall with a report for the board
		_world.place_player(Vector2i(40, 33))
		_res.errand_back({"id": "e1", "title": "Compare two lamps", "status": "done"})
		var t := 0.0
		_res.imp_step(t)
		while _res.imp["path"].size() > 4:
			t += 200.0
			_res.imp_step(t)
		_res.imp.merge({"rx": float(_res.imp["x"]), "ry": float(_res.imp["y"])}, true)
	if GameSettings.arg("scenario") == "lap":  # Vellum asleep on Tally's lap in the chair by the pool
		_world.tally.merge({"x": 49, "y": 14, "rx": 49.0, "ry": 14.0}, true)
		_mind.set_pose("sit")
		_world.place_player(Vector2i(47, 12))
		_res.cat.merge({"x": 49, "y": 14, "rx": 49.0, "ry": 14.0, "lap": "tally", "sleeping": true, "path": [],
				"lift": _res.lap_lift(_world.tally)}, true)
		_world.queue_redraw()
	if GameSettings.arg("at") != "":  # --at x,y: stand there (art previews: docs/tile-spec.md)
		var at := GameSettings.arg("at").split(",")
		_world.place_player(Vector2i(int(at[0]), int(at[1])))
	if GameSettings.arg("hour") != "":  # --hour h: the time of day daylight follows (windows, the Atelier)
		Lighting.hour = float(GameSettings.arg("hour"))
		_world.show_level(_world.shown)
	if GameSettings.arg("scenario") in ["atelier_room", "atelier_night"]:  # up the stairs in the Hearth, into the Atelier at noon (or 23:00)
		if GameSettings.arg("scenario") == "atelier_night":
			Lighting.hour = 23.0
		# Tally's three reading candles (lit only when dark): unlit at noon, lit at night
		for lv in _world.world.get("levels", []):
			if int(lv.get("level", 0)) == 1:
				for c in [[3, 7], [3, 10], [12, 8]]:
					var row := String(lv["map"][c[1]])
					lv["map"][c[1]] = row.substr(0, c[0]) + "i" + row.substr(c[0] + 1)
		# a sample painting on the Atelier's west wall: paintings hang on every floor
		_world.world["paintings"] = [{"id": "sample", "caption": "A sample", "date": "2026-12-02", "at": [1, 8], "level": 1, "face": "east"}]
		_world.set_world(_world.world, Backend.repo_root().path_join("art"))
		var up_img := Image.new()
		up_img.load_png_from_buffer(preload("res://tests/sample_png.gd").cushion())
		_world.painting_tex["sample"] = ImageTexture.create_from_image(up_img)
		_world.place_player(Vector2i(34, 25))
		_world.step(-1, 0)
		_world.place_player(Vector2i(8, 11), 1)  # a few steps in, looking north at the windows
	if GameSettings.arg("time") != "":  # --time t: the clock at t seconds (art previews: a light's pulse, frames)
		_world.time = float(GameSettings.arg("time"))
		_world.queue_redraw()
	if GameSettings.arg("scenario") in ["atelier", "painting_open"]:  # a painting on the Hearth's north wall, west of the fire (sample picture)
		_world.world["paintings"] = [{"id": "sample", "caption": "A sample", "date": "2026-12-02", "at": [41, 2], "level": 0, "face": "south"}]
		_world.set_world(_world.world, Backend.repo_root().path_join("art"))
		var img := Image.new()
		img.load_png_from_buffer(preload("res://tests/sample_png.gd").cushion())
		_world.painting_tex["sample"] = ImageTexture.create_from_image(img)
		_world.place_player(Vector2i(41, 6))
		if GameSettings.arg("scenario") == "painting_open":  # the painting opened large (inspect)
			open_painting(Vector2i(41, 2))
	if GameSettings.arg("scenario") == "cellar":  # down the stairs in the Hearth's east bay, into the cellar
		_world.place_player(Vector2i(54, 25))
		_world.step(1, 0)
		_world.place_player(Vector2i(9, 2), -1)  # a few steps in, among the crates
	if GameSettings.arg("scenario") in ["ghost", "console", "ghost_panel", "ghost_parse"]:  # the ghost test bench in the cellar's east end
		_world.place_player(Vector2i(54, 25))
		_world.step(1, 0)
		_world.place_player(Vector2i(14, 7), -1)
		if GameSettings.arg("scenario") == "ghost":  # Interact with the ghost, ask for work
			_on_menu_opts(Menu.options(_world, Vector2i(_world.ghost["x"], _world.ghost["y"]))["opts"], 1)
			await send("Do you have any work for me?")
		elif GameSettings.arg("scenario") == "ghost_parse":  # how the parser reads lines (the model is off in tests)
			open_console()
			for line in ["parse well met", "parse open the column", "parse don't kick the barel gently",
					"parse pick the four old bricks up and give them to the mason"]:
				_console.print_lines(["> " + line], "#8fa8c8")
				_console.print_lines(bench().run(line))
		elif GameSettings.arg("scenario") == "ghost_panel":  # the reputation panel, a feared reaver
			bench().apply_preset("a feared reaver")
			open_reputation_panel()
		else:  # the console over it: a line to the ghost, the factions, why the hammer waits
			open_console()
			for line in ["say hello", "factions", "why mason.hammer"]:
				_console.print_lines(["> " + line], "#8fa8c8")
				_console.print_lines(bench().run(line))
	if GameSettings.arg("scenario") == "bench":  # the frame budget (bench.gd): the Hearth, crowded
		var full: Dictionary = _world.full
		var rows: Array = full["map"].duplicate()
		var pieces := ["h", "R", "i", "b", "X", "i", "U", "c", "i", "S"]  # a third of them candles
		var n := 0
		for y in range(6, 25):
			var row := String(rows[y])
			for x in range(35, 54):
				if x % 3 == 1 and y % 3 == 1 and row[x] == ".":
					row[x] = pieces[n % pieces.size()]
					n += 1
			rows[y] = row
		full["map"] = rows
		_world.set_world(full, Backend.repo_root().path_join("art"))
		_mind.set_world(full)
		_world.place_player(Vector2i(44, 12))
		_world.tally.merge({"x": 41, "y": 12, "rx": 41.0, "ry": 12.0, "level": 0}, true)
		if _res:
			_res.set_world(full)
			_res.cat.merge({"x": 47, "y": 12, "rx": 47.0, "ry": 12.0, "level": 0}, true)
		var bench := Bench.new()
		bench.main = self
		add_child(bench)
	if GameSettings.arg("scenario") == "board":  # the notice board open (scripts/godot_check.py)
		open_board()
	if GameSettings.arg("scenario") == "board_image":  # a PNG from "Claude outputs" open on the board
		open_board()
		await get_tree().process_frame
		_board.show_picture("cushion-candidate-1.png", preload("res://tests/sample_png.gd").cushion())
	if GameSettings.arg("scenario") == "game_menu":  # Esc in the game (scripts/godot_check.py)
		_game_menu.show_entries(_vault_status())
		_game_menu_layer.visible = true
	if GameSettings.arg("scenario") == "talk":  # stand beside Tally and say hello (scripts/godot_check.py)
		_world.place_player(talk_spots()[0])
		start_talking()
		await send("Hello, Tally.")


## The edges of the view darken, as the browser's vignette: clear in the middle, 75% black at the rim.
func _vignette() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 1
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0.75)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.1, 0.5)
	var rect := TextureRect.new()
	rect.texture = tex
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(rect)
	return layer


# ---------- talking ----------

## The log and the talk line, bottom left, above the world.
func _talk_box() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 2
	# one row along the bottom, centred: the other's portrait, the dialogue, OWNER's portrait
	_dialog = HBoxContainer.new()
	_dialog.theme = game_theme()  # a CanvasLayer does not pass the main screen's theme down
	_dialog.anchor_left = 0.5
	_dialog.anchor_right = 0.5
	_dialog.anchor_top = 1.0
	_dialog.anchor_bottom = 1.0
	_dialog.offset_left = -DIALOG_HALF_WIDTH
	_dialog.offset_right = DIALOG_HALF_WIDTH
	_dialog.offset_top = -DIALOG_HEIGHT[false] - 8
	_dialog.offset_bottom = -8
	_dialog.alignment = BoxContainer.ALIGNMENT_CENTER
	_dialog.add_theme_constant_override("separation", 8)
	_dialog.visible = false
	layer.add_child(_dialog)
	_left = PortraitCard.new()
	_dialog.add_child(_left)
	var panel := PanelContainer.new()
	panel.theme = _dialog.theme
	panel.custom_minimum_size = Vector2(460, 0)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()  # an obsidian slab with a dark rim (the browser's skin, simplified)
	style.bg_color = Color(0.02, 0.015, 0.035, 0.86)
	style.border_color = Color("#2a2038")
	style.set_border_width_all(2)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	_dialog.add_child(panel)
	_right = PortraitCard.new()
	_dialog.add_child(_right)
	var box := VBoxContainer.new()
	panel.add_child(box)
	# the frame's top row: what the keys do, and a way out you can see
	var top := HBoxContainer.new()
	box.add_child(top)
	_hint = Label.new()
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.add_theme_color_override("font_color", Color("#8a8098"))
	top.add_child(_hint)
	var close := Button.new()
	_close_btn = close
	close.text = "Close"
	close.tooltip_text = "Close the dialogue (Esc while talking)"
	close.focus_mode = Control.FOCUS_NONE  # a click must not take the focus from the talk line
	close.pressed.connect(close_dialog)
	top.add_child(close)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.selection_enabled = true  # select with the mouse, copy with Cmd+C
	_log.context_menu_enabled = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for kind in ["normal", "bold", "italics", "bold_italics"]:  # Alagard has one face: colour marks the rest
		_log.add_theme_font_override(kind + "_font", panel.theme.default_font)
		_log.add_theme_font_size_override(kind + "_font_size", 16)
	_log.add_theme_color_override("default_color", Color("#d8cfc0"))
	_grip = Control.new()  # first in the box, so it sits along the strip's top edge
	_grip.custom_minimum_size = Vector2(0, 5)
	_grip.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	_grip.tooltip_text = "Drag to make the log taller or shorter"
	_grip.gui_input.connect(_on_grip_input)
	_grip.draw.connect(func(): _grip.draw_line(Vector2(_grip.size.x * 0.5 - 16, 2), Vector2(_grip.size.x * 0.5 + 16, 2), Color("#5a4a70"), 1.0))
	box.add_child(_grip)
	box.move_child(_grip, 0)
	var row := HBoxContainer.new()  # the log, with the strip's scroll buttons beside it
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(row)
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_log)
	_arrows = VBoxContainer.new()
	_arrows.add_theme_constant_override("separation", 2)
	for up in [true, false]:
		_arrows.add_child(_scroll_button(up))
	row.add_child(_arrows)
	_line = TextEdit.new()
	_line.placeholder_text = "Say something to Tally"
	_line.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_line.gui_input.connect(_on_line_input)
	_line.text_changed.connect(_fit_line)
	var field := StyleBoxFlat.new()
	field.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	field.border_color = Color("#5a4a70")
	field.set_border_width_all(1)
	field.set_content_margin_all(4)
	_line.add_theme_stylebox_override("normal", field)
	_line.add_theme_stylebox_override("focus", field)
	_line.add_theme_stylebox_override("read_only", field)
	_line.visible = false
	box.add_child(_line)
	get_viewport().size_changed.connect(_fit_talk_font)
	_fit_talk_font.call_deferred()
	_show_hint()
	return layer


## Alagard is drawn on a 16 px grid, so it is crisp only where one of its pixels is a whole number of
## screen pixels. The world is drawn at 960x540 and scaled up by a whole number (`scale`), and text is
## drawn at screen resolution, so a size is crisp when size * scale is a multiple of 16. Of those, the
## talk box takes the one nearest 12 px (three quarters of the old 16), the smaller on a tie: 8 at 2x
## (Alagard's own 16 screen pixels), 12 at 4x, 8 at 6x. At 1x, 3x and 5x only 16 is crisp, so it stays.
static func talk_font_size(scale: int) -> int:
	var best := 16
	for size in range(16, 7, -1):
		if (size * maxi(scale, 1)) % 16 == 0 and absi(size - 12) <= absi(best - 12):
			best = size
	return best


## The window's whole-number scale over the 960x540 drawing (project.godot: integer stretch).
func _window_scale() -> int:
	var base := Vector2i(int(ProjectSettings.get_setting("display/window/size/viewport_width", 960)),
			int(ProjectSettings.get_setting("display/window/size/viewport_height", 540)))
	var win := get_window().size
	return maxi(1, mini(win.x / base.x, win.y / base.y))


func _fit_talk_font() -> void:
	var size := talk_font_size(_window_scale())
	for kind in ["normal", "bold", "italics", "bold_italics"]:
		_log.add_theme_font_size_override(kind + "_font_size", size)
	_line.add_theme_font_size_override("font_size", size)
	_hint.add_theme_font_size_override("font_size", size)
	_fit_line()


## The talk line grows with what is typed, one line up to TALK_LINES_MAX, then scrolls.
func _fit_line() -> void:
	var lines := clampi(_line.get_total_visible_line_count(), 1, TALK_LINES_MAX)
	_line.custom_minimum_size.y = lines * _line.get_line_height() + 10  # + the field's margins and rim


## Enter sends, Shift+Enter starts a new line; Esc does what it does anywhere else.
func _on_line_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_line.accept_event()
		_unhandled_input(event)
		return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		_line.accept_event()
		if event.shift_pressed:
			_line.insert_text_at_caret("\n")
		else:
			send(_line.text)


func _show_hint() -> void:
	if _hint:
		_hint.text = "Esc: close · Enter: send · Shift+Enter: new line" if _talking else ""


## The dialogue's Close button: while talking, what Esc does (step away); a look or an inspect,
## which Esc never closed, simply goes.
func close_dialog() -> void:
	if _talking:
		stop_talking()
	_set_box(false)  # one press closes the box straight to the log strip (Tally and OWNER, 9 Dec)


## The larger talk box (E, or the menu), as the browser's: taller, the same width.
func set_tall(on: bool) -> void:
	_tall = on
	if _full:
		_dialog.offset_top = -DIALOG_HEIGHT[on] - 8


## The talk box's two sizes (OWNER, 9 Dec, like Baldur's Gate II): open, with the portraits, the hint
## and Close, for a conversation (or a look, for a moment); otherwise a small strip along the bottom
## showing the last few lines of the log, which stays up so nothing said is missed.
func _set_box(full: bool) -> void:
	_full = full
	_dialog.visible = true
	var changed := full != _full or not _dialog.visible
	_full = full
	_dialog.visible = true
	_dialog.offset_top = -(DIALOG_HEIGHT[_tall] if full else strip_height()) - 8
	_left.visible = full
	_right.visible = full
	_hint.visible = full
	_close_btn.visible = full
	_grip.visible = not full
	_arrows.visible = not full
	if changed:  # a new size shows the latest lines; otherwise the reader's place in the log is kept
		_log.scroll_to_line.call_deferred(maxi(0, _log.get_line_count() - 1))


## The log strip's height: the one dragged to, kept within LOG_HEIGHTS.
func strip_height() -> int:
	return clampi(GameSettings.log_height, LOG_HEIGHTS.x, LOG_HEIGHTS.y)


## The strip's top edge: drag up for a taller log, down for a shorter one; let go to remember it.
func _on_grip_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_drag_h = float(strip_height())
		else:
			if _drag_h >= 0.0:
				GameSettings.set_log_height(roundi(_drag_h))
			_drag_h = -1.0
		_grip.accept_event()
	elif event is InputEventMouseMotion and _drag_h >= 0.0:
		_drag_h = clampf(_drag_h - event.relative.y, LOG_HEIGHTS.x, LOG_HEIGHTS.y)
		_dialog.offset_top = -_drag_h - 8
		_grip.accept_event()


## One of the strip's scroll buttons (BG2's arrows by the log): a small drawn triangle, three lines a click.
func _scroll_button(up: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(14, 14)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "Scroll the log up" if up else "Scroll the log down"
	b.draw.connect(func():
		var c := b.size * 0.5
		var pts := PackedVector2Array([c + Vector2(-4, 2), c + Vector2(4, 2), c + Vector2(0, -3)]) if up \
				else PackedVector2Array([c + Vector2(-4, -2), c + Vector2(4, -2), c + Vector2(0, 3)])
		b.draw_colored_polygon(pts, Color("#b0a4c0")))
	b.pressed.connect(func(): scroll_log(-3 if up else 3))
	return b


## Scroll the log by whole lines (the strip's arrows; the mouse wheel scrolls it too).
func scroll_log(lines: int) -> void:
	var bar := _log.get_v_scroll_bar()
	var line_px := float(_log.get_theme_font_size("normal_font_size")) * 1.25
	bar.value = clampf(bar.value + lines * line_px, 0.0, bar.max_value)


## One line in the log (BBCode).
func say(line: String) -> void:
	if _mid_line:  # a game line during Tally's reply starts on its own line ("…behind you.Tally falls in", 9 Dec)
		_log.append_text("\n")
		_mid_line = false
	_log.append_text(line + "\n")
	if _dialog and not _dialog.visible:
		_set_box(false)  # outside a conversation a line just joins the log strip


## Bring the dialogue up with `who` on the left: "tally", {name, sprite} for a thing, or null to keep
## the left card as it is (hidden if nothing was there).
func _show_dialog(who) -> void:
	if who is String and who == "tally":
		_left.show_person(_tally_card.get("name", "Tally"), _tally_card.get("colour", Color("#5fe0d0")),
				_tally_card.get("image"), _tally_card.get("clips", {}))
		_left.set_mouths(_tally_card.get("mouths", {}))
		_left.set_blink(_tally_card.get("blink"), _tally_card.get("blink_half"), _tally_card.get("pace", {}))
		_left.modulate.a = 1.0
	elif who is String and who == "cat" and _cat_card.get("image"):
		_left.show_person(_res.cat_name.capitalize() if _res else "Vellum", _cat_card["colour"], _cat_card["image"])
		_left.set_blink(_cat_card.get("blink"), _cat_card.get("blink_half"), _cat_card.get("pace", {}))
		_left.set_sound(_cat_card.get("sound"))
		_left.set_eyes_closed(_res != null and _res.cat.get("sleeping", false))  # asleep: eyes shut, no blinking
		_left.modulate.a = 1.0
	elif who is Dictionary:
		_left.show_thing(who.get("name", ""), who.get("sprite"))
		_left.modulate.a = 1.0
	elif (who == null or (who is String and who == "cat")) and not _full:
		_left.modulate.a = 0.0  # nobody there: keep the place, so the dialogue does not shift
	_set_box(true)
	_hide_at = Time.get_ticks_msec() / 1000.0 + SHOW_FOR


func _fill(text: String) -> String:
	var names: Dictionary = _world.world.get("names", {}) if _world else {}
	return text.replace("OWNER", str(names.get("owner", "OWNER")))


func start_talking() -> void:
	if _world == null:
		return
	var p: Dictionary = _world.player
	var t: Dictionary = _world.tally
	var t_level := int(t.get("level", 0))
	if t_level != int(p.get("level", 0)) or maxi(absi(p["x"] - t["x"]), absi(p["y"] - t["y"])) > TALK_RANGE:
		var room: Dictionary = _world.room_on(t["x"], t["y"], t_level)
		var up := " (%s)" % Floors.apart_word(int(p.get("level", 0)), t_level) if t_level != int(p.get("level", 0)) else ""
		say("Tally is in %s%s. Walk up to Tally first." % [room.get("name", Floors.name_of(_world.full, t_level)), up])
		return
	if not _talking or _interact_with != "":
		say("[color=#a89a78]Tally looks up from the ledger.[/color]")
	_interact_with = ""
	_line.placeholder_text = "Say something to Tally"
	_talking = true
	_show_dialog("tally")
	_right.set_state("speaking")
	_line.visible = true
	_line.grab_focus()
	_show_hint()


## Free cells within talking range of Tally, nearest first (main.js talkSpots).
func talk_spots() -> Array:
	var t := Vector2i(_world.tally["x"], _world.tally["y"])
	var spots := []
	if int(_world.tally.get("level", 0)) != _world.shown:
		return spots
	for dy in range(-TALK_RANGE, TALK_RANGE + 1):
		for dx in range(-TALK_RANGE, TALK_RANGE + 1):
			var c := t + Vector2i(dx, dy)
			if c != t and Walking.walkable(_world.world, c.x, c.y):
				spots.append(c)
	spots.sort_custom(func(a, b): return (a - t).length_squared() < (b - t).length_squared() or ((a - t).length_squared() == (b - t).length_squared() and (a.y < b.y or (a.y == b.y and a.x < b.x))))
	return spots


## Interact (the right-click menu): the talk box becomes the word parser for that thing; what you
## type there goes to the scripted parser (vellum.py), never to Tally or a model. Vellum only, for now.
func start_interact(what: String) -> void:
	if what == "ghost":
		_start_ghost_talk()
		return
	if _world == null or _res == null or what != "cat":
		return
	var n: String = _res.cat_name
	_interact_with = what
	_talking = true
	_show_dialog("cat")
	say("[color=#a89a78]%s[/color]" % _escape("What do you want to do with %s?" % n))
	_right.set_state("idle")
	_line.placeholder_text = "What do you want to do with %s? (feed, pet, play, call, look, talk…)" % n
	_line.visible = true
	_line.grab_focus()
	_show_hint()


## Interact with the ghost: the talk box goes to the ghost's own parser (ghost/ghost_bench.gd, all in
## the game: no server, no model). It is scripted and says so (Tally's request, 11 Dec).
func _start_ghost_talk() -> void:
	if _world == null or _world.ghost.is_empty():
		return
	_interact_with = "ghost"
	_talking = true
	_show_dialog({"name": "The ghost", "sprite": null})
	say("[color=#a89a78]%s[/color]" % _escape("The ghost turns its pale face to you. (A scripted figure: it answers from its script, not a mind.)"))
	_right.set_state("idle")
	_line.placeholder_text = "Say something to the ghost (hello, any work?, what have you heard about me?…)"
	_line.visible = true
	_line.grab_focus()
	_show_hint()


## A line to the ghost: within talking range it answers as its current persona.
func _talk_ghost(text: String) -> void:
	say("[color=#b08a3a]>[/color] %s" % _escape(text))
	var g: Dictionary = _world.ghost
	var far: bool = int(g.get("level", 0)) != _world.shown or maxi(absi(_world.player["x"] - int(g["x"])), absi(_world.player["y"] - int(g["y"]))) > TALK_RANGE
	if far:
		say(_escape("The ghost is too far away to hear you. Walk closer."))
		return
	if bench().model != null and bench().would_ask_model(text) and bench().model.available():
		_ghost_thinking(text)
		return
	_ghost_answered(bench().say(text))


## The ghost's answer, said in the talk box.
func _ghost_answered(r: Dictionary) -> void:
	if _ghost_thread != null:  # its last act was to send this; joining is immediate
		_ghost_thread.wait_to_finish()
		_ghost_thread = null
	_line.editable = true
	say(_escape(str(r.get("reply", "..."))))
	_world.ghost["persona"] = bench().persona
	if _talking:
		_line.grab_focus()


## With a model tier running, a line may take a second or two to understand (ADR 0001's cascade): the
## ghost works it out on a thread, the game keeps running, and the line waits until it answers.
func _ghost_thinking(text: String) -> void:
	if _ghost_thread != null:
		return  # one line at a time
	_line.editable = false
	say("[color=#7a8a9a][i]%s[/i][/color]" % _escape("(the ghost tilts its head…)"))
	_ghost_thread = Thread.new()
	_ghost_thread.start(func():
		var r: Dictionary = bench().say(text)
		call_deferred("_ghost_answered", r))


## Whether a menu choice would walk the owner away (or up from a seat): refused while talking.
func moves_you(action: String, cell: Vector2i) -> bool:
	if action in ["walk", "board", "bell", "get_up"] or action.begins_with("rest:"):
		return true
	return action == "talk" and maxi(absi(_world.player["x"] - cell.x), absi(_world.player["y"] - cell.y)) > TALK_RANGE


## A try to walk off mid-conversation: say how to end it instead (at most every few seconds).
func _held_in_talk() -> void:
	var now := Time.get_ticks_msec()
	if now - _held_said < 4000:
		return
	_held_said = now
	var who: String = (_res.cat_name.capitalize() if _res else "Vellum") if _interact_with == "cat" else ("the ghost" if _interact_with == "ghost" else "Tally")
	say("[color=#a89a78]You are talking with %s. Esc or Close ends the conversation; then you can walk.[/color]" % who)


func stop_talking() -> void:
	_talking = false
	_interact_with = ""
	_right.set_state("idle")
	_hide_at = Time.get_ticks_msec() / 1000.0 + 3.0  # the last words stay up a moment
	_line.visible = false
	_line.release_focus()
	_show_hint()


## Send a line to Tally and show the reply as it streams in.
func send(text: String) -> void:
	text = text.strip_edges()
	if text == "" or _busy:
		return
	if _interact_with == "cat":
		_line.clear()
		await _parse_cat(text)
		return
	if _interact_with == "ghost":
		_line.clear()
		_talk_ghost(text)
		return
	_line.clear()
	_busy = true
	_last_said = text
	_last_reply = ""
	_line.editable = false
	say("[color=#b08a3a]You:[/color] %s" % _escape(text))
	_right.speak(text)  # OWNER's portrait says it, if it has mouth shapes
	_log.append_text("[color=#3ff5df]Tally:[/color] ")
	_mid_line = true
	_reply_from = -1
	_left.set_state("thinking")
	_save_cat()  # so Tally's tools (tend_cat) see where everyone is now
	var extra := {"tally": {"x": _world.tally["x"], "y": _world.tally["y"], "level": int(_world.tally.get("level", 0))}}
	if _res:
		extra["cat"] = _res.snapshot()
	await Backend.talk(text, _where(), extra, _on_talk_event)
	if _mid_line:
		_log.append_text("\n")
	_mid_line = false
	_left.hush(1.0)  # the words are all there: the mouth catches up within a second
	_left.set_state("idle")
	_check_ledger(true)  # Tally may have set something on the desk
	_busy = false
	_line.editable = true
	if _talking:
		_line.grab_focus()


func _on_talk_event(ev: Dictionary) -> void:
	match str(ev.get("type", "")):
		"delta":
			_left.set_state("speaking")
			_left.speak_more(str(ev.get("text", "")))  # Tally's mouth follows the words as they come
			_last_reply += str(ev.get("text", ""))
			_log.append_text(_escape(str(ev.get("text", ""))))
			_mid_line = not str(ev.get("text", "")).ends_with("\n")
		"intent":  # Tally said where they will be: go, stay, follow…
			if _world_loading:  # Tally changed the room in the same reply: act on the new one
				_held_intent = ev
			elif _mind:
				_mind.apply_intent(ev, Time.get_ticks_msec())
		"action":
			_log.append_text("\n[color=#a89a78]%s[/color]\n" % _escape(str(ev.get("text", ""))))
			_mid_line = false
		"close":  # Tally took their leave (end_conversation): the talk closes and both may move again
			_log.append_text("\n[color=#a89a78]Tally takes their leave.[/color]")
			_mid_line = true
			if _talking and _interact_with == "":
				stop_talking()
			if _mind:
				_mind.talking = false  # before the intent that follows, so Tally sets off at once
		"error":
			_log.append_text("\n[color=#ff6a6a]%s[/color]" % _escape(str(ev.get("text", ""))))
		"parser":
			_log.append_text(_escape(str(ev.get("reply", ev.get("text", "")))))
		"cat":  # Tally tended the cat: the server decided how it took it; play that out
			for c in ev.get("events", []):
				if c is Dictionary and str(c.get("text", "")) != "":
					_log.append_text("\n[color=#a89a78]%s[/color]\n" % _escape(str(c["text"]).replace("You need", "Tally needs")))
				if _res and c is Dictionary:
					_res.apply(c, "tally", Time.get_ticks_msec(), Time.get_unix_time_from_system() * 1000.0)
			_save_cat()
		"world":  # Tally changed the room, or a piece's art (use_art): draw it again
			_world_loading = true
			await _reload_world()
			_world_loading = false
			if _held_intent != null and _mind:  # a settle or go from the same reply, on the room as it is now
				_mind.apply_intent(_held_intent, Time.get_ticks_msec())
			_held_intent = null


## Where everyone is, for Tally (the browser's game-state line, shortened for now).
func _where() -> String:
	var p: Dictionary = _world.player
	var t: Dictionary = _world.tally
	var p_level := int(p.get("level", 0))
	var t_level := int(t.get("level", 0))
	var room: Dictionary = _world.room_on(p["x"], p["y"], p_level)
	var t_room: Dictionary = _world.room_on(t["x"], t["y"], t_level)
	var desk: Array = _world.full.get("tally", [])
	var at_desk: bool = t_level == int(_world.full.get("level", 0)) and desk.size() == 2 and t["x"] == desk[0] and t["y"] == desk[1]
	var you := "at your desk in the Hearth" if at_desk else "in %s" % t_room.get("name", "the vault")
	var posed := Poses.pose_text(_world.floors.get(t_level, _world.world), t)
	if posed != "":
		you = "%s, at your desk" % posed if at_desk else posed
	var owner_posed := Poses.pose_text(_world.floors.get(p_level, _world.world), p)
	var line := "OWNER is in the new Godot client (being built; see your context). OWNER is %s %s, %s. You are %s, %s." % [
		owner_posed if owner_posed != "" else "standing in %s" % room.get("name", "the vault"), tile_text(p, Floors.name_of(_world.full, p_level)),
		apart_text(p, t), you, tile_text(t, Floors.name_of(_world.full, t_level))]
	if _mind:  # what Tally is doing and why (main.js promiseText)
		line += " You are %s%s." % [_mind.doing_text(), " (why: %s)" % _mind.doing["why"] if str(_mind.doing["why"]) != "" else ""]
	if _res:
		line += _res.cat_text(Vector2i(t["x"], t["y"]), Time.get_unix_time_from_system() * 1000.0, t_level)
		var b: String = _res.brass_text()
		if b != "":
			line += " " + b
		var i: String = _res.imp_text()
		if i != "":
			line += " " + i
	return _fill(line)


## A figure's exact tile and level for Tally's line: "at (29,11), level 0 (the ground floor)",
## "at (3,4), level -1 (The Cellar)" when the floor's name is given.
static func tile_text(e: Dictionary, floor_name: String = "") -> String:
	var n := int(e.get("level", 0))
	var named := " (the ground floor)" if n == 0 else (" (%s)" % floor_name if floor_name != "" else "")
	return "at (%d,%d), level %d%s" % [e["x"], e["y"], n, named]


## How far apart two figures are, in 8-way steps, as Tally reads it; on another floor, which way.
static func apart_text(a: Dictionary, b: Dictionary) -> String:
	if int(a.get("level", 0)) != int(b.get("level", 0)):
		return "%s from you" % Floors.apart_word(int(b.get("level", 0)), int(a.get("level", 0)))
	var d: int = maxi(absi(int(a["x"]) - int(b["x"])), absi(int(a["y"]) - int(b["y"])))
	return "next to you" if d <= 1 else "%d steps from you" % d


static func _escape(text: String) -> String:
	return text.replace("[", "[lb]")


# ---------- Tally's own life ----------

func _start_mind(w: Dictionary) -> void:
	_mind = TallyMind.new(w, _world.tally, _world.player)
	_mind.on_log = func(t: String): say("[color=#a89a78]%s[/color]" % _escape(t))
	var now := Time.get_ticks_msec()
	if w.get("tally_saved") is Dictionary:
		_mind.restore(w["tally_saved"], now, Time.get_unix_time_from_system())
	else:
		_mind.set_doing("round", "" if _mind.ticks_on() else TallyMind.DEFAULT_ROUND, now)
	_mind.arrived_at = now
	_last_input = now
	_check_every = float(w.get("status", {}).get("tick_minutes", 0)) * 60.0
	_check_acc = _check_every - 60.0  # a first choice of their own soon after the owner arrives


## Tally's steps, their saved place and their check-ins. Nothing runs in test runs.
## Test runs keep Tally and the residents still, except the bench, which runs everything as in the game.
func _live() -> bool:
	return not GameSettings.testing or GameSettings.flag("bench")


func _tally_life(delta: float) -> void:
	if _mind == null or not _live():
		return
	var now := Time.get_ticks_msec()
	_mind.busy = _busy
	_mind.talking = _talking and _interact_with == ""
	if _res:
		_res.cat_held = _talking and _interact_with == "cat"
	_step_acc += delta * 1000.0
	while _step_acc >= TallyMind.STEP_MS:
		_step_acc -= TallyMind.STEP_MS
		_mind.tick(now)
	_save_acc += delta
	if _save_acc >= SAVE_EVERY:
		_save_acc = 0.0
		_save_tally()
	if _check_every > 0:
		if not _mind.arrival_due.is_empty() and not _checking:
			_arrival_check_in()
		_check_acc += delta
		if _check_acc >= _check_every:
			_check_acc = 0.0
			_check_in()


func _save_tally() -> void:
	var snap: Dictionary = _mind.snapshot(Time.get_ticks_msec(), Time.get_unix_time_from_system())
	var key := JSON.stringify(snap)
	if key == _last_saved:
		return
	_last_saved = key
	var res := await Backend.request("POST", "/api/tally", snap)
	if res["status"] != 200:
		_last_saved = ""  # try again next time


## Tally reached a place they chose: they look around and decide again (go on, settle, tend the cat,
## place or clear a piece, or stop), at most ARRIVAL_CHAIN times in a row; then the normal timer.
func _arrival_check_in() -> void:
	var now := Time.get_ticks_msec()
	if _arrival_chain >= ARRIVAL_CHAIN or _busy or _talking or now - _last_input > IDLE_STOP_MS:
		_mind.arrival_due = {}
		_arrival_chain = 0
		return
	_checking = true
	_arrival_chain += 1
	var req: Dictionary = _mind.arrival_request(now, _last_said, _last_reply, _res.snapshot() if _res else null, _arrival_chain, ARRIVAL_CHAIN)
	_mind.arrival_due = {}
	var res := await Backend.request("POST", "/api/tick", req)
	_checking = false
	if res["status"] != 200 or not (res["body"] is Dictionary) or _busy or _talking:
		_arrival_chain = 0
		return
	var body: Dictionary = res["body"]
	_mind.apply_tick(body, Time.get_ticks_msec())
	await _after_check_in(body)
	if body.get("stop", false) or body.get("go", "stay") == "stay":
		_arrival_chain = 0  # the walk ends here; the normal timer takes over


## Ask Tally (a small model, on the server) where they want to be.
func _check_in() -> void:
	var now := Time.get_ticks_msec()
	if _checking or not _mind.may_check_in(now) or now - _last_input > IDLE_STOP_MS:
		return
	_arrival_chain = 0  # a timed check-in starts afresh
	_checking = true
	var res := await Backend.request("POST", "/api/tick", _mind.tick_request(now, _last_said, _last_reply, _res.snapshot() if _res else null))
	_checking = false
	if res["status"] == 200 and res["body"] is Dictionary and not _busy and not _talking:
		_mind.apply_tick(res["body"], Time.get_ticks_msec())
		await _after_check_in(res["body"])


## What a check-in did besides moving (tick.py): a piece placed or cleared, a painting made or hung,
## said in the log; and the world fetched again when it changed (a new piece, a painting on a wall).
func _after_check_in(body: Dictionary) -> void:
	for pair in [["furnished", "Tally rearranges: "], ["painted", "Tally paints: "], ["hung", "Tally hangs a painting: "]]:
		if str(body.get(pair[0], "")) != "":
			say("[color=#a89a78]%s[/color]" % _escape(pair[1] + str(body[pair[0]])))
	if body.get("world", false):
		await _reload_world()


# ---------- the right-click menu ----------

func open_menu(cell: Vector2i, at: Vector2) -> void:
	var m := Menu.options(_world, cell)
	if m.is_empty():
		return
	if _ctx == null:
		var layer := CanvasLayer.new()
		layer.layer = 4
		add_child(layer)
		_ctx = PanelContainer.new()
		_ctx.theme = game_theme()
		var style := StyleBoxFlat.new()  # the talk box's slab
		style.bg_color = Color(0.02, 0.015, 0.035, 0.94)
		style.border_color = Color("#5a4a70")
		style.set_border_width_all(2)
		style.set_content_margin_all(6)
		_ctx.add_theme_stylebox_override("panel", style)
		layer.add_child(_ctx)
	for c in _ctx.get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	_ctx.add_child(box)
	var head := Label.new()
	head.text = m["head"]
	head.add_theme_color_override("font_color", Color("#f0b43a"))
	box.add_child(head)
	_ctx_opts = m["opts"]
	for i in _ctx_opts.size():
		var b := Button.new()
		b.text = _ctx_opts[i][0]
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_color_override("font_color", Color("#d8cfc0"))
		b.add_theme_color_override("font_hover_color", Color("#3ff5df"))
		b.pressed.connect(func(): _ctx.visible = false; _on_menu(i))
		box.add_child(b)
	_ctx.reset_size()
	var view := get_viewport().get_visible_rect().size
	_ctx.position = Vector2(minf(at.x, view.x - _ctx.get_combined_minimum_size().x - 4), minf(at.y, view.y - _ctx.get_combined_minimum_size().y - 4))
	_ctx.visible = true


## Pick option i of a menu (a scenario's right-click, as a player's would be).
func _on_menu_opts(opts: Array, i: int) -> void:
	_ctx_opts = opts
	_on_menu(i)


func _on_menu(i: int) -> void:
	var o: Array = _ctx_opts[i]
	var cell: Vector2i = o[2]
	if str(o[1]).begins_with("cat:"):
		_tend_cat(str(o[1]).substr(4))
		return
	if str(o[1]).begins_with("interact:"):
		start_interact(str(o[1]).substr(9))
		return
	if _talking and moves_you(str(o[1]), cell):
		_held_in_talk()
		return
	match o[1]:
		"talk":
			if maxi(absi(_world.player["x"] - cell.x), absi(_world.player["y"] - cell.y)) <= TALK_RANGE:
				start_talking()
			elif _world.walk_to(cell):
				_talk_on_arrival = true
			else:
				say("You can't find a way there.")
		"board":
			_talk_on_arrival = false
			if maxi(absi(_world.player["x"] - cell.x), absi(_world.player["y"] - cell.y)) <= 1:
				say("[color=#a89a78]You look over the notice board.[/color]")
				open_board()
			elif _world.walk_to(cell):
				_board_on_arrival = true
			else:
				say("You can't find a way there.")
		"bell":
			_talk_on_arrival = false
			_board_on_arrival = false
			_go_ring(cell)
		"walk":
			_talk_on_arrival = false
			_board_on_arrival = false
			_bell_on_arrival = false
			if not _world.walk_to(cell):
				say("You can't find a way there.")
		"get_up":
			_world.get_up()
		"rest:sit", "rest:lie", "rest:walk":
			_talk_on_arrival = false
			_board_on_arrival = false
			if _talking:
				stop_talking()
			var why: String = _world.rest_at(cell, str(o[1]).trim_prefix("rest:"))
			if why != "":
				say(why)
		"painting":
			open_painting(cell)
		"inspect":
			if not _world.painting_at(cell).is_empty():
				open_painting(cell)
				return
			var id: String = _world.id_at(cell.x, cell.y)
			_show_dialog({"name": str(_world.world.get("tiles", {}).get(id, {}).get("name", id)), "sprite": _world.sprite_for(id)[0]})
			say(_escape(Menu.describe(_world, cell)))
		"look_cat":
			say(_escape("%s is %s%s." % [_res.cat_name.capitalize(), _res.doing_word(), (", " + _res.where_word()) if _res.where_word() != "" else ""]))
		"look_imp":
			say(_escape(_res.look_at_imp()))
		"ghost_panel":
			open_reputation_panel()
		"look_ghost":
			say(_escape("A pale, see-through figure hangs over the rubble, its hem trailing off into wisps. Today it thinks it is %s. (The ghost test bench: a scripted figure, not a mind. Backtick opens its console.)" % bench().persona_name()))
		"look_brass":
			say(_escape("Brass, the Artificer: a stocky clockmaker in a leather apron, goggles pushed up. " + _res.brass_text()))
		"look_tally":
			_show_dialog("tally")
			say(_escape(_fill("Tally: the vault's archivist, in a plain dark coat, ink on their fingers, the ledger under one arm. Tally is %s." % (_mind.doing_text() if _mind else "here"))))
		"look_room":
			say(_escape(Menu.look_around(_world, cell)))


# ---------- portraits ----------

## Who is who in the dialogue: Tally's picture and clips, and OWNER's (from the server if uploaded).
func _setup_cards(w: Dictionary) -> void:
	var web := Backend.repo_root().path_join("art")
	var creatures: Dictionary = w.get("creatures", {})
	var names: Dictionary = w.get("names", {})
	var t: Dictionary = creatures.get("tally", {})
	var tp: Dictionary = t.get("portrait", {}) if t.get("portrait") is Dictionary else {}
	var clips := {}
	var videos: Dictionary = tp.get("videos", {}) if tp.get("videos") is Dictionary else {}
	for state in videos:
		# Godot plays no MP4: each clip is a sprite sheet in godot/portraits/ (scripts/convert_portraits.py)
		var list := []
		for v in videos[state]:
			var stem: String = str(v).get_file().get_basename()
			var clip := PortraitCard.load_clip(ProjectSettings.globalize_path("res://portraits/%s.jpg" % stem),
					ProjectSettings.globalize_path("res://portraits/%s.json" % stem))
			if not clip.is_empty():
				list.append(clip)
		clips[state] = list
	var t_iso: Dictionary = t.get("iso", {}) if t.get("iso") is Dictionary else {}
	var own := _character_portrait(web, str(t_iso.get("character", "")))  # Tally's pixel portrait (8 Dec)
	_tally_card = {"name": str(t.get("name", names.get("companion", "Tally"))), "colour": Color(str(tp.get("frame", "#5fe0d0"))),
			"image": _image(web, str(tp.get("image", ""))) if str(tp.get("image", "")) != "" else own.get("image"),
			"clips": clips, "mouths": own.get("mouths", {}), "blink": own.get("blink"), "blink_half": own.get("blink_half"),
			"pace": own.get("pace", {})}
	var c: Dictionary = creatures.get("cat", {})  # Vellum's card, for interacting with it (Tally's design, 9 Dec)
	var cp: Dictionary = c.get("portrait", {}) if c.get("portrait") is Dictionary else {}
	var c_iso: Dictionary = c.get("iso", {}) if c.get("iso") is Dictionary else {}
	_cat_card = _character_portrait(web, str(c_iso.get("character", "")))
	if str(cp.get("image", "")) != "":  # a portrait.image of its own wins, as for Tally
		_cat_card = {"image": _image(web, str(cp["image"]))}
	_cat_card["colour"] = Color(str(cp.get("frame", "#c08a40")))
	var pl: Dictionary = creatures.get("player", {})
	var pp: Dictionary = pl.get("portrait", {}) if pl.get("portrait") is Dictionary else {}
	_right.show_person(str(pl.get("name", names.get("owner", "You"))), Color(str(pp.get("frame", "#d9b060"))))
	var mine := str(pp.get("image", ""))
	if mine.begins_with("portrait/"):  # uploaded: the server serves it
		var img := PortraitCard.image_from_bytes(await Backend.get_bytes("/" + mine))
		if img:
			_right.set_image(img)
	elif mine != "":
		var img := _image(web, mine)
		if img:
			_right.set_image(img)
	else:  # no portrait of OWNER's own: the character's, and it talks (docs/tile-spec.md, "Characters")
		var iso: Dictionary = pl.get("iso", {}) if pl.get("iso") is Dictionary else {}
		var mage := _character_portrait(web, str(iso.get("character", "")))
		if mage.get("image"):
			_right.set_image(mage["image"])
			_right.set_mouths(mage["mouths"])
			_right.set_blink(mage["blink"], mage["blink_half"], mage["pace"])
			_right.set_idles(mage["idles"])


## A character's portrait (characters/<name>/portrait.png), its mouth shapes and its closed eyes, as
## far as they are there: {image, mouths, blink}, or {} without a portrait.
func _character_portrait(web: String, character: String) -> Dictionary:
	var img := _image(web, "characters/%s/portrait.png" % character) if character != "" else null
	if img == null:
		return {}
	var dir := "characters/%s/" % character
	var pace = JSON.parse_string(FileAccess.get_file_as_string(web.path_join(dir + "portrait_blink.json"))) \
			if FileAccess.file_exists(web.path_join(dir + "portrait_blink.json")) else {}
	return {"image": img, "blink": _image(web, dir + "portrait_blink.png"), "blink_half": _image(web, dir + "portrait_blink_half.png"),
			"pace": pace if pace is Dictionary else {}, "sound": _image(web, dir + "portrait_mrrp.png"),
			"mouths": PortraitCard.load_mouths(web.path_join(dir + "portrait_mouths.png"), web.path_join(dir + "portrait_mouths.json")),
			"idles": PortraitCard.load_idles(web.path_join(dir + "portrait_idle.json"))}


static func _image(web: String, rel: String) -> Image:
	if rel == "" or not FileAccess.file_exists(web.path_join(rel)):
		return null
	return Image.load_from_file(web.path_join(rel))


# ---------- the game menu ----------

func _setup_game_menu() -> void:
	_game_menu_layer = CanvasLayer.new()
	_game_menu_layer.layer = 6
	_game_menu_layer.visible = false
	add_child(_game_menu_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_game_menu_layer.add_child(center)
	_game_menu = GameMenu.new()
	_game_menu.theme = game_theme()
	_game_menu.chosen.connect(_on_game_menu)
	center.add_child(_game_menu)


## Open the game menu (Esc, or the Menu button under the ledger flag).
func open_game_menu() -> void:
	if _game_menu_layer == null or _game_menu_layer.visible:
		return
	_game_menu.show_entries(_vault_status())
	_game_menu_layer.visible = true


func _close_game_menu() -> void:
	if not _quitting:
		_game_menu_layer.visible = false
		if _door_from != null:  # closed without an answer at the front door: stay
			_stay_inside()


## The owner stepped onto the front door from inside: ask before leaving (main.js atTheDoor).
func _at_the_door(from: Vector2i) -> void:
	if _quitting or _game_menu_layer == null:
		return
	_door_from = from
	_game_menu.ask_leave()
	_game_menu_layer.visible = true


func _stay_inside() -> void:
	var from: Vector2i = _door_from
	_door_from = null
	_world.step_back_from_door(from)


## The vault's status line in the menu (the browser's "THE VAULT").
func _vault_status() -> String:
	return "%s. %s" % [Backend.message.trim_suffix(".") if Backend.message != "" else "Connected", "Nothing waits in the ledger." if _waiting == 0 else "%d waiting in the ledger." % _waiting]


func _on_game_menu(action: String) -> void:
	match action:
		"close":
			_close_game_menu()
		"ledger":
			_close_game_menu()
			open_ledger()
		"character":
			_close_game_menu()
			open_character()
		"settings":
			_close_game_menu()
			open_settings()
		"testroom":
			_close_game_menu()
			open_testroom()
		"scale":
			_close_game_menu()
			open_scale_room()
		"board":
			_close_game_menu()
			open_board()
		"new":
			_close_game_menu()
			new_conversation()
		"tall":
			_close_game_menu()
			set_tall(not _tall)
		"debug":
			GameSettings.set_debug(not GameSettings.debug)
			if GameSettings.debug:
				say("[color=#a89a78]%s[/color]" % _escape("Debug mode on: performance numbers in the top right, and a line every 5 seconds in %s." % PerfReadout.log_path()))
			_game_menu.show_entries(_vault_status())
		"quit":
			request_quit(quit_game, "quit")
		"door_leave":  # _door_from stays set: "Keep playing" in the errands warning leaves the question open
			request_quit(quit_game.bind("door"), "door")
		"door_stay":
			_close_game_menu()
		"close_game":
			get_tree().quit()


## A fresh conversation: Tally's last turn writes a handoff, then a new one starts (main.js newConversation).
func new_conversation() -> void:
	say("[color=#a89a78]Tally finishes the page in the ledger before turning it…[/color]")
	var res := await Backend.request("POST", "/api/reset", {})
	if res["status"] != 200:
		var why = res["body"].get("error", res["status"]) if res["body"] is Dictionary else res["status"]
		say("[color=#ff6a6a]%s[/color]" % _escape("Tally could not turn the page: %s" % why))
		return
	if str(res["body"].get("said", "")) != "":
		say("[color=#f0b43a]Tally:[/color] %s" % _escape(str(res["body"]["said"])))
	say("[color=#a89a78]You turn to a fresh page in the ledger. Tally starts a new conversation.[/color]")


## Quit: Tally gets one last turn (an interaction-log line and a handoff), then the server stops and
## the game closes (main.js leaveVault).
func quit_game(cue: String = "quit") -> void:
	if _quitting:
		return
	_quitting = true
	if _mind:
		_save_tally()
	_game_menu.show_message("QUIT", "You put the vault away for now. Tally finishes the page in the ledger…")
	var res := await Backend.request("POST", "/api/quit", {"cue": cue})
	var body: Dictionary = res["body"] if res["body"] is Dictionary else {}
	if res["status"] != 200:
		_quitting = false
		_game_menu.show_message("QUIT", "The vault would not close: %s" % body.get("error", "status %s" % res["status"]), "Back", "close")
		return
	_game_menu.show_message("THE VAULT IS CLOSED", quit_text(body), "Close the game", "close_game")


## The window's close button, Cmd+Q (where macOS sends it as a close request): ask first, as Quit does.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_quit(func(): get_tree().quit())
	if what == NOTIFICATION_EXIT_TREE:
		_stop_ghost_model()


## Every way out comes here. With errands running on the server, "Errands are currently running!"
## asks first; otherwise `then` runs at once. If the server cannot be asked (not started, offline,
## no answer in 3 s), it never blocks quitting. `cue`: the conversation's close for Quit when done.
func request_quit(then: Callable, cue: String = "") -> void:
	if _quit_layer and _quit_layer.visible:
		return
	if _quitting:  # already on the way out (the closed screen, say): the window may just close
		then.call()
		return
	var running := await running_errands()
	if running.is_empty():
		then.call()
		return
	_quit_then = then
	_quit_cue = cue
	if _quit_layer == null:
		_quit_layer = CanvasLayer.new()
		_quit_layer.layer = 8  # above the game menu
		add_child(_quit_layer)
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		_quit_layer.add_child(center)
		_quit_dialog = QuitDialog.new()
		_quit_dialog.theme = game_theme()
		_quit_dialog.chosen.connect(_on_quit_choice)
		center.add_child(_quit_dialog)
	_quit_dialog.show_running(running)
	_quit_layer.visible = true


## The errands running on the server now ([{"id", "title"}]); empty when it cannot be asked.
func running_errands() -> Array:
	if Backend.state != "ready" or not Backend.offline.is_empty():
		return []
	var res := await Backend.request("GET", "/api/errands", null, 3.0)
	if res["status"] != 200 or not (res["body"] is Dictionary):
		return []
	return (res["body"].get("errands", []) as Array).filter(func(e): return e is Dictionary and e.get("status") == "running")


func _on_quit_choice(action: String) -> void:
	_quit_layer.visible = false
	match action:
		"now":
			_quit_then.call()
		"when_done":
			quit_when_done(_quit_cue)


## Quit when done: the server finishes the running errands (and, from the menu, Tally's last turn) on its
## own, starts no new one and then stops; the window closes now. If the server does not take it (an
## older one), closing the window stops it, as Quit now would.
func quit_when_done(cue: String) -> void:
	_quitting = true
	if _mind:
		_save_tally()
	await Backend.request("POST", "/api/quit_when_done", {"cue": cue} if cue != "" else {}, 5.0)
	Backend.detach()
	get_tree().quit()


## What the closed screen says, from /api/quit's answer.
static func quit_text(body: Dictionary) -> String:
	var said := "Tally: \u201c%s\u201d\n\n" % body["said"] if str(body.get("said", "")) != "" else ""
	var note := "There was no conversation to close." if not body.get("closed", false) \
		else "Tally left a handoff for next time." if body.get("handoff") \
		else "Tally could not finish a new handoff%s; the last one is kept." % (" (%s)" % body["error"] if str(body.get("error", "")) != "" else "")
	return "%s%s\n\nThe game has stopped." % [said, note]


# ---------- the ledger ----------

func _setup_ledger() -> void:
	var hud := CanvasLayer.new()
	hud.layer = 3
	add_child(hud)
	_ledger_flag = Button.new()
	_ledger_flag.theme = game_theme()
	_ledger_flag.anchor_left = 1.0
	_ledger_flag.anchor_right = 1.0
	_ledger_flag.offset_left = -150
	_ledger_flag.offset_right = -10
	_ledger_flag.offset_top = 10
	_ledger_flag.offset_bottom = 38
	_ledger_flag.pressed.connect(open_ledger)
	hud.add_child(_ledger_flag)
	# Under the ledger flag, same size: the notice board (as B) and the game menu (as Esc).
	_hud_button(hud, "Notice board", 46, open_board)
	_hud_button(hud, "Menu", 82, open_game_menu)
	var readout := PerfReadout.new()  # Debug mode: small performance numbers under the buttons
	readout.view = _world
	hud.add_child(readout)
	_ledger_layer = CanvasLayer.new()
	_ledger_layer.layer = 5
	_ledger_layer.visible = false
	add_child(_ledger_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ledger_layer.add_child(center)
	_ledger = Ledger.new()
	_ledger.theme = game_theme()
	_ledger.closed.connect(func(): _ledger_layer.visible = false)
	_ledger.logged.connect(func(t: String): say("[color=#a89a78]%s[/color]" % _escape(t)))
	_ledger.count_changed.connect(_set_waiting)
	center.add_child(_ledger)
	_set_waiting(0)
	_check_ledger(false)


func _hud_button(hud: CanvasLayer, text: String, top: int, action: Callable) -> Button:
	var b := Button.new()
	b.theme = game_theme()
	b.text = text
	b.anchor_left = 1.0
	b.anchor_right = 1.0
	b.offset_left = -150
	b.offset_right = -10
	b.offset_top = top
	b.offset_bottom = top + 28
	b.focus_mode = Control.FOCUS_NONE  # keys stay with the map
	b.pressed.connect(action)
	hud.add_child(b)
	return b


## Open the ledger over the map (P, or the flag at the top right).
func open_ledger() -> void:
	if _ledger_layer == null:
		return
	_ledger_layer.visible = true
	_ledger.refresh()


func _set_waiting(n: int) -> void:
	_waiting = n
	_ledger_flag.text = "Ledger (P)" if n == 0 else "Ledger: %d waiting" % n
	_ledger_flag.add_theme_color_override("font_color", Color("#f0b43a") if n > 0 else Color("#8a8098"))


## How much waits; after a reply, say so when Tally set something new on the desk.
func _check_ledger(after_reply: bool) -> void:
	var res := await Backend.request("GET", "/api/pending")
	if res["status"] != 200:
		return
	var n: int = res["body"].get("pending", []).size()
	if after_reply and n > _waiting:
		say("[color=#a89a78]Tally sets %s on the desk for you to look at (P opens the ledger).[/color]" % ("a page" if n - _waiting == 1 else "some pages"))
	_set_waiting(n)


# ---------- the character window ----------

func _setup_character() -> void:
	_character_layer = CanvasLayer.new()
	_character_layer.layer = 5
	_character_layer.visible = false
	add_child(_character_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_character_layer.add_child(center)
	_character = Character.new()
	_character.theme = game_theme()
	_character.closed.connect(func(): _character_layer.visible = false)
	_character.saved.connect(_character_saved)
	center.add_child(_character)


## Open the Character window (the game menu's "Character").
func open_character() -> void:
	if _character_layer == null:
		return
	_character_layer.visible = true
	await _character.open()


## Saved: every name in the game, and in what Tally is told, changes at once (the browser reloads the
## page); the portraits are set up again from a fresh /api/world.
func _character_saved(data: Dictionary) -> void:
	_character_layer.visible = false
	var res := await Backend.get_world()
	if res["status"] == 200 and res["body"] is Dictionary:
		_world.world["names"] = res["body"].get("names", _world.world.get("names", {}))
		_setup_cards(res["body"])
	say("[color=#a89a78]%s[/color]" % _escape("Saved: you are %s, your companion %s%s." % [data.get("owner", ""), data.get("companion", ""),
			", time zone %s" % data["timezone"] if str(data.get("timezone", "")) != "" else ""]))
# ---------- the settings window ----------

func _setup_settings() -> void:
	_settings_layer = CanvasLayer.new()
	_settings_layer.layer = 5
	_settings_layer.visible = false
	add_child(_settings_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings_layer.add_child(center)
	_settings = Settings.new()
	_settings.theme = game_theme()
	_settings.closed.connect(func(): _settings_layer.visible = false)
	_settings.open_character.connect(func():
		_settings_layer.visible = false
		_open_game_menu_action("character"))
	center.add_child(_settings)


## Open the Settings window (the game menu's "Settings").
func open_settings() -> void:
	if _settings_layer == null:
		return
	_settings_layer.visible = true
	await _settings.open()


## The Character window when it is in this client, else the browser's (from Settings' link).
func _open_game_menu_action(action: String) -> void:
	if has_method("open_" + action):
		call("open_" + action)
	else:
		say("[color=#8a8098]Your name, portrait and time zone: Character, in the browser game for now.[/color]")
# ---------- the test room ----------

## Tally's paintings on the walls: fetch each picture once (atelier.py; /api/paintings/<id>.png).
func _fetch_paintings() -> void:
	for p in _world.world.get("paintings", []):
		var pid := str(p.get("id", ""))
		if pid == "" or _world.painting_tex.has(pid):
			continue
		var data := await Backend.get_bytes("/api/paintings/%s.png" % pid)
		var img := Image.new()
		if data.size() > 0 and img.load_png_from_buffer(data) == OK:
			_world.painting_tex[pid] = ImageTexture.create_from_image(img)
	_world.queue_redraw()


## Fetch the world again and draw it, the owner where they stand (Tally moved furniture, or art changed).
func _reload_world() -> void:
	var res := await Backend.get_world()
	if res["status"] == 200:
		var keep := Vector2i(_world.player["x"], _world.player["y"])
		var keep_pose: Dictionary = _world.player["pose"]  # kept if the seat is still there
		var t_keep := {"x": _world.tally["x"], "y": _world.tally["y"], "rx": _world.tally["rx"], "ry": _world.tally["ry"], "level": _world.tally.get("level", 0)}
		_world.set_world(res["body"], Backend.repo_root().path_join("art"))
		_world.tally.merge(t_keep, true)  # Tally stays where they are, not where the game last saved them
		_world.place_player(keep)
		if TallyMind.still_posed(_world.world, {"x": keep.x, "y": keep.y, "pose": keep_pose}):
			_world.player["pose"] = keep_pose  # a change elsewhere does not stand the owner up; a cleared seat does
		if _mind:
			_mind.set_world(res["body"])  # Tally walks the changed rooms
		if _res:
			_res.set_world(res["body"])
		await _fetch_paintings()
		if _testroom_layer and _testroom_layer.visible:
			var shown: String = _testroom._shown
			await open_testroom(shown)


## The test room's "Use this one": swap a piece's art (POST /api/art), then draw everything again.
func _use_art(piece: String, version: String) -> void:
	var res := await Backend.request("POST", "/api/art", {"piece": piece, "version": version})
	if res["status"] == 200:
		say(_escape(str(res["body"].get("text", ""))))
		await _reload_world()
	else:
		say(_escape(str(res["body"].get("error", "The art could not be swapped."))))


## Open the scale room (the game menu's "Scale room"): grey boxes at the scale guide's sizes.
func open_scale_room() -> void:
	if _scale_layer == null:
		_scale_layer = CanvasLayer.new()
		_scale_layer.layer = 5
		add_child(_scale_layer)
		_scale_layer.add_child(ScaleRoom.new())
	get_viewport().gui_release_focus()  # Tab and the arrows go to the room, not a text box
	_scale_layer.visible = true


## Open the test room (F9, or the game menu's "Test room"): judge a drop-in sprite.
## The ghost's model tier, started by the game when nothing answers on its port (OWNER, 11 Dec: "bake
## that in"): scripts/ghost/model.sh start, which launches Qwen3-4B with llama.cpp in the background
## (the first time it downloads the model, 2.3 GB). The ghost uses the rules alone until it answers.
## Stopped on quit, only if the game started it. Without llama.cpp nothing happens: rules alone.
var _model_started_here := false

func _start_ghost_model() -> void:
	if OS.get_name() not in ["macOS", "Linux"]:
		return
	var script := Backend.repo_root().path_join("scripts/ghost/model.sh")
	if not FileAccess.file_exists(script):
		return
	if OS.create_process("/bin/bash", [script, "start"]) > 0:
		_model_started_here = true


func _stop_ghost_model() -> void:
	if _model_started_here:
		OS.execute("/bin/bash", [Backend.repo_root().path_join("scripts/ghost/model.sh"), "stop"])
		_model_started_here = false


## The ghost test bench, made the first time something needs it.
func bench():
	if ghost_bench == null:  # test runs: a fresh ghost every time, never saved
		ghost_bench = GhostBench.new(GhostBench.CONTENT, "" if GameSettings.testing else GhostBench.SAVE)
		ghost_bench.on_panel = open_reputation_panel
		if not GameSettings.testing:  # test runs stay rules-only, so pictures and playthroughs are steady
			var url := OS.get_environment("GHOST_MODEL_URL") if OS.has_environment("GHOST_MODEL_URL") else GHOST_MODEL_URL
			ghost_bench.use_model(url)
			if url == GHOST_MODEL_URL and not ghost_bench.model.available():
				_start_ghost_model()
	return ghost_bench


## The reputation panel: sliders, presets, and what the ghost would say now (the console's `panel`, or
## the ghost's right-click menu). Esc closes it.
func open_reputation_panel() -> void:
	if _world == null:
		return
	if _rep_layer == null:
		_rep_layer = CanvasLayer.new()
		_rep_layer.layer = 6
		add_child(_rep_layer)
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		_rep_layer.add_child(center)
		_rep_panel = ReputationPanel.new(bench())
		_rep_panel.theme = game_theme()
		_rep_panel.closed.connect(func(): _rep_layer.visible = false)
		center.add_child(_rep_panel)
	else:
		_rep_panel.refresh()
	_rep_layer.visible = true


## The debug console (backtick): set flags, quests, regard and standings, talk to the ghost from afar
## (godot-plan.md "Reputation test bench"). Esc or backtick closes it.
func open_console() -> void:
	if _world == null:
		return
	if _console_layer == null:
		_console_layer = CanvasLayer.new()
		_console_layer.layer = 6
		add_child(_console_layer)
		var holder := MarginContainer.new()
		holder.set_anchors_preset(Control.PRESET_TOP_WIDE)
		holder.add_theme_constant_override("margin_left", 12)
		holder.add_theme_constant_override("margin_top", 12)
		_console_layer.add_child(holder)
		_console = ConsoleView.new()
		holder.add_child(_console)
		_console.print_lines(["The ghost test bench. Type help for the commands."], "#a89a78")
		_console.submitted.connect(func(line): _console.print_lines(bench().run(line)))
		_console.closed.connect(func(): _console_layer.visible = false)
	_console_layer.visible = true
	_console.open()


func open_testroom(id: String = "") -> void:
	if _world == null:
		return
	if _testroom_layer == null:
		_testroom_layer = CanvasLayer.new()
		_testroom_layer.layer = 5
		add_child(_testroom_layer)
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		_testroom_layer.add_child(center)
		_testroom = TestRoom.new()
		_testroom.theme = game_theme()
		_testroom.closed.connect(func(): _testroom_layer.visible = false)
		_testroom.use_art.connect(_use_art)
		center.add_child(_testroom)
	_testroom.setup(_world.world, Backend.repo_root().path_join("art"))  # the files as they are now
	var art := await Backend.request("GET", "/api/art")
	_testroom.set_art(art["body"].get("pieces", {}) if art["status"] == 200 and art["body"] is Dictionary else {})
	if id != "":
		_testroom.show_tile(id)
	_testroom_layer.visible = true


# ---------- the notice board ----------

func _setup_board() -> void:
	_board_layer = CanvasLayer.new()
	_board_layer.layer = 5
	_board_layer.visible = false
	add_child(_board_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_layer.add_child(center)
	_board = Board.new()
	_board.theme = game_theme()
	_board.closed.connect(func(): _board_layer.visible = false)
	_board.logged.connect(func(t: String): say("[color=#a89a78]%s[/color]" % _escape(t)))
	center.add_child(_board)
	_board.check_errands()  # what is running now, so a return can be announced


## Open the notice board over the map (B, or "Read the notice board" on the board in the hall).
## Ring the bell at `cell`: now when the owner stands beside it, else walk there and ring on arrival.
func _go_ring(cell: Vector2i) -> void:
	if maxi(absi(_world.player["x"] - cell.x), absi(_world.player["y"] - cell.y)) <= 1:
		ring_bell()
	elif _world.walk_to(cell):
		_bell_on_arrival = true
	else:
		say("You can't find a way there.")


## The bell (main.js ringBell): its note sounds, and Tally comes to the owner from wherever they are.
func ring_bell() -> void:
	_play_chime()
	say("[color=#a89a78]You ring the little bell. Its note runs off down the corridors.[/color]")
	if _mind == null:
		return
	var p: Dictionary = _world.player
	var t: Dictionary = _world.tally
	var same_room: bool = _mind.same_level() and _world.room_at(p["x"], p["y"]).get("id", "") == _world.room_at(t["x"], t["y"]).get("id", "")
	say("[color=#a89a78]%s[/color]" % _escape(_mind.answer_bell(Time.get_ticks_msec(), same_room)))


## A small bell's note, made in code: a few decaying partials (a bell's are not whole multiples).
func _play_chime() -> void:
	if GameSettings.testing:
		return
	if _chime == null:
		var rate := 22050
		var data := PackedByteArray()
		var n := int(rate * 1.6)
		data.resize(n * 2)
		for i in n:
			var tt := float(i) / rate
			var v := 0.0
			for part in [[1320.0, 1.0, 2.2], [2640.0 * 1.19, 0.45, 3.5], [1320.0 * 2.76, 0.3, 5.0], [660.0, 0.25, 1.6]]:
				v += part[1] * sin(TAU * part[0] * tt) * exp(-part[2] * tt)
			v *= minf(1.0, tt * 400.0) * 0.28  # a soft strike, then the ring
			data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = rate
		wav.data = data
		_chime = AudioStreamPlayer.new()
		_chime.stream = wav
		_chime.volume_db = -6.0
		add_child(_chime)
	_chime.play()
## The painting on the wall at `cell`, opened large with its caption and date.
func open_painting(cell: Vector2i) -> void:
	var p: Dictionary = _world.painting_at(cell)
	if p.is_empty():
		return
	if _painting_layer == null:
		_painting_layer = CanvasLayer.new()
		_painting_layer.layer = 7
		add_child(_painting_layer)
		var dim := ColorRect.new()
		dim.color = Color(0, 0, 0, 0.55)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_painting_layer.add_child(dim)
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_painting_layer.add_child(center)
		_painting_view = PaintingView.new()
		_painting_view.theme = game_theme()
		center.add_child(_painting_view)
	_painting_view.show_painting(_world.painting_tex.get(str(p["id"])), str(p.get("caption", "")), str(p.get("date", "")))
	_painting_layer.visible = true
	say("[color=#a89a78]%s[/color]" % _escape(Menu.describe(_world, cell)))


func open_board() -> void:
	if _board_layer == null:
		return
	if _ledger_layer:
		_ledger_layer.visible = false
	_board_layer.visible = true
	_board.refresh()


# ---------- Vellum and Brass ----------

func _start_residents(w: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	_res = Residents.new(w, {"player": _world.player, "tally": _world.tally}, now, Time.get_unix_time_from_system() * 1000.0,
			1 if GameSettings.testing else 0)  # test runs: the same cat every time
	_res.on_log = func(t: String): say("[color=#a89a78]%s[/color]" % _escape(t))
	_res.on_brass_seen = func(e: String): _brass_tell("/api/brass/seen", e)
	_res.on_brass_fetched = func(e: String): _brass_tell("/api/brass/fetched", e)
	_res.brass_live = true  # the owner's game: the imp fetches Brass for his code errands
	_res.restore(w.get("cat_saved"), now)
	_res.brass_set(w.get("brass_saved"))
	_res.brass_step(now)
	_world.residents = _res
	_place_ghost(w)


## The ghost of the vault (the reputation test bench): at Tally's named spot `haunt` (Tally, 11 Dec:
## the cellar's east end), or there by default if the spot was never named.
const GHOST_HAUNT := [15, 5, -1]


func _place_ghost(w: Dictionary) -> void:
	var at: Array = GHOST_HAUNT
	for s in w.get("spots", []):
		if s is Dictionary and s.get("id", "") == "haunt" and s.get("at") is Array:
			at = [int(s["at"][0]), int(s["at"][1]), int(s.get("level", -1))]
	_world.ghost = {"kind": "ghost", "x": at[0], "y": at[1], "rx": float(at[0]), "ry": float(at[1]), "level": at[2],
		"moving": false, "persona": bench().persona}


func _residents_life(delta: float) -> void:
	if _res == null or not _live():
		return
	var now := Time.get_ticks_msec()
	_res_acc += delta
	while _res_acc >= RESIDENT_STEP:
		_res_acc -= RESIDENT_STEP
		_res.cat_step(now, Time.get_unix_time_from_system() * 1000.0, _waiting >= 4)
		_res.brass_step(now)
		_res.imp_step(now)
	_brass_acc += delta
	if _brass_acc >= BRASS_POLL:
		_brass_acc = 0.0
		_poll_brass()
	_cat_acc += delta
	if _cat_acc >= CAT_SAVE:
		_cat_acc = 0.0
		_save_cat()


## Does Tally want a picture (take_screenshot, obsidian_vault/screenshot.py)? Asked once a second while
## the game is live; asking also tells the server the game is running.
func _screenshot_poll(delta: float) -> void:
	if not _live() or Backend.state != "ready" or _shooting:
		return
	_shot_acc += delta
	if _shot_acc < SHOT_POLL:
		return
	_shot_acc = 0.0
	var res := await Backend.request("GET", "/api/screenshot")
	if res["status"] == 200 and res["body"] is Dictionary and str(res["body"].get("id", "")) != "":
		_take_screenshot(res["body"])


## The frames Tally asked for, from the game's own viewport only, cropped to the focus, then posted back.
func _take_screenshot(req: Dictionary) -> void:
	_shooting = true
	var frames := clampi(int(req.get("frames", 1)), 1, 8)
	var gap := clampf(float(req.get("interval_ms", 100)) / 1000.0, 0.05, 1.0)
	var focus := str(req.get("focus", ""))
	var shots := []
	var note := ""
	var zoomed := false
	var first := _shot_crop(focus)
	if first[0] is String:  # on a floor the screen isn't showing: a plain no, never a picture of the wrong level (Tally, 9 Dec)
		await Backend.request("POST", "/api/screenshot", {"id": str(req["id"]), "frames": [], "focus": focus, "note": first[1]})
		_shooting = false
		return
	for i in frames:
		if i > 0:
			await get_tree().create_timer(gap).timeout
		if not await _drawn_frame():  # hidden or minimised: nothing new is drawn, so say so instead of hanging
			await Backend.request("POST", "/api/screenshot", {"id": str(req["id"]), "frames": [], "focus": focus,
					"note": "The game window isn't being drawn just now (minimised, or hidden behind other windows), so there is no fresh picture"})
			_shooting = false
			return
		var img := Screenshot.base_picture(get_viewport().get_texture().get_image(), get_tree().root.get_final_transform())
		var crop := _shot_crop(focus)
		if crop[0] is Rect2i:
			var zoom := clampi(int(req.get("zoom", 1)), 1, 4)
			img = img.get_region(Screenshot.zoom_box(crop[0], zoom))
			if zoom > 1:  # back to the crop's size, every pixel a block: small art judged pixel for pixel
				img.resize((crop[0] as Rect2i).size.x, (crop[0] as Rect2i).size.y, Image.INTERPOLATE_NEAREST)
				zoomed = true
		note = crop[1]
		shots.append(img)
	var pictures := [Screenshot.strip(shots)] if req.get("strip", true) else shots
	var b64 := []
	for p in pictures:
		b64.append(Marshalls.raw_to_base64((p as Image).save_png_to_buffer()))
	await Backend.request("POST", "/api/screenshot", {"id": str(req["id"]), "frames": b64,
			"width": (pictures[0] as Image).get_width(), "height": (pictures[0] as Image).get_height(),
			"focus": focus, "note": note, "zoomed": zoomed})
	_shooting = false


## Wait for the next drawn frame, at most a second. False when the window isn't being drawn: macOS draws
## nothing for a minimised or hidden window, and a screenshot that waited for a frame would wait for ever
## (found 10 Dec: the request hung, and every later one with it).
func _drawn_frame() -> bool:
	if not DisplayServer.window_can_draw():
		return false
	var drawn := [false]
	var mark := func(): drawn[0] = true
	RenderingServer.frame_post_draw.connect(mark, CONNECT_ONE_SHOT)
	var until := Time.get_ticks_msec() + 1000
	while not drawn[0] and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	if RenderingServer.frame_post_draw.is_connected(mark):
		RenderingServer.frame_post_draw.disconnect(mark)
	return drawn[0]


## Where a focus is on the 960x540 picture: [Rect2i, note], [null, note] for the whole picture, or
## ["skip", note] when it is on a floor the screen isn't showing (no picture at all).
func _shot_crop(focus: String) -> Array:
	if focus == "":
		return [null, ""]
	if focus == "talk":
		if _dialog == null or not _full:
			return [null, "The talk box isn't open, so this is the whole picture"]
		var r := _dialog.get_global_rect().grow(4)
		return [Rect2i(r).intersection(Rect2i(Vector2i.ZERO, Screenshot.BASE)), ""]
	var at = null
	var level := -1
	var who := {"tally": "Tally", "owner": "OWNER", "vellum": "Vellum"}
	if focus in who:
		var e: Dictionary = _world.tally if focus == "tally" else (_world.player if focus == "owner" else (_res.cat if _res else {}))
		if e.is_empty():
			return [null, "Vellum isn't in this game, so this is the whole picture"]
		at = Vector2(float(e["rx"]), float(e["ry"]))
		level = int(e.get("level", 0))
		if level != _world.shown:
			return ["skip", "%s is on another floor (level %d) and the screen shows level %d, so there is no picture of them now" % [who[focus], level, _world.shown]]
	else:
		var c := Screenshot.cell_of(focus)
		if c.is_empty():
			return [null, ""]
		at = Vector2(c[0], c[1])
		if c[2] >= 0 and c[2] != _world.shown:
			return ["skip", "That cell is on level %d and the screen shows level %d, so there is no picture of it now" % [c[2], _world.shown]]
	var centre: Vector2 = get_viewport().get_canvas_transform() * View.to_screen(at.x, at.y) - Vector2(0, 30)
	if not Rect2(Vector2.ZERO, Screenshot.BASE).has_point(centre):
		var what: String = who.get(focus, "That cell")
		return [null, "%s is off screen, %s, so this is the whole picture" % [what, Screenshot.direction(centre)]]
	return [Screenshot.box_round(centre), ""]


func _poll_brass() -> void:
	var res := await Backend.request("GET", "/api/brass")
	if res["status"] == 200 and _res:
		_res.brass_set(res["body"])


func _brass_tell(path: String, errand: String) -> void:
	var res := await Backend.request("POST", path, {"errand": errand})
	if res["status"] == 200 and _res:
		_res.brass_set(res["body"])


## Where the cat is and its mood, kept across sessions (the owner's game; cat.py reads it).
func _save_cat() -> void:
	if _res == null or GameSettings.testing:
		return
	var body: Dictionary = _res.snapshot()
	var key := JSON.stringify(body)
	if key == _last_cat:
		return
	_last_cat = key
	var res := await Backend.request("POST", "/api/cat", body)
	if res["status"] != 200:
		_last_cat = ""


## The body of OWNER's tend request: where OWNER stands, level and all (a bare [x, y] read as the
## ground floor, so on any other floor the server said the cat was elsewhere), and the cat as it is now.
static func tend_body(p: Dictionary, cat: Dictionary) -> Dictionary:
	return {"at": {"x": p["x"], "y": p["y"], "level": int(p.get("level", 0))}, "cat": cat}


## A line for Vellum's word parser (Interact): the server answers from Tally's words (vellum.py) and the
## cat rules (cat.py) decide what happens, as a tend does.
func _parse_cat(text: String) -> void:
	_busy = true
	_line.editable = false
	say("[color=#b08a3a]>[/color] %s" % _escape(text))
	var body := tend_body(_world.player, _res.snapshot())
	body["text"] = text
	var res := await Backend.request("POST", "/api/cat/parse", body)
	var got: Dictionary = res["body"] if res["body"] is Dictionary else {}
	say(_escape(str(got.get("text", got.get("error", "The cat is not listening just now.")))))
	if PortraitCard.has_sound(str(got.get("text", ""))):
		_left.sound()  # mrrp
	if res["status"] == 200:
		if str(got.get("effect", "")) == "walk_off" and _talking:  # it walked off: that ends the conversation
			stop_talking()
			_res.cat_held = false
		_res.apply(got, "player", Time.get_ticks_msec(), Time.get_unix_time_from_system() * 1000.0)
		_save_cat()
		_left.set_eyes_closed(_res.cat.get("sleeping", false))  # it may have woken up
	_busy = false
	_line.editable = true
	if _talking:
		_line.grab_focus()


## OWNER tends the cat from the menu: the server (cat.py) decides how it takes it.
func _tend_cat(action: String) -> void:
	var p: Dictionary = _world.player
	var res := await Backend.request("POST", "/api/cat/" + action, tend_body(p, _res.snapshot()))
	var body: Dictionary = res["body"] if res["body"] is Dictionary else {}
	say(_escape(str(body.get("text", body.get("error", "The cat is not listening just now.")))))
	if res["status"] == 200:
		_res.apply(body, "player", Time.get_ticks_msec(), Time.get_unix_time_from_system() * 1000.0)
		_save_cat()
