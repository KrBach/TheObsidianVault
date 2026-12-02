extends PanelContainer
## The notice board: errand reports, pages from the vault's "Claude outputs" folder, and links Tally
## pins (after the old browser client's board.js). Read-only: a list, and a page per item. Opened with B, from the
## right-click menu on the board in the Entrance Hall, or the flag at the top right. Talks to the
## server only through Backend (/api/board, /api/board/report/<id>, /api/board/file/<id>, /api/queue).
##
## Unlike the browser, HTML pages are not shown here (Godot has no sandboxed web view): the board
## says to open them in the browser game.

const Markdown := preload("res://ui/markdown.gd")
const LABEL := {"link": "link", "report": "errand", "note": "note", "image": "image", "page": "page", "queue": "queue"}

signal closed
signal logged(text: String)  # a line for the dialogue's log
signal count_changed(n: int)
signal errand_out(e: Dictionary)  # an errand started: the imp runs out with it (denizens.js)
signal errand_back(e: Dictionary)  # an errand came back: the imp brings the report in

var items := []
var _title: Label
var _status: Label
var _body: VBoxContainer
var _known := {}  # errand id -> last status seen, to announce finished errands once


func _init() -> void:
	custom_minimum_size = Vector2(620, 420)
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
	_title = Label.new()
	_title.text = "The Notice Board"
	_title.add_theme_color_override("font_color", Color("#f0b43a"))
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.clip_text = true
	head.add_child(_title)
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


## "12 Nov 14:05" from a unix time, or "".
static func when(t: float) -> String:
	if t <= 0:
		return ""
	var d := Time.get_datetime_dict_from_unix_time(int(t + Time.get_time_zone_from_system()["bias"] * 60))
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%d %s %02d:%02d" % [d["day"], MONTHS[d["month"] - 1], d["hour"], d["minute"]]


## One row of the list: "errand · Compare two lamps — errand · research · running · 12 Nov 14:05".
static func row_text(it: Dictionary) -> String:
	var status := " · %s" % it.get("status", "") if it.get("kind") == "report" and it.get("status") != "done" else ""
	var stamp := " · %s" % when(float(it.get("updated", 0))) if float(it.get("updated", 0)) > 0 else ""
	return "%s · %s — %s%s%s" % [LABEL.get(it.get("kind", ""), it.get("kind", "")), it.get("title", ""), it.get("where", ""), status, stamp]


## An errand's report page, as the browser builds it (board.js show).
static func report_markdown(r: Dictionary) -> String:
	var head := ["**Errand (%s):** %s" % [r.get("kind", ""), r.get("title", "")], "**Status:** %s" % r.get("status", "")]
	if str(r.get("branch", "") if r.get("branch") != null else "") != "":
		var commits: Array = r["commits"] if r.get("commits") is Array else []
		head.append("**Branch:** `%s`%s" % [r["branch"], " (%d commit%s)" % [commits.size(), "" if commits.size() == 1 else "s"] if not commits.is_empty() else ""])
	if str(r.get("cost_line", "") if r.get("cost_line") != null else "") != "":
		head.append("**Cost:** %s" % r["cost_line"])
	elif r.get("cost_usd") != null:
		head.append("**Cost:** $%.2f (Claude Code's own figure)" % float(r["cost_usd"]))
	var body := "_Still running._" if r.get("status") == "running" else "_Scheduled: waiting for room in the queue._" if r.get("status") == "scheduled" else (str(r["result"]) if r.get("result") else "(no report)")
	return "%s\n\n%s\n\n# Brief\n%s" % ["\n".join(head), body, r.get("brief", "")]


## The board's width for a picture, and the most height it may take (the panel's scroll area).
const IMAGE_BOX := Vector2(580, 320)


## A picture's bytes as an Image, by its signature (PNG, JPEG, WebP), or null. GIF and SVG come back
## null: Godot cannot load them from bytes at run time.
static func load_image(bytes: PackedByteArray) -> Image:
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes.size() >= 8 and bytes.slice(0, 8) == PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]):
		err = img.load_png_from_buffer(bytes)
	elif bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8 and bytes[2] == 0xFF:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.size() >= 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = img.load_webp_from_buffer(bytes)
	return img if err == OK and not img.is_empty() else null


## The size a picture is drawn at: as large as fits IMAGE_BOX, keeping its shape (small pixel art is
## scaled up; large pictures shrink to the panel, as the browser board's max-width does).
static func fit_size(src: Vector2, box: Vector2 = IMAGE_BOX) -> Vector2:
	if src.x <= 0 or src.y <= 0:
		return Vector2.ZERO
	var s := minf(box.x / src.x, box.y / src.y)
	return Vector2(floorf(src.x * s), floorf(src.y * s))


