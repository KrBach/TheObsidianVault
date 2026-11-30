extends Control
## The shell's only screen for now: whether the server is up, and the window settings. The world is
## drawn in later steps (docs/godot-plan.md).
##
## `godot --path godot -- --smoke` prints the outcome and quits: "SMOKE ready …" or "SMOKE failed …".

var _status: Label
var _mode: OptionButton
var _retry: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#0a0710")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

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


func _on_state(state: String, message: String) -> void:
	_status.text = message
	_retry.visible = state == "failed"
	if "--smoke" in OS.get_cmdline_user_args() and state in ["ready", "failed"]:
		print("SMOKE %s %s" % [state, message.replace("\n", " ")])
		get_tree().quit(0 if state == "ready" else 1)
