extends PanelContainer
## "Errands are currently running!": shown when OWNER quits (Esc menu, window close, Cmd+Q) while the
## server runs errands. Keep playing (the default, also Esc), Quit now (the errand is lost), or Quit
## when done (the window closes now; the server finishes the running errands, starts no new one, then
## stops by itself). main.gd does the calls (request_quit).

signal chosen(action: String)  # "keep", "now", "when_done"

var _keep: Button


func _init() -> void:
	custom_minimum_size = Vector2(560, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.015, 0.035, 0.97)
	style.border_color = Color("#ff6a6a")
	style.set_border_width_all(2)
	style.set_content_margin_all(14)
	add_theme_stylebox_override("panel", style)


## The dialog's text for these running errands ([{"id", "title"}]).
static func text_for(running: Array) -> String:
	var lines := PackedStringArray()
	for e in running:
		lines.append("• %s (%s)" % [str(e.get("title", "?")), str(e.get("id", "?"))])
	return ("%s\n\nQuit now stops %s: the errand is lost, and anything it has not committed with it.\n"
		+ "Quit when done closes the window now; the vault's server stays only until %s, then stops by itself and starts no new errand.") % [
		"\n".join(lines),
		"it" if running.size() == 1 else "them",
		"it is finished" if running.size() == 1 else "they are finished"]


func show_running(running: Array) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var head := Label.new()
	head.text = "Errands are currently running!"
	head.add_theme_color_override("font_color", Color("#ff6a6a"))
	box.add_child(head)
	var body := Label.new()
	body.text = text_for(running)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(520, 0)
	box.add_child(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_keep = _button(row, "Keep playing", "keep")
	_button(row, "Quit now", "now")
	_button(row, "Quit when done", "when_done")
	_keep.call_deferred("grab_focus")  # the default: Enter keeps playing


func _button(row: HBoxContainer, text: String, action: String) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(func(): chosen.emit(action))
	row.add_child(b)
	return b