## A picture for the board: the image fitted to the panel, or a note when it can't be shown here.
## (Before this, the TextureRect used EXPAND_FIT_WIDTH_PROPORTIONAL with no minimum height: it was
## laid out 0 px tall, so the paper looked empty.)
static func image_view(bytes: PackedByteArray) -> Control:
	var img := load_image(bytes)
	if img == null:
		var l := Label.new()
		l.text = "This picture can't be shown here; open it in the browser game."
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_color_override("font_color", Color("#a89a78"))
		return l
	var tr := TextureRect.new()
	tr.texture = ImageTexture.create_from_image(img)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST  # pixel art stays crisp
	tr.custom_minimum_size = fit_size(Vector2(img.get_width(), img.get_height()))
	tr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return tr


## Fetch the board again and show the list.
func refresh() -> void:
	var res: Dictionary = await Backend.request("GET", "/api/board")
	items = res["body"].get("items", []) if res["status"] == 200 and res["body"] is Dictionary else []
	count_changed.emit(items.size())
	_show_list()


func _show_list() -> void:
	_clear()
	_title.text = "The Notice Board"
	_status.text = "The board is bare. Errand reports, files in 'Claude outputs' and links Tally pins appear here." if items.is_empty() else "Choose something to read it."
	for it in items:
		var b := _button(row_text(it), func(): show_item(it))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		_body.add_child(b)


## One item's page, with a way back to the list.
func show_item(it: Dictionary) -> void:
	_clear()
	_title.text = str(it.get("title", ""))
	_status.text = ""
	_body.add_child(_button("Back to the board", _show_list))
	match str(it.get("kind", "")):
		"link":
			_body.add_child(_note(str(it.get("where", "")) if str(it.get("where", "")) != "" else "A pinned link. It opens in your web browser."))
			var url := str(it.get("url", ""))
			if url.begins_with("https://"):
				_body.add_child(_button(url, func(): OS.shell_open(url)))
		"image":
			_body.add_child(image_view(await Backend.get_bytes("/api/board/file/%s" % it["id"])))
		"page":
			_body.add_child(_note("A web page (%s). Pages run only in the browser game's sandbox for now: open the board there to see it." % it.get("where", "")))
		"queue":  # read-only here: the order is set in the ledger (P)
			var q: Dictionary = await Backend.request("GET", "/api/queue")
			var text := str(q["body"].get("text", "")) if q["status"] == 200 and q["body"] is Dictionary else "The queue did not answer."
			_body.add_child(_text("# Errand queue\n\n%s\n\n_Approve, reorder or start errands in the ledger (P)._" % "\n\n".join(text.split("\n"))))
		"report":
			var r: Dictionary = await Backend.request("GET", "/api/board/report/%s" % it["id"])
			if r["status"] != 200 or not r["body"] is Dictionary:
				_body.add_child(_note("Could not open it (%s)." % r["status"]))
				return
			_body.add_child(_text(report_markdown(r["body"])))
		_:
			var bytes := await Backend.get_bytes("/api/board/file/%s" % it["id"])
			_body.add_child(_text(bytes.get_string_from_utf8()) if not bytes.is_empty() else _note("Could not open it."))


## A picture's page from bytes already in hand (the board_image scenario; show_item fetches them).
func show_picture(title: String, bytes: PackedByteArray) -> void:
	_clear()
	_title.text = title
	_status.text = ""
	_body.add_child(_button("Back to the board", _show_list))
	_body.add_child(image_view(bytes))


## Look at the errands: announce the ones that came back since the last look (board.js checkErrands).
func check_errands() -> void:
	var res: Dictionary = await Backend.request("GET", "/api/errands")
	if res["status"] != 200 or not res["body"] is Dictionary:
		return
	for e in res["body"].get("errands", []):
		var before = _known.get(e["id"])
		# newly approved (not on the first look), or a scheduled one the queue just started (board.js)
		if e["status"] == "running" and ((before == null and not _known.is_empty()) or before == "scheduled"):
			errand_out.emit(e)
		if before == "running" and e["status"] != "running":
			errand_back.emit(e)
			logged.emit(("The errand \"%s\" is done. Its report is on the notice board (B)." if e["status"] == "done"
					else "The errand \"%s\" failed. The imp's report is on the notice board (B).") % e.get("title", ""))
		_known[e["id"]] = e["status"]


func _clear() -> void:
	for c in _body.get_children():
		c.queue_free()


func _text(md: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.selection_enabled = true
	r.text = Markdown.to_bbcode(md)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.meta_clicked.connect(_open_link)
	return r


## Links in a page open in the web browser; only http(s) ones.
func _open_link(meta) -> void:
	var url := str(meta)
	if url.begins_with("https://") or url.begins_with("http://"):
		OS.shell_open(url)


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
