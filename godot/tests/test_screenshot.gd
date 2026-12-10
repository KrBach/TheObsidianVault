extends "res://tests/test_case.gd"
## ui/screenshot.gd: Tally's pictures come from the game's own picture, at the base size, cropped and
## laid side by side as asked.

const Screenshot := preload("res://ui/screenshot.gd")


func test_a_doubled_window_with_bars_comes_down_to_the_base_picture() -> void:
	var win := Image.create(2000, 1120, false, Image.FORMAT_RGB8)
	win.fill(Color.BLACK)  # the bars
	win.fill_rect(Rect2i(40, 20, 1920, 1080), Color(0.5, 0.2, 0.1))  # the game, scaled x2, 40 px in
	var t := Transform2D(0.0, Vector2(2, 2), 0.0, Vector2(40, 20))
	var img := Screenshot.base_picture(win, t)
	eq(img.get_size(), Vector2i(960, 540), "the base size")
	eq(img.get_format(), Image.FORMAT_RGBA8, "one format, so frames can be laid side by side")
	check(img.get_pixel(0, 0).r > 0.45, "no bar left at the corner")
	check(img.get_pixel(959, 539).r > 0.45, "nor at the far corner")


func test_a_crop_stays_inside_the_picture_and_keeps_its_size() -> void:
	eq(Screenshot.box_round(Vector2(480, 270)), Rect2i(380, 170, 200, 200), "centred")
	eq(Screenshot.box_round(Vector2(10, 10)), Rect2i(0, 0, 200, 200), "moved in at the top left")
	eq(Screenshot.box_round(Vector2(955, 535)), Rect2i(760, 340, 200, 200), "and at the bottom right")


func test_frames_side_by_side_with_a_gap() -> void:
	var a := Image.create(10, 8, false, Image.FORMAT_RGBA8)
	a.fill(Color.RED)
	var b := Image.create(10, 8, false, Image.FORMAT_RGBA8)
	b.fill(Color.BLUE)
	var s := Screenshot.strip([a, b, a])
	eq(s.get_size(), Vector2i(34, 8), "three of 10 and two gaps of 2")
	eq(s.get_pixel(12, 0), Color.BLUE, "the second frame after the gap")
	check(s.get_pixel(10, 0) != Color.RED and s.get_pixel(10, 0) != Color.BLUE, "the gap is dark")
	eq(Screenshot.strip([a]), a, "one frame is just the frame")


func test_a_cell_focus() -> void:
	eq(Screenshot.cell_of("12,7"), [12, 7, -1], "x,y")
	eq(Screenshot.cell_of("12,7,1"), [12, 7, 1], "x,y,level")
	eq(Screenshot.cell_of("tally"), [], "a name is not a cell")
	eq(Screenshot.cell_of("1,a"), [], "nor letters")


func test_which_way_an_off_screen_figure_is() -> void:
	eq(Screenshot.direction(Vector2(1200, -40)), "above and to the right", "up and right")
	eq(Screenshot.direction(Vector2(-5, 300)), "to the left", "left")
	eq(Screenshot.direction(Vector2(400, 700)), "below", "below")


func test_zoom_takes_the_middle_of_the_crop() -> void:
	var crop := Rect2i(100, 50, 200, 200)
	eq(Screenshot.zoom_box(crop, 1), crop, "zoom 1 is the crop")
	eq(Screenshot.zoom_box(crop, 2), Rect2i(150, 100, 100, 100), "zoom 2: the middle half")
	eq(Screenshot.zoom_box(crop, 4), Rect2i(175, 125, 50, 50), "zoom 4: the middle quarter")


func test_a_zoomed_crop_is_the_middle_pixel_for_pixel() -> void:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	for y in 4:
		for x in 4:
			img.set_pixel(x, y, Color(x / 4.0, y / 4.0, 0.5))
	var crop := Rect2i(0, 0, 4, 4)
	var z := img.get_region(Screenshot.zoom_box(crop, 2))  # the middle 2x2, as main.gd takes it
	z.resize(crop.size.x, crop.size.y, Image.INTERPOLATE_NEAREST)
	eq(z.get_size(), Vector2i(4, 4), "the crop's size again")
	for y in 4:
		for x in 4:
			eq(z.get_pixel(x, y), img.get_pixel(1 + x / 2, 1 + y / 2), "pixel %d,%d is a 2x2 block of the middle" % [x, y])
