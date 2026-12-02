extends PanelContainer
## One of Tally's paintings, opened large (Kristian, 2 Dec): the picture enlarged in whole steps so its
## pixels stay sharp, its caption and the day it was painted. Esc, a click or any key closes it
## (main.gd open_painting).

const MAX_SIDE := 400.0  # the picture's longest side on screen, at most


func _init() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.015, 0.035, 0.97)
	style.border_color = Color("#c9a24a")
	style.set_border_width_all(2)
	style.set_content_margin_all(16)
	add_theme_stylebox_override("panel", style)


## How many times larger the picture is drawn: whole steps, the largest that fits MAX_SIDE (at least 1).
static func scale_for(size: Vector2) -> int:
	var side := maxf(size.x, size.y)
	return maxi(1, int(floor(MAX_SIDE / side))) if side > 0 else 1


func show_painting(tex: Texture2D, caption: String, date: String) -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(box)
	if tex:
		var pic := TextureRect.new()
		pic.texture = tex
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = tex.get_size() * scale_for(tex.get_size())
		pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(pic)
	else:
		var none := Label.new()
		none.text = "(the picture has not come from the server yet)"
		box.add_child(none)
	var head := Label.new()
	head.text = "'%s'" % caption
	head.add_theme_color_override("font_color", Color("#e8c060"))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.custom_minimum_size = Vector2(360, 0)
	box.add_child(head)
	var when := Label.new()
	when.text = "Painted by Tally, %s" % date
	when.add_theme_color_override("font_color", Color("#a89a78"))
	when.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(when)
