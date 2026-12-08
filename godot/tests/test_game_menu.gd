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
	eq(labels, ["tall", "new", "board", "ledger", "character", "settings", "quit", "testroom", "scale", "debug"])
	eq(GameMenu.enabled_actions(), ["tall", "new", "board", "ledger", "character", "settings", "quit", "testroom", "scale", "debug"], "only what the Godot client can do")
	for e in GameMenu.ENTRIES:
		check(e[2] or str(e[3]) != "", "a greyed-out entry says why: %s" % e[0])


func test_the_quit_warning_lists_the_running_errands() -> void:
	var QuitDialog := preload("res://ui/quit_dialog.gd")
	var one := QuitDialog.text_for([{"id": "d81685fefd", "title": "Board images"}])
	check(one.begins_with("• Board images (d81685fefd)\n"), one)
	check("the errand is lost" in one, "Quit now says the errand is lost")
	check("until it is finished" in one, one)
	var two := QuitDialog.text_for([{"id": "a", "title": "A"}, {"id": "b", "title": "B"}])
	check(two.begins_with("• A (a)\n• B (b)\n"), two)
	check("stops them" in two and "until they are finished" in two, two)
	var d = QuitDialog.new()
	d.show_running([{"id": "a", "title": "A"}])
	var labels := []
	for b in d.find_children("*", "Button", true, false):
		labels.append(b.text)
	eq(labels, ["Keep playing", "Quit now", "Quit when done"], "Keep playing first, the default")
	d.free()


func test_the_closed_screen_says_what_tally_left() -> void:
	eq(Main.quit_text({"closed": true, "handoff": "x", "said": "Until tomorrow."}),
		"Tally: “Until tomorrow.”\n\nTally left a handoff for next time.\n\nThe game has stopped.")
	eq(Main.quit_text({"closed": false}), "There was no conversation to close.\n\nThe game has stopped.")
	eq(Main.quit_text({"closed": true, "error": "timeout"}), "Tally could not finish a new handoff (timeout); the last one is kept.\n\nThe game has stopped.")


func test_the_debug_readout_says_its_numbers_in_short_lines() -> void:
	var t: String = preload("res://ui/perf_readout.gd").text_for({"fps": 30, "frame_ms": 12.34, "redraws": 30, "draw_ms": 4.0,
		"light_ms": 3.2, "standing_ms": 2.5, "cells": 1043, "lights": 12, "slices": 7, "draw_calls": 210, "nodes": 180,
		"objects": 5000, "mem_mb": 120.4, "vram_mb": 80.0, "disk_gb": 210.0})
	eq(t.split("\n").size(), 5)
	check(t.begins_with("30 fps  process 12.3 ms (drawing in it)  redraws 30/s"), t)
	check("light 3.2" in t and "1043 cells" in t and "memory 120 MB" in t and "disk free 210 GB" in t, t)


func test_the_front_door_asks_leave_or_stay() -> void:
	var m = GameMenu.new()
	m.ask_leave()
	var labels := []
	var got := []
	m.chosen.connect(func(a): got.append(a))
	for b in m.find_children("*", "Button", true, false):
		labels.append(b.text)
		b.pressed.emit()
	eq(labels, ["Leave", "Stay"])
	eq(got, ["door_leave", "door_stay"])
	m.free()
