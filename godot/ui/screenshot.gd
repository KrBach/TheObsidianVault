extends RefCounted
## Tally's take_screenshot (obsidian_vault/screenshot.py), the client's half: pictures from the game's own
## viewport only (never the desktop, so no other window can reach Tally), at the 960x540 base picture or
## a crop of it, side by side in one strip when asked. main.gd asks the server once a second and does the
## waiting between frames; these are the parts that need no scene.

const BASE := Vector2i(960, 540)
const BOX := Vector2i(200, 200)  # a crop round a figure or a cell: the figure and a little room round it


## The game's picture from a viewport image: the 960x540 content cut out of the window (an integer-scaled
## window has dark bars round it) and brought down to the base size, as RGBA8.
static func base_picture(img: Image, final_transform: Transform2D) -> Image:
	var s := final_transform.get_scale()
	var at := Vector2i(final_transform.origin.round())
	var size := Vector2i((Vector2(BASE) * s).round())
	var region := Rect2i(at, size).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	var out := img.get_region(region) if region.size != img.get_size() else img.duplicate() as Image
	out.convert(Image.FORMAT_RGBA8)
	if out.get_size() != BASE:
		out.resize(BASE.x, BASE.y, Image.INTERPOLATE_NEAREST)
	return out


## A box of `size` centred on `centre`, moved (not shrunk) to stay inside the picture.
static func box_round(centre: Vector2, size: Vector2i = BOX, bounds: Vector2i = BASE) -> Rect2i:
	var w := mini(size.x, bounds.x)
	var h := mini(size.y, bounds.y)
	var x := clampi(roundi(centre.x - w / 2.0), 0, bounds.x - w)
	var y := clampi(roundi(centre.y - h / 2.0), 0, bounds.y - h)
	return Rect2i(x, y, w, h)


## The middle 1/zoom of a crop (Tally's zoom, 9 Dec): shown at the crop's size, so a closer look costs
## the same. Zoom 1 or less is the crop itself.
static func zoom_box(crop: Rect2i, zoom: int) -> Rect2i:
	if zoom <= 1:
		return crop
	var w := maxi(1, crop.size.x / zoom)
	var h := maxi(1, crop.size.y / zoom)
	return Rect2i(crop.position.x + (crop.size.x - w) / 2, crop.position.y + (crop.size.y - h) / 2, w, h)


## Pictures side by side, left to right, with a 2 px dark gap so the frames read as separate.
static func strip(images: Array) -> Image:
	if images.size() == 1:
		return images[0]
	var w := 0
	var h := 0
	for img in images:
		w += (img as Image).get_width()
		h = maxi(h, (img as Image).get_height())
	w += 2 * (images.size() - 1)
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.05, 0.04, 0.07))
	var x := 0
	for img in images:
		var i := img as Image
		out.blit_rect(i, Rect2i(Vector2i.ZERO, i.get_size()), Vector2i(x, 0))
		x += i.get_width() + 2
	return out


## Which way a point off the picture lies, in screen words: "up and to the right", "below"...
static func direction(p: Vector2, bounds: Vector2i = BASE) -> String:
	var v := "above" if p.y < 0 else ("below" if p.y > bounds.y else "")
	var h := "left" if p.x < 0 else ("right" if p.x > bounds.x else "")
	if v != "" and h != "":
		return "%s and to the %s" % [v, h]
	return v if v != "" else ("to the " + h if h != "" else "in view")


## A focus that names a cell ("12,7" or "12,7,1"): [x, y, level or -1], or [] when it is not one.
static func cell_of(focus: String) -> Array:
	var parts := focus.split(",")
	if parts.size() < 2 or parts.size() > 3:
		return []
	for p in parts:
		if not p.strip_edges().is_valid_int():
			return []
	return [int(parts[0]), int(parts[1]), int(parts[2]) if parts.size() == 3 else -1]
