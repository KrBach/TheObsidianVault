extends Node
## The game's hand cursor: an original pixel gauntlet (godot/cursors/), pressed while a mouse button is
## down (left to walk, right for the menu). Scaled up in whole steps with the window, so it stays
## crisp. Swap the art by replacing the two PNGs (keep the fingertip where HOTSPOT says).

const FILES := {"up": "res://cursors/hand.png", "down": "res://cursors/hand_pressed.png"}
const HOTSPOT := {"up": Vector2(5, 0), "down": Vector2(5, 2)}  # the fingertip, in the PNG's pixels

var _scale := 0
var _shapes := {}
var _down := false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	get_viewport().size_changed.connect(_refresh)
	_refresh()


func _exit_tree() -> void:
	Input.set_custom_mouse_cursor(null)  # hand the textures back before the renderer goes


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		var down: bool = event.pressed or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		if down != _down:
			_down = down
			_apply()


## The screen's own pixel density (2 on a Retina screen), not the window's scale: the pointer stays
## the same size whether the window is small or fullscreen, like a game's cursor should.
func _refresh() -> void:
	var k := maxi(1, int(round(DisplayServer.screen_get_scale())))
	if k == _scale:
		return
	_scale = k
	for state in FILES:
		var img := Image.load_from_file(ProjectSettings.globalize_path(FILES[state]))
		if img == null:
			return
		img.resize(img.get_width() * k, img.get_height() * k, Image.INTERPOLATE_NEAREST)
		_shapes[state] = ImageTexture.create_from_image(img)
	_apply()


func _apply() -> void:
	var state := "down" if _down else "up"
	if _shapes.has(state):
		Input.set_custom_mouse_cursor(_shapes[state], Input.CURSOR_ARROW, HOTSPOT[state] * _scale)
