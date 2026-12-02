extends PanelContainer
## The Character window (owner only), after the old browser client's character.js: your name, your companion's name,
## your portrait, the time zone for log timestamps, and your password. Names and time zone go into the
## local settings file (outside the game's folder); the portrait and the password hash stay in the
## state folder. Talks to the server only through Backend (GET and POST /api/character).

const Board := preload("res://ui/board.gd")
const MAX_PORTRAIT := 3 * 1024 * 1024  # as the browser and character.py
const PREVIEW := Vector2(96, 96)

signal closed
signal saved(body: Dictionary)  # the server's answer: the names and time zone now in force

var _owner: LineEdit
var _companion: LineEdit
var _tz: LineEdit
var _old: LineEdit
var _new: LineEdit
var _new2: LineEdit
var _picture: TextureRect
var _no_picture: Label
var _msg: Label
var _dialog: FileDialog
var portrait = null  # a data URL waiting to be saved, "" to remove, null to leave as it is


func _init() -> void:
	custom_minimum_size = Vector2(560, 0)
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
	title.text = "Character"
	title.add_theme_color_override("font_color", Color("#f0b43a"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_button("Close", func(): closed.emit()))

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	outer.add_child(cols)
	var art := VBoxContainer.new()
	cols.add_child(art)
	var frame := PanelContainer.new()
	frame.custom_minimum_size = PREVIEW
	var fs := StyleBoxFlat.new()
	fs.bg_color = Color(0.08, 0.06, 0.04)
	fs.border_color = Color("#d9b060")
	fs.set_border_width_all(2)
	frame.add_theme_stylebox_override("panel", fs)
	art.add_child(frame)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.custom_minimum_size = PREVIEW
	frame.add_child(_picture)
	_no_picture = Label.new()
	_no_picture.text = "no portrait"
	_no_picture.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_no_picture.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_no_picture.add_theme_color_override("font_color", Color("#6a6078"))
	frame.add_child(_no_picture)
	art.add_child(_button("Choose a picture…", _choose))
	art.add_child(_button("Remove", func(): portrait = ""; show_picture(null)))

	var form := GridContainer.new()
	form.columns = 2
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(form)
	_owner = _field(form, "Your name", "")
	_companion = _field(form, "Companion's name", "")
	_tz = _field(form, "Time zone", "e.g. Europe/Copenhagen")
	_old = _field(form, "Password now", "only to change it", true)
	_new = _field(form, "New password", "", true)
	_new2 = _field(form, "New password again", "", true)

	var note := Label.new()
	note.text = "Names and time zone are saved at once in your local settings file, outside the game's folder, so updates keep them. The portrait and password stay in the game's state folder."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color("#8a8098"))
	outer.add_child(note)
	var foot := HBoxContainer.new()
	outer.add_child(foot)
	_msg = Label.new()
	_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.add_theme_color_override("font_color", Color("#e07a5f"))
	foot.add_child(_msg)
	foot.add_child(_button("Save", save))

	_dialog = FileDialog.new()
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.use_native_dialog = true
	_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
	_dialog.file_selected.connect(_picked)
	add_child(_dialog)


func _button(text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(f)
	return b


func _field(form: GridContainer, label: String, hint: String, secret: bool = false) -> LineEdit:
	var l := Label.new()
	l.text = label
	l.add_theme_color_override("font_color", Color("#a89a78"))
	form.add_child(l)
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.secret = secret
	e.custom_minimum_size = Vector2(280, 0)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(e)
	return e


## Fill the window from GET /api/character (browser: open()).
func open() -> void:
	_msg.text = ""
	portrait = null
	for e in [_old, _new, _new2]:
		e.text = ""
	var res := await Backend.request("GET", "/api/character")
	if res["status"] != 200 or not res["body"] is Dictionary:
		_msg.text = "Could not load the settings (%s)." % res["status"]
		return
	fill(res["body"])
	var src := str(res["body"].get("owner_portrait", ""))
	show_picture(Board.load_image(await Backend.get_bytes("/" + src)) if src != "" else null)
	_owner.grab_focus()


func fill(c: Dictionary) -> void:
	_owner.text = str(c.get("owner", ""))
	_companion.text = str(c.get("companion", ""))
	_tz.text = str(c.get("timezone", ""))


func show_picture(img: Image) -> void:
	_picture.texture = ImageTexture.create_from_image(img) if img != null else null
	_no_picture.visible = img == null


func _choose() -> void:
	_dialog.popup_centered_ratio(0.6)


func _picked(path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	var url := data_url(bytes)
	if url.begins_with("!"):
		_msg.text = url.substr(1)
		return
	portrait = url
	show_picture(Board.load_image(bytes))


## A picture's bytes as the data URL the server takes, or "!" and why not.
static func data_url(bytes: PackedByteArray) -> String:
	if bytes.size() > MAX_PORTRAIT:
		return "!That image is over 3 MB; pick a smaller one."
	var img := Board.load_image(bytes)
	if img == null:
		return "!That is not a PNG, JPEG or WebP picture."
	var kind := "png" if bytes[0] == 0x89 else ("jpeg" if bytes[0] == 0xFF else "webp")
	return "data:image/%s;base64,%s" % [kind, Marshalls.raw_to_base64(bytes)]


## What Save sends (browser: save()), or {"error": why} when the form can't go.
static func request_body(owner: String, companion: String, tz: String, picture, old_pw: String, new_pw: String, new_pw2: String) -> Dictionary:
	var body := {"owner": owner, "companion": companion, "timezone": tz.strip_edges()}
	if picture is String and picture != "":
		body["portrait"] = picture
	elif picture is String:
		body["portrait"] = ""
		body["remove_portrait"] = true
	if new_pw != "" or old_pw != "":
		if new_pw != new_pw2:
			return {"error": "The two new passwords differ."}
		body["old_password"] = old_pw
		body["new_password"] = new_pw
	return body


func save() -> void:
	_msg.text = ""
	var body := request_body(_owner.text, _companion.text, _tz.text, portrait, _old.text, _new.text, _new2.text)
	if body.has("error"):
		_msg.text = body["error"]
		return
	var res := await Backend.request("POST", "/api/character", body)
	var data = res["body"] if res["body"] is Dictionary else {}
	if res["status"] != 200 or not data.get("ok", false):
		_msg.text = str(data.get("error", "Could not save (%s)." % res["status"]))
		return
	portrait = null
	for e in [_old, _new, _new2]:
		e.text = ""
	saved.emit(data)
