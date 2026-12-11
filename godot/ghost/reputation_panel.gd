extends PanelContainer
## The reputation panel (godot-plan.md "Reputation test bench", step 8): sliders for where you stand,
## each faction's standing, and the ghost's person's regard and familiarity; preset scenarios; and a
## live preview of what the ghost would say about you now, and why. Every change applies at once and is
## saved (ghost_bench.gd). Opened from the ghost's right-click menu or the console's `panel`.

signal closed

const AXES := [["law", "Lawful ↔ chaotic", -1.0, 1.0], ["good", "Beneficent ↔ maleficent", -1.0, 1.0],
	["nature", "Nature", 0.0, 1.0], ["industry", "Industry", 0.0, 1.0], ["magic", "Magic", 0.0, 1.0]]

var bench  # ghost_bench.gd
var preview: RichTextLabel
var _sliders: Dictionary = {}  # key -> HSlider ("coord:law", "faction:grove", "regard", "familiar")
var _quiet := false  # while sliders are being set from the state, their signals change nothing


func _init(ghost_bench = null) -> void:
	bench = ghost_bench
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.08, 0.96)
	style.border_color = Color("#a89a78")
	style.set_border_width_all(1)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	custom_minimum_size = Vector2(720, 0)


func _ready() -> void:
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	_sliders.clear()
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(330, 0)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	cols.add_child(right)
	var outer := VBoxContainer.new()
	var top := HBoxContainer.new()
	var head := Label.new()
	head.text = "Reputation: the ghost test bench"
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(head)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func(): closed.emit())
	top.add_child(close)
	outer.add_child(top)
	outer.add_child(cols)
	add_child(outer)

	_section(left, "Where you stand")
	for a in AXES:
		_slider(left, "coord:" + a[0], a[1], a[2], a[3], 0.01)
	_section(left, "Factions")
	for f in bench.rep.factions:
		_slider(left, "faction:" + f, str(bench.rep.factions[f].get("name", f)).capitalize(), -100, 100, 1)
	var who: String = bench.person()
	_section(left, "%s" % str(bench.rep.people.get(who, {}).get("name", who)).capitalize())
	_slider(left, "regard", "Own regard", -100, 100, 1)
	_slider(left, "familiar", "Times met (familiarity)", 0, 10, 1)

	_section(right, "Presets")
	var presets := HFlowContainer.new()
	for name in bench.preset_names(bench.content_dir):
		var b := Button.new()
		b.text = name
		b.pressed.connect(func(): bench.apply_preset(name); refresh())
		presets.add_child(b)
	var reset := Button.new()
	reset.text = "reset everything"
	reset.pressed.connect(func(): bench.reset(); refresh())
	presets.add_child(reset)
	right.add_child(presets)
	_section(right, "What the ghost would say now")
	preview = RichTextLabel.new()
	preview.bbcode_enabled = true
	preview.fit_content = true
	preview.custom_minimum_size = Vector2(340, 260)
	preview.add_theme_font_size_override("normal_font_size", 13)
	right.add_child(preview)
	refresh()


func _section(box: VBoxContainer, title: String) -> void:
	var l := Label.new()
	l.text = title
	l.add_theme_color_override("font_color", Color("#a89a78"))
	box.add_child(l)


func _slider(box: VBoxContainer, key: String, label: String, lo: float, hi: float, step: float) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(170, 0)
	l.add_theme_font_size_override("font_size", 12)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size = Vector2(110, 0)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(v): _changed(key, v))
	row.add_child(s)
	var n := Label.new()
	n.name = "value"
	n.custom_minimum_size = Vector2(44, 0)
	n.add_theme_font_size_override("font_size", 12)
	row.add_child(n)
	box.add_child(row)
	_sliders[key] = s


## A slider moved: set that number in the bench (and save), then show what follows.
func _changed(key: String, v: float) -> void:
	if _quiet:
		return
	if key.begins_with("coord:"):
		bench.rep.set_coord({key.substr(6): v})
	elif key.begins_with("faction:"):
		bench.rep.set_standing(key.substr(8), v)
	elif key == "regard":
		bench.rep.set_regard(bench.person(), v)
	elif key == "familiar":
		bench.set_familiar(bench.person(), int(v))
	bench.quests.refresh()
	bench.save_state()
	refresh()


## Sliders from the state (the camps renormalise, so they move together), and the preview.
func refresh() -> void:
	_quiet = true
	var rep = bench.rep
	var who: String = bench.person()
	for key in _sliders:
		var v := 0.0
		if key.begins_with("coord:"):
			v = float(rep.coord[key.substr(6)])
		elif key.begins_with("faction:"):
			v = float(rep.standing[key.substr(8)])
		elif key == "regard":
			v = float(rep.regard.get(who, 0.0))
		elif key == "familiar":
			v = float(rep.ledger.get(who, []).size())
		_sliders[key].value = v
		var lbl: Label = _sliders[key].get_parent().get_node("value")
		lbl.text = ("%.2f" % v) if key.begins_with("coord:") else ("%d" % roundi(v))
	_quiet = false
	if preview:
		preview.text = preview_text()


## The preview: the title, how the ghost's person sees you and why, what they've heard, and what they
## would say to a greeting and to asking about yourself (dry runs: nothing changes).
func preview_text() -> String:
	var rep = bench.rep
	var who: String = bench.person()
	var w: Dictionary = rep.why_person(who)
	var lines := PackedStringArray()
	lines.append("You are a [color=#e8d8a8]%s[/color]." % rep.title_text())
	lines.append("%s sees you at [color=#e8d8a8]%.1f[/color]: %d%% own regard (%.1f), %d%% %s's standing (%.1f)." % [
		str(rep.people.get(who, {}).get("name", who)).capitalize(), w["view"], roundi(w["familiarity"] * 100), w["regard"],
		roundi((1.0 - w["familiarity"]) * 100), w["faction"] if w["faction"] != "" else "no faction", w["standing"]])
	lines.append("Heard: [color=#e8d8a8]%s[/color]" % rep.hearsay(who))
	lines.append("")
	for line in ["hello", "what have you heard about me?", "any work?"]:
		lines.append("> %s" % line)
		lines.append("[color=#cfe8cf]%s[/color]" % str(bench.dry_say(line)["reply"]).replace("[", "[lb]"))
	var gate: Dictionary = bench.quests.why("mason.hammer") if bench.quests.defs.has("mason.hammer") else {}
	if not gate.is_empty():
		lines.append("")
		lines.append("The hammer quest is [color=#e8d8a8]%s[/color]." % gate["state"])
	return "\n".join(lines)
