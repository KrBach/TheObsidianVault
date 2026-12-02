extends Label
## Debug mode (Esc menu): small performance numbers in the top right corner, refreshed twice a second,
## and a line every 5 seconds in user://perf.log for sending to Builder. Off by default.
## world_view.gd fills `stats` on each redraw: light_us and draw_us (the map's own _draw: lighting and
## floors), standing_us (the furniture and figures, drawn in slices), cells and lights on screen.

const LOG_PATH := "user://perf.log"
const LOG_EVERY := 5.0

var view: Node2D  # world_view.gd
var _acc := 0.0
var _log_acc := 0.0
var _draws_was := 0
var _log: FileAccess


func _init() -> void:
	var mono := SystemFont.new()  # a plain small font: the game's pixel font is unreadable this small
	mono.font_names = PackedStringArray(["Menlo", "Monaco", "Consolas", "monospace"])
	add_theme_font_override("font", mono)
	add_theme_font_size_override("font_size", 9)
	add_theme_color_override("font_color", Color("#9fe0a0"))
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	add_theme_constant_override("outline_size", 3)
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -330
	offset_right = -10
	offset_top = 118


## What the readout says: one short line per subject. `s` holds the numbers (see sample()).
static func text_for(s: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("%d fps  process %.1f ms (drawing in it)  redraws %d/s" % [s.get("fps", 0), s.get("frame_ms", 0.0), s.get("redraws", 0)])
	lines.append("map %.1f ms (light %.1f)  things %.1f ms" % [s.get("draw_ms", 0.0), s.get("light_ms", 0.0), s.get("standing_ms", 0.0)])
	lines.append("%d cells  %d lights  %d slices" % [s.get("cells", 0), s.get("lights", 0), s.get("slices", 0)])
	lines.append("draw calls %d  nodes %d  objects %d" % [s.get("draw_calls", 0), s.get("nodes", 0), s.get("objects", 0)])
	lines.append("memory %.0f MB  video %.0f MB  disk free %.0f GB" % [s.get("mem_mb", 0.0), s.get("vram_mb", 0.0), s.get("disk_gb", 0.0)])
	return "\n".join(lines)


## The numbers right now. `redraws` is how many times the map redrew in the last `span` seconds.
func sample(span: float) -> Dictionary:
	var st: Dictionary = view.stats if view else {}
	var draws := int(st.get("draws", 0))
	var out := {
		"fps": int(Engine.get_frames_per_second()),
		"frame_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"redraws": int(round((draws - _draws_was) / maxf(span, 0.001))),
		"draw_ms": float(st.get("draw_us", 0)) / 1000.0,
		"light_ms": float(st.get("light_us", 0)) / 1000.0,
		"standing_ms": float(st.get("standing_us", 0)) / 1000.0,
		"cells": int(st.get("cells", 0)), "lights": int(st.get("lights", 0)), "slices": int(st.get("slices", 0)),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"mem_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"disk_gb": float(DirAccess.open("user://").get_space_left()) / 1073741824.0 if DirAccess.open("user://") else 0.0,
	}
	_draws_was = draws
	return out


func _process(delta: float) -> void:
	visible = GameSettings.debug
	if not visible:
		_log = null
		return
	_acc += delta
	_log_acc += delta
	if _acc < 0.5:
		return
	var s := sample(_acc)
	_acc = 0.0
	text = text_for(s)
	if _log_acc >= LOG_EVERY:
		_log_acc = 0.0
		_write_log(s)


func _write_log(s: Dictionary) -> void:
	if _log == null:
		_log = FileAccess.open(LOG_PATH, FileAccess.READ_WRITE if FileAccess.file_exists(LOG_PATH) else FileAccess.WRITE)
		if _log == null:
			return
		_log.seek_end()
	_log.store_line("%s  %s" % [Time.get_datetime_string_from_system(), text_for(s).replace("\n", "  |  ")])
	_log.flush()


## Where the log is on this computer (shown in the menu's status).
static func log_path() -> String:
	return ProjectSettings.globalize_path(LOG_PATH)
