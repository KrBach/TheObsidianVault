extends PanelContainer
## The debug console on screen: what was said above, a line to type in below. Up and Down walk the
## history; Enter sends the line (the `submitted` signal); Esc or the backtick key closes it
## (`closed`). Plain Godot controls, no game code, so it moves with the console module (ADR 0002).

signal submitted(line: String)
signal closed

const KEEP := 300  # lines of output kept

var output: RichTextLabel
var input: LineEdit
var _history: Array = []
var _at := 0


func _init() -> void:
	var mono := SystemFont.new()  # the game's pixel font is unreadable this small
	mono.font_names = PackedStringArray(["Menlo", "Monaco", "Consolas", "monospace"])
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.03, 0.05, 0.92)
	style.border_color = Color("#5a5a72")
	style.set_border_width_all(1)
	style.set_content_margin_all(8)
	add_theme_stylebox_override("panel", style)
	custom_minimum_size = Vector2(760, 300)
	var box := VBoxContainer.new()
	add_child(box)
	output = RichTextLabel.new()
	output.scroll_following = true
	output.selection_enabled = true
	output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	output.add_theme_font_override("normal_font", mono)
	output.add_theme_font_size_override("normal_font_size", 12)
	output.add_theme_color_override("default_color", Color("#cfe8cf"))
	box.add_child(output)
	input = LineEdit.new()
	input.placeholder_text = "help, then a command (Esc closes)"
	input.add_theme_font_override("font", mono)
	input.add_theme_font_size_override("font_size", 12)
	input.text_submitted.connect(_on_submit)
	input.gui_input.connect(_on_key)
	box.add_child(input)


func open() -> void:
	visible = true
	input.grab_focus()


func print_lines(lines: Array, color: String = "") -> void:
	for l in lines:
		var t := str(l).replace("[", "[lb]")
		output.append_text(("[color=%s]%s[/color]" % [color, t]) if color != "" else t)
		output.newline()
	while output.get_line_count() > KEEP:
		output.remove_paragraph(0)


func _on_submit(line: String) -> void:
	input.clear()
	if line.strip_edges() == "":
		return
	_history.append(line)
	_at = _history.size()
	print_lines(["> " + line], "#8fa8c8")
	submitted.emit(line)


func _on_key(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match event.keycode:
		KEY_UP:
			if not _history.is_empty():
				_at = maxi(0, _at - 1)
				input.text = _history[_at]
				input.caret_column = input.text.length()
			accept_event()
		KEY_DOWN:
			_at = mini(_history.size(), _at + 1)
			input.text = _history[_at] if _at < _history.size() else ""
			input.caret_column = input.text.length()
			accept_event()
		KEY_ESCAPE, KEY_QUOTELEFT:
			accept_event()
			closed.emit()
