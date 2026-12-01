extends "res://tests/test_case.gd"
## ui/game_menu.gd's entries and what the closed screen says after quitting (main.gd quit_text).

const GameMenu := preload("res://ui/game_menu.gd")
const Main := preload("res://main.gd")


func test_the_talk_font_is_crisp_at_every_window_scale() -> void:
	eq([1, 2, 3, 4, 5, 6].map(func(s): return Main.talk_font_size(s)), [16, 8, 16, 12, 16, 8])
	for s in range(1, 9):
		eq((Main.talk_font_size(s) * s) % 16, 0, "Alagard's 16 px grid on whole screen pixels at %dx" % s)


func test_the_browser_entries_in_its_order() -> void:
	var labels: Array = GameMenu.ENTRIES.map(func(e): return e[1])
	eq(labels, ["tall", "new", "board", "ledger", "character", "settings", "logout", "quit", "testroom"])
	eq(GameMenu.enabled_actions(), ["tall", "new", "board", "ledger", "quit"], "only what the Godot client can do")
	for e in GameMenu.ENTRIES:
		check(e[2] or str(e[3]) != "", "a greyed-out entry says why: %s" % e[0])


func test_the_closed_screen_says_what_tally_left() -> void:
	eq(Main.quit_text({"closed": true, "handoff": "x", "said": "Until tomorrow."}),
		"Tally: “Until tomorrow.”\n\nTally left a handoff for next time.\n\nThe game has stopped.")
	eq(Main.quit_text({"closed": false}), "There was no conversation to close.\n\nThe game has stopped.")
	eq(Main.quit_text({"closed": true, "error": "timeout"}), "Tally could not finish a new handoff (timeout); the last one is kept.\n\nThe game has stopped.")
