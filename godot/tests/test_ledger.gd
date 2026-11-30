extends "res://tests/test_case.gd"
## ui/ledger.gd's pure parts, on the recorded pending entries (tests/api_examples/pending.json).

const Ledger := preload("res://ui/ledger.gd")


func pending() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/pending.json")))["body"]["pending"]


func test_kinds_are_named_as_in_the_browser() -> void:
	eq(Ledger.kind_label({"kind": "errand"}), "errand")
	eq(Ledger.kind_label({"kind": "create"}), "new note")
	eq(Ledger.kind_label({"kind": "edit"}), "note edit")
	eq(Ledger.kind_label({"kind": "append", "section": "## For the coaching thread"}), "coaching line", "the real section name (ledger.py COACHING_SECTION)")
	eq(Ledger.kind_label({"kind": "append", "section": "## Log"}), "log line")


func test_a_note_diff_is_coloured_and_its_headers_dropped() -> void:
	var note: Dictionary = pending().filter(func(o): return o["kind"] == "create")[0]
	var bb := Ledger.diff_bbcode(note)
	check(not "+++" in bb and not "---" in bb, "no file headers")
	check("[color=#7ee08a]+# Sleep[/color]" in bb, "additions green: " + bb)


func test_an_errand_shows_its_brief_and_square_brackets_stay_text() -> void:
	var errand: Dictionary = pending().filter(func(o): return o["kind"] == "errand")[0]
	check("Compare two reading lamps" in Ledger.diff_bbcode(errand), "the errand's text")
	eq(Ledger.diff_bbcode({"kind": "errand", "diff": "a [b] c"}), "a [lb]b] c", "BBCode-looking text is shown as text")
