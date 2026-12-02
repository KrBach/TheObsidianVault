extends PanelContainer
## The ledger: changes Tally wants to make to the vault, and errands, waiting for OWNER (after
## the old browser client's ledger.js). Nothing is written until OWNER approves. A list, the errand queue (reorder,
## execute now), and a review page per entry with its diff: Approve and write / Run now / When there's
## room / Reject. Talks to the server only through Backend (/api/pending, /api/queue).

signal closed
signal logged(text: String)  # a line for the dialogue's log
signal count_changed(n: int)

var items := []
var _open_id := ""
var _body: VBoxContainer
var _status: Label


func _init() -> void:
	custom_minimum_size = Vector2(620, 420)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.015, 0.035, 0.96)
	style.border_color = Color("#5a4a70")
	style.set_border_width_all(2)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	var outer := VBoxContainer.new()
	add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	var title := Label.new()
	title.text = "The Ledger"
	title.add_theme_color_override("font_color", Color("#f0b43a"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("Close", func(): closed.emit()))
	_status = Label.new()
	_status.add_theme_color_override("font_color", Color("#a89a78"))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)


static func kind_label(op: Dictionary) -> String:
	match str(op.get("kind", "")):
		"errand":
			return "errand"
		"append":
			return "coaching line" if "coaching" in str(op.get("section", "")) else "log line"
		"create":
			return "new note"
	return "note edit"


## A diff as BBCode: additions green, removals red, hunk heads dim; file headers left out.
static func diff_bbcode(op: Dictionary) -> String:
	var diff := str(op.get("diff", "")).replace("[", "[lb]")
	if op.get("stale", false):
		return "[color=#ff6a6a]%s[/color]" % diff
	if op.get("kind") == "errand":
		return diff
	var out := []
	for line in diff.split("\n"):
		if line.begins_with("---") or line.begins_with("+++"):
			continue
		var colour := "#7ee08a" if line.begins_with("+") else "#ff6a6a" if line.begins_with("-") else "#8a8098" if line.begins_with("@@") else ""
		out.append("[color=%s]%s[/color]" % [colour, line] if colour != "" else line)
	return "\n".join(out)


## Fetch the ledger and the queue again, then show the list (or the entry being read, if still there).
func refresh() -> void:
	var res: Dictionary = await Backend.request("GET", "/api/pending")
	if res["status"] != 200:
		_status.text = "The ledger did not answer (%s)." % res["status"]
		return
	items = res["body"].get("pending", [])
	count_changed.emit(items.size())
	var size_note := str(res["body"].get("size", ""))
	if _open_id != "" and items.any(func(o): return o["id"] == _open_id):
		_show_entry(_open_id)
	else:
		_open_id = ""
		await _show_list(size_note)


func _show_list(size_note: String) -> void:
	_clear()
	_status.text = "Nothing waiting for you." if items.is_empty() else "%d waiting. Choose one to read it." % items.size()
	for op in items:
		var b := _button("%s · %s — %s" % [kind_label(op), op.get("file", ""), op.get("summary", "")], func(): _show_entry(op["id"]))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		if op.get("stale", false):
			b.add_theme_color_override("font_color", Color("#8a8098"))
		_body.add_child(b)
	var q: Dictionary = await Backend.request("GET", "/api/queue")
	if q["status"] == 200:
		_show_queue(q["body"])
	if size_note != "":
		_body.add_child(_note(size_note))


