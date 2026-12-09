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
