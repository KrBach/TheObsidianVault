extends Control
## The client's screen: the vault once the server is ready, and a menu (Esc) with the connection's
## state and the window settings. While the server starts, or if it fails, the menu stays open.
##
## `godot --path godot -- --smoke` prints the outcome and quits: "SMOKE ready …" or "SMOKE failed …".

const WorldView := preload("res://world/world_view.gd")
const View := preload("res://world/view.gd")

var _menu: Control
var _status: Label
var _mode: OptionButton
var _retry: Button
var _world: Node2D
var _camera: Camera2D


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	RenderingServer.set_default_clear_color(Color("#030206"))  # the void outside the map (PALETTE.void)

	var layer := CanvasLayer.new()  # the menu above the world
	add_child(layer)
	_menu = CenterContainer.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_menu)
	var panel := PanelContainer.new()
	_menu.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := Label.new()
	title.text = "The Obsidian Vault"
	title.add_theme_font_size_override("font_size", 24)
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
	quit.pressed.connect(func(): get_tree().quit())
	buttons.add_child(quit)

	Backend.state_changed.connect(_on_state)
	_on_state(Backend.state, Backend.message)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _world:
		_menu.visible = not _menu.visible


func _on_state(state: String, message: String) -> void:
	_status.text = message
	_retry.visible = state == "failed"
	if "--smoke" in OS.get_cmdline_user_args() and state in ["ready", "failed"]:
		print("SMOKE %s %s" % [state, message.replace("\n", " ")])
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
	add_child(_world)
	move_child(_world, 0)  # below the menu
	_world.set_world(res["body"], Backend.repo_root().path_join("web"))
	_camera = Camera2D.new()
	_camera.position = View.to_screen(_world.spawn_cell().x, _world.spawn_cell().y)
	_world.add_child(_camera)
	_camera.make_current()
	_menu.visible = false
