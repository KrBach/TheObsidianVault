extends PanelContainer
## The game menu (Esc), after the browser's MENU in the old browser client's index.html: the settings column on the left,
## the controls on the right. Entries the Godot client has no screen for yet are shown disabled, with
## why, so the menu matches the browser's without pretending. Quitting asks first, then shows what
## Tally left (main.gd does the calls).

signal chosen(action: String)  # "ledger", "board", "new", "quit", "close", "close_game", "door_leave", "door_stay"

## [label, action, enabled, why-not]: the browser's entries, in its order.
const ENTRIES := [
	["Larger talk box (E)", "tall", true, ""],
	["New conversation with Tally (N)", "new", true, ""],
	["Notice board (B)", "board", true, ""],
	["Ledger (P)", "ledger", true, ""],
	["Character: names, portrait, time zone", "character", true, ""],
	["Settings: vault folders, errands browser, usage limits", "settings", true, ""],
	["Quit the game (Tally writes a handoff first)", "quit", true, ""],
	["Test room: judge a drop-in sprite (F9)", "testroom", true, ""],
	["Scale room: grey boxes for the scale guide", "scale", true, "walls, furniture and figures at the guide's sizes; Tab now/proposed"],
	["Debug mode: performance numbers", "debug", true, "small numbers in the top right corner, and a log for Builder"],
]
const CONTROLS := [
	["click", "walk there"],
	["right-click", "talk, look, inspect, walk, look around"],
	["arrows / wasd / hjkl", "step"],
	["t or Enter", "talk when next to Tally"],
	["Esc", "stop talking; otherwise this menu"],
	["Shift+Enter", "a new line while talking"],
	["e", "larger talk box"],
	["n", "new conversation"],
	["p", "ledger"],
	["b", "notice board"],
	["F9", "test room"],
]

var _body: VBoxContainer
var _status: Label


func _init() -> void:
	custom_minimum_size = Vector2(760, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.015, 0.035, 0.96)
	style.border_color = Color("#5a4a70")
	style.set_border_width_all(2)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	_body = VBoxContainer.new()
	add_child(_body)
	show_entries()


static func enabled_actions() -> Array:
	return ENTRIES.filter(func(e): return e[2]).map(func(e): return e[1])


## The menu itself: settings and the vault's status on the left, the controls on the right.
func show_entries(status: String = "") -> void:
	_clear()
	_body.add_child(_head("MENU"))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	_body.add_child(cols)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	left.add_child(_label("SETTINGS"))
	var row := HBoxContainer.new()
	left.add_child(row)
	row.add_child(Label.new())
	row.get_child(0).text = "Window: "
	var mode := OptionButton.new()
	for m in GameSettings.WINDOW_MODES:
		mode.add_item(m.capitalize())
	mode.selected = GameSettings.WINDOW_MODES.find(GameSettings.window_mode)
	mode.item_selected.connect(func(i): GameSettings.set_window_mode(GameSettings.WINDOW_MODES[i]))
	row.add_child(mode)
	for e in ENTRIES:
		var b := Button.new()
		b.text = e[0] + ((" (on)" if GameSettings.debug else " (off)") if e[1] == "debug" else "")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not e[2]
		b.tooltip_text = e[3]
		var action: String = e[1]
		b.pressed.connect(func(): _pick(action))
		left.add_child(b)
	if ENTRIES.any(func(e): return not e[2]):
		left.add_child(_dim("Greyed out: not in the game yet (hover for why)."))
	left.add_child(_label("THE VAULT"))
	_status = _dim(status)
	left.add_child(_status)
	var right := VBoxContainer.new()
	cols.add_child(right)
	right.add_child(_label("CONTROLS"))
	for c in CONTROLS:
		right.add_child(_dim("%s  %s" % [c[0], c[1]]))


## Quit asks first, as the browser does.
func _pick(action: String) -> void:
	if action != "quit":
		chosen.emit(action)
		return
	_clear()
	_body.add_child(_head("QUIT"))
	_body.add_child(_text("Quit the game? Tally writes a handoff for next time, then the vault closes."))
	var row := HBoxContainer.new()
	_body.add_child(row)
	row.add_child(_button("Quit", func(): chosen.emit("quit")))
	row.add_child(_button("Stay", func(): show_entries()))


## At the front door (main.js atTheDoor): leave, as Quit does, or step back onto the mat.
func ask_leave() -> void:
	_clear()
	_body.add_child(_head("THE FRONT DOOR"))
	_body.add_child(_text("Leave the vault? Tally writes a handoff for next time, and the game closes."))
	var row := HBoxContainer.new()
	_body.add_child(row)
	row.add_child(_button("Leave", func(): chosen.emit("door_leave")))
	row.add_child(_button("Stay", func(): chosen.emit("door_stay")))


## A message in place of the menu (while Tally writes the handoff, and after), with one button.
func show_message(title: String, text: String, button: String = "", action: String = "") -> void:
	_clear()
	_body.add_child(_head(title))
	_body.add_child(_text(text))
	if button != "":
		_body.add_child(_button(button, func(): chosen.emit(action)))


func _head(text: String) -> HBoxContainer:
	var head := HBoxContainer.new()
	var t := Label.new()
	t.text = text
	t.add_theme_color_override("font_color", Color("#f0b43a"))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	if text == "MENU":
		head.add_child(_button("Close", func(): chosen.emit("close")))
	return head


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color("#f0b43a"))
	return l


func _dim(text: String) -> Label:
	var l := _text(text)
	l.add_theme_color_override("font_color", Color("#a89a78"))
	return l


func _text(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(320, 0)
	return l


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_press)
	return b


func _clear() -> void:
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
