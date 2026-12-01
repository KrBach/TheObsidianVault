extends RefCounted
## A small pixel-art cushion, encoded as real PNG bytes: what the board gets from /api/board/file/<id>
## for a picture in "Claude outputs" (tests/test_board.gd and the board_image scenario).

const W := 32
const H := 24


static func cushion() -> PackedByteArray:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var dark := Color8(58, 20, 24)
	var red := Color8(150, 40, 48)
	var light := Color8(196, 84, 80)
	var gold := Color8(240, 180, 58)
	for y in range(3, H - 3):
		for x in range(2, W - 2):
			var c := red
			if x == 2 or x == W - 3 or y == 3 or y == H - 4:
				c = dark
			elif (x + y) % 7 == 0 or (y < 8 and x < 12):
				c = light
			if (x - W / 2) * (x - W / 2) + (y - H / 2) * (y - H / 2) <= 4:
				c = gold  # the button
			img.set_pixel(x, y, c)
	for p in [Vector2i(1, 2), Vector2i(W - 2, 2), Vector2i(1, H - 3), Vector2i(W - 2, H - 3)]:
		img.set_pixelv(p, gold)  # tassels
	return img.save_png_to_buffer()
