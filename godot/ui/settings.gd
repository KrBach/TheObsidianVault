extends PanelContainer
## The Settings window (owner only), after the old browser client's settings.js: the vault folders, the errands browser,
## the idle time after which the conversation with Tally closes (with a handoff; the game keeps
## running) and the usage limits (block budget, daily cap) the errand queue keeps to. The server saves
## them at once in the local config file, outside the game's folder. GET and POST /api/settings,
## through Backend; the server refuses them to a guest.

signal closed
signal open_character  # "your name, portrait and time zone: Character…"
signal saved(data: Dictionary)  # the server's answer: {changed, notes, …the settings now}

var _core: LineEdit
var _core_ok: Label
var _work: LineEdit
var _work_ok: Label
var _browser: OptionButton
var _idle: LineEdit
var _block: LineEdit
var _cap: LineEdit
var _file: Label
var _msg: Label


func _init() -> void:
	custom_minimum_size = Vector2(620, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.02, 0.015, 0.96)
	style.border_color = Color("#6a5238")
	style.set_border_width_all(2)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	var outer := VBoxContainer.new()
	add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_color_override("font_color", Color("#f0b43a"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("Close", func(): closed.emit()))

	var form := GridContainer.new()
	form.columns = 2
	outer.add_child(form)
	_core = _field(form, "Private vault folder", "~/path/to/your/vault")
	_core_ok = _note(form)
	_work = _field(form, "Work vault folder (read-only)", "empty: no Work vault")
	_work_ok = _note(form)
	_label(form, "Browser for session errands")
	_browser = OptionButton.new()
	_browser.focus_mode = Control.FOCUS_NONE
	form.add_child(_browser)
	_idle = _field(form, "Close the talk after idle minutes", "30 (0: never)")
	_block = _field(form, "Usage budget per 5-hour block, $", "empty: none")
	_cap = _field(form, "Usage cap per day, $", "empty: none")

	var dim := Label.new()
	dim.text = "Scheduled errands wait above the block budget. Estimates from API prices, not your plan's own accounting."
	dim.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dim.add_theme_color_override("font_color", Color("#8a8098"))
	outer.add_child(dim)
	var link := _button("Your name, portrait and time zone: Character…", func(): open_character.emit())
	link.alignment = HORIZONTAL_ALIGNMENT_LEFT
	outer.add_child(link)
	_file = Label.new()
	_file.add_theme_color_override("font_color", Color("#8a8098"))
	_file.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(_file)
	var foot := HBoxContainer.new()
	outer.add_child(foot)
	_msg = Label.new()
	_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.add_theme_color_override("font_color", Color("#e07a5f"))
	foot.add_child(_msg)
	foot.add_child(_button("Save", save))


func _button(text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(f)
	return b


func _label(form: GridContainer, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color("#a89a78"))
	form.add_child(l)


func _field(form: GridContainer, label: String, hint: String) -> LineEdit:
	_label(form, label)
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.custom_minimum_size = Vector2(300, 0)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(e)
	return e


## The "✓ found" line under a folder, in the form's second column.
func _note(form: GridContainer) -> Label:
	form.add_child(Control.new())
	var l := Label.new()
	l.add_theme_color_override("font_color", Color("#8a8098"))
	form.add_child(l)
	return l


## "not set", "✓ found" or "✗ not found on this computer" (settings.js mark).
static func mark(f: Dictionary) -> String:
	if str(f.get("path", "")) == "":
		return "not set"
	return "✓ found" if f.get("exists", false) else "✗ not found on this computer"


static func _num(v) -> String:
	return "" if v == null else (str(int(v)) if float(v) == floorf(float(v)) else str(v))


## Fill the window from the server's settings (settings.js fill).
func fill(s: Dictionary) -> void:
	var core: Dictionary = s.get("core_dir", {}) if s.get("core_dir") is Dictionary else {}
	var work: Dictionary = s.get("work_dir", {}) if s.get("work_dir") is Dictionary else {}
	_core.text = str(core.get("path", ""))
	_work.text = str(work.get("path", ""))
	_core_ok.text = mark(core)
	_work_ok.text = mark(work)
	_core_ok.add_theme_color_override("font_color", Color("#e07a5f") if _core_ok.text.begins_with("✗") else Color("#8a8098"))
	_work_ok.add_theme_color_override("font_color", Color("#e07a5f") if _work_ok.text.begins_with("✗") else Color("#8a8098"))
	_browser.clear()
	for b in s.get("browsers", []):
		_browser.add_item(str(b))
		if str(b) == str(s.get("browser", "")):
			_browser.select(_browser.item_count - 1)
	_block.text = _num(s.get("block_budget"))
	_cap.text = _num(s.get("daily_cap"))
	_idle.text = _num(s.get("idle_minutes", 30))
	_file.text = "Saved in %s, outside the game's folder." % s["config_file"] if str(s.get("config_file", "")) != "" else ""


func open() -> void:
	_msg.text = ""
	var res := await Backend.request("GET", "/api/settings")
	if res["status"] != 200 or not res["body"] is Dictionary:
		_msg.text = "Could not load the settings: %s" % ("these are the owner's" if res["status"] == 403 else "status %s" % res["status"])
		return
	fill(res["body"])
	_core.grab_focus()


## What Save sends (settings.js save), or {"error": why}.
static func request_body(core: String, work: String, browser: String, idle: String, block: String, cap: String) -> Dictionary:
	var body := {"core_dir": core.strip_edges(), "work_dir": work.strip_edges(), "browser": browser}
	var fields := {"idle_minutes": [idle, "Idle minutes"], "block_budget": [block, "Block budget"], "daily_cap": [cap, "Daily cap"]}
	for key in fields:
		var text: String = fields[key][0].strip_edges()
		if text == "":
			if key == "idle_minutes":
				body[key] = 30
			continue
		if not text.is_valid_float():
			return {"error": "%s: not a number." % fields[key][1]}
		body[key] = int(text) if key == "idle_minutes" and text.is_valid_int() else float(text)
	return body


## The line under the form after saving: "Saved." and any notes (settings.js).
static func saved_text(data: Dictionary) -> String:
	var changed: Array = data.get("changed", [])
	var said := "Saved." if not changed.is_empty() else "Nothing changed."
	if "core_dir" in changed:
		said += " Tally starts a new conversation in the new vault; start the game again to see its shelves."
	var parts := [said]
	parts.append_array(data.get("notes", []))
	return " ".join(parts)


func save() -> void:
	_msg.text = ""
	var body := request_body(_core.text, _work.text, _browser.get_item_text(_browser.selected) if _browser.selected >= 0 else "",
			_idle.text, _block.text, _cap.text)
	if body.has("error"):
		_msg.text = body["error"]
		return
	var res := await Backend.request("POST", "/api/settings", body)
	var data = res["body"] if res["body"] is Dictionary else {}
	if res["status"] != 200 or not data.get("ok", false):
		_msg.text = str(data.get("error", "Could not save (%s)." % res["status"]))
		return
	fill(data)
	_msg.text = saved_text(data)
	_msg.add_theme_color_override("font_color", Color("#e07a5f") if not data.get("notes", []).is_empty() else Color("#a89a78"))
	saved.emit(data)
