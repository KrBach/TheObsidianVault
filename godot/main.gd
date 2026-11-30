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

	add_child(_vignette())
	var layer := CanvasLayer.new()  # the menu above the world and the vignette
	layer.layer = 2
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
		return
	if _world == null or _menu.visible:
		return
	if event is InputEventKey and event.pressed and Walking.KEYS.has(event.keycode):
		var d: Vector2i = Walking.KEYS[event.keycode]
		_world.step(d.x, d.y)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_world.walk_to(_world.cell_at(_world.get_local_mouse_position()))
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _world == null:
		return
	var p: Dictionary = _world.player
	var target := View.to_screen(p["rx"], p["ry"]) - Vector2(0, 20)  # the owner a little below the middle
	_camera.position = Vector2(Walking.ease(_camera.position.x, target.x, CAMERA_RATE, delta),
			Walking.ease(_camera.position.y, target.y, CAMERA_RATE, delta))
	_world.extra_lights[0]["x"] = p["rx"]  # the lantern goes where the owner goes
	_world.extra_lights[0]["y"] = p["ry"]
	if _world.extra_lights.size() > 1:
		_world.extra_lights[1]["x"] = _world.tally["rx"]
		_world.extra_lights[1]["y"] = _world.tally["ry"]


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
	add_child(_world)
	move_child(_world, 0)  # below the menu
	_world.set_world(res["body"], Backend.repo_root().path_join("web"))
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
