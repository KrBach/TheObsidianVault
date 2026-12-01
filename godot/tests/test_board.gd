extends "res://tests/test_case.gd"
## ui/board.gd's pure parts and ui/markdown.gd, on the recorded board (tests/api_examples/board.json).

const Board := preload("res://ui/board.gd")
const Markdown := preload("res://ui/markdown.gd")


func items() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/board.json")))["body"]["items"]


func test_rows_read_as_in_the_browser() -> void:
	var q: Dictionary = items().filter(func(i): return i["kind"] == "queue")[0]
	eq(Board.row_text(q), "queue · Errand queue — 0 running · 0 scheduled", "no date for the queue")
	var link: Dictionary = items().filter(func(i): return i["kind"] == "link")[0]
	check(Board.row_text(link).begins_with("link · The vault's map — A link Tally pinned. · "), Board.row_text(link))
	eq(Board.row_text({"kind": "report", "title": "Lamps", "where": "errand · research", "status": "running"}), "errand · Lamps — errand · research · running")
	eq(Board.row_text({"kind": "report", "title": "Lamps", "where": "errand · research", "status": "done"}), "errand · Lamps — errand · research", "done says nothing")


func test_a_report_page_has_its_head_result_and_brief() -> void:
	var md := Board.report_markdown({"kind": "code", "title": "Fix the bell", "status": "done", "result": "Fixed.",
			"branch": "errand/abc", "commits": ["a", "b"], "cost_line": "$0.40 of $1.00", "brief": "Make the bell ring."})
	check("**Errand (code):** Fix the bell" in md, md)
	check("**Branch:** `errand/abc` (2 commits)" in md, "branch and commits")
	check("**Cost:** $0.40 of $1.00" in md, "the cost line")
	check(md.ends_with("Fixed.\n\n# Brief\nMake the bell ring."), "result, then the brief")
	check("_Still running._" in Board.report_markdown({"status": "running", "brief": ""}), "running")
	check("$1.25 (Claude Code's own figure)" in Board.report_markdown({"status": "done", "cost_usd": 1.25, "brief": ""}), "cost without a line")


func test_markdown_becomes_bbcode() -> void:
	var bb := Markdown.to_bbcode("# Reading lamps\n\nTwo **warm** lamps:\n\n- The *brass* one\n- `2700 K`\n\nSee [the shop](https://example.com).")
	check("[b][color=#f0b43a]Reading lamps[/color][/b]" in bb, "a heading")
	check("Two [b]warm[/b] lamps:" in bb, "bold")
	check("• The [i]brass[/i] one" in bb, "a list with italics")
	check("[code]2700 K[/code]" in bb, "code")
	check("[url=https://example.com]the shop[/url]" in bb, "a link")


func test_a_png_from_the_board_is_shown_with_a_size() -> void:
	var view := Board.image_view(preload("res://tests/sample_png.gd").cushion())
	check(view is TextureRect, "a PNG becomes a picture, not a note")
	var tr := view as TextureRect
	eq(tr.texture.get_size(), Vector2(32, 24), "the texture holds the PNG")
	# the bug: the picture was laid out 0 px tall, so the paper looked empty
	eq(tr.get_combined_minimum_size(), Vector2(426, 320), "scaled up to fit the panel, keeping its shape")
	view.free()


func test_pictures_fit_the_panel() -> void:
	eq(Board.fit_size(Vector2(1160, 200)), Vector2(580, 100), "a wide one shrinks to the width")
	eq(Board.fit_size(Vector2(100, 1000)), Vector2(32, 320), "a tall one to the height")
	eq(Board.fit_size(Vector2(0, 10)), Vector2.ZERO)


func test_what_cannot_be_read_says_so() -> void:
	for bytes in [PackedByteArray(), "# not a picture".to_utf8_buffer(), "GIF89a....".to_utf8_buffer()]:
		var view := Board.image_view(bytes)
		check(view is Label, "a note, not an empty paper")
		view.free()
	var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
	check(Board.load_image(img.save_jpg_to_buffer()) != null, "a JPEG loads")
	check(Board.load_image(img.save_webp_to_buffer()) != null, "a WebP loads")


func test_square_brackets_stay_text() -> void:
	eq(Markdown.inline("a [b] c"), "a [lb]b] c")
	check(not "[url" in Markdown.inline("[x](javascript:alert(1))"), "only http(s) links become links")
