extends Node
## The frame budget (Tally's performance guardrails, 2 Dec 2026): `--scenario bench --bench` runs a
## crowded Hearth (main.gd builds it: about three times its furniture and lights, Tally, Vellum and
## the owner, the fire and the pool moving) as in the game, with the frame cap and V-Sync off so the
## real cost of a frame shows. After a warm-up it times FRAMES frames and prints one line,
## `BENCH {json}`, then quits. scripts/godot_check.py reads it and fails past the budget.

const WARM := 45
const FRAMES := 240

var main: Node  # main.gd: frame_times holds this frame's parts (tally, residents, rest of _process)
var _n := 0
var _last := 0
var _frames := []
var _sums := {}
var _calls := 0


func _ready() -> void:
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	process_priority = 1000  # after everyone else


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	_n += 1
	if _n > WARM:
		_frames.append(float(now - _last) / 1000.0)
		var st: Dictionary = main._world.stats if main and main._world else {}
		_add("process", Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		_add("map", float(st.get("draw_us", 0)) / 1000.0)
		_add("light", float(st.get("light_us", 0)) / 1000.0)
		_add("things", float(st.get("standing_us", 0)) / 1000.0)
		_add("view_process", float(st.get("process_us", 0)) / 1000.0)
		for k in ["sig", "items", "build"]:
			_add(k, float(st.get(k + "_us", 0)) / 1000.0)
		for k in main.frame_times:
			_add(k, float(main.frame_times[k]) / 1000.0)
		_calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_last = now
	if _n >= WARM + FRAMES:
		var r := result()
		# a world reload (Tally places a piece, hangs a painting): the whole floor built again, timed
		var w: Dictionary = main._world.full
		var t0 := Time.get_ticks_usec()
		main._world.set_world(w, main._world.web_dir)
		r["reload_ms"] = _round(float(Time.get_ticks_usec() - t0) / 1000.0)
		print("BENCH " + JSON.stringify(r))
		get_tree().quit()


func _add(k: String, v: float) -> void:
	_sums[k] = float(_sums.get(k, 0.0)) + v


## The numbers: frame (mean ms), p95, worst, each part's mean ms, draw calls a frame, and counts.
func result() -> Dictionary:
	var s := _frames.duplicate()
	s.sort()
	var n := maxi(s.size(), 1)
	var out := {"frame_ms": _round(s.reduce(func(a, b): return a + b, 0.0) / n),
		"p95_ms": _round(s[int(n * 0.95) - 1] if s.size() > 0 else 0.0), "worst_ms": _round(s[-1] if s.size() > 0 else 0.0),
		"draw_calls": _calls / n, "frames": s.size(),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))}
	for k in _sums:
		out[k + "_ms"] = _round(float(_sums[k]) / n)
	if main and main._world:
		out["cells"] = int(main._world.stats.get("cells", 0))
		out["lights"] = int(main._world.stats.get("lights", 0))
	return out


static func _round(v: float) -> float:
	return roundf(v * 100.0) / 100.0