func _show_queue(q: Dictionary) -> void:
	var running: Array = q.get("running", [])
	var scheduled: Array = q.get("scheduled", [])
	if running.is_empty() and scheduled.is_empty():
		return
	_body.add_child(_note("QUEUE · " + str(q.get("usage", ""))))
	for r in running:
		_body.add_child(_note("running · %s · %s · started %s, about $%.2f" % [r.get("kind", ""), r.get("title", ""), r.get("started", ""), float(r.get("estimate", 0))]))
	for i in scheduled.size():
		var r: Dictionary = scheduled[i]
		var row := HBoxContainer.new()
		var why: String = ("waiting for room: " + str(r["waiting"])) if r.get("waiting") else ("next check at " + str(r.get("next_check", ""))) if r.get("next_check") else "waiting for the first check"
		var text := _note("%s. %s · %s · about $%.2f · %s" % [r.get("place", i + 1), r.get("kind", ""), r.get("title", ""), float(r.get("estimate", 0)), why])
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		var up := _button("▲", func(): _move(r["id"], "up"))
		up.disabled = i == 0
		row.add_child(up)
		var down := _button("▼", func(): _move(r["id"], "down"))
		down.disabled = i == scheduled.size() - 1
		row.add_child(down)
		if r.get("can_run_now", false):
			row.add_child(_button("EXECUTE NOW", func(): _run_now(r)))
		_body.add_child(row)


func _move(id: String, dir: String) -> void:
	var res: Dictionary = await Backend.request("POST", "/api/queue/%s/%s" % [id, dir], {})
	if res["status"] != 200:
		logged.emit("The queue would not move: %s" % res["body"].get("error", "no answer"))
	refresh()


func _run_now(r: Dictionary) -> void:
	_clear()
	_status.text = "Start \"%s\" now, past the budget, the cap and the order?" % r.get("title", "")
	var row := HBoxContainer.new()
	row.add_child(_button("Yes, start it now", func():
		var res: Dictionary = await Backend.request("POST", "/api/queue/%s/now" % r["id"], {})
		logged.emit(str(res["body"].get("message", "")) if res["status"] == 200 else "It did not start: %s" % res["body"].get("error", "no answer"))
		refresh()))
	row.add_child(_button("No", func(): refresh()))
	_body.add_child(row)


func _show_entry(id: String) -> void:
	var found := items.filter(func(o): return o["id"] == id)
	if found.is_empty():
		_open_id = ""
		refresh()
		return
	var op: Dictionary = found[0]
	_open_id = id
	_clear()
	var errand: bool = op.get("kind") == "errand"
	var est := ""
	if errand and op.get("estimate") != null:
		est = " · projected about $%.2f (%s; an estimate from API prices)" % [float(op["estimate"]), "average of %d" % op["estimate_runs"] if op.get("estimate_runs") else "starting guess"]
	_status.text = "%s · %s" % [kind_label(op), op.get("file", "")]
	_body.add_child(_note(str(op.get("summary", "")) + est))
	var diff := RichTextLabel.new()
	diff.bbcode_enabled = true
	diff.fit_content = true
	diff.selection_enabled = true
	diff.text = diff_bbcode(op)
	diff.add_theme_color_override("default_color", Color("#d8cfc0"))
	_body.add_child(diff)
	if op.get("stale", false):
		_body.add_child(_note("This change no longer applies. Reject it and ask Tally again."))
	var row := HBoxContainer.new()
	var approve := _button("Run now" if errand else "Approve and write", func(): _decide(id, "approve", "now"))
	approve.disabled = op.get("stale", false)
	row.add_child(approve)
	if errand:
		var later := _button("When there's room", func(): _decide(id, "approve", "room"))
		later.disabled = op.get("stale", false)
		row.add_child(later)
	row.add_child(_button("Reject", func(): _decide(id, "reject", "now")))
	row.add_child(_button("Back", func(): _open_id = ""; refresh()))
	_body.add_child(row)


func _decide(id: String, action: String, when: String) -> void:
	var res: Dictionary = await Backend.request("POST", "/api/pending/%s/%s" % [id, action], {"when": when})
	if res["status"] == 200 and res["body"].get("ok", false):
		logged.emit(("You sign the ledger. " + str(res["body"].get("message", ""))) if action == "approve" else "You strike the entry out. Nothing was written.")
		_open_id = ""
	else:
		var err := str(res["body"].get("error", "no answer"))
		logged.emit("The ledger would not take that: " + err)
	refresh()


func _clear() -> void:
	for c in _body.get_children():
		c.queue_free()


func _note(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Color("#a89a78"))
	return l


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_press)
	return b
