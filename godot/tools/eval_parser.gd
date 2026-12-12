extends SceneTree
## Measures the ghost's understanding against the golden set (ADR 0001, measurement 1).
##
##   Godot --headless --path godot -s res://tools/eval_parser.gd -- [--tier rules|model|cascade]
##       [--model http://127.0.0.1:8091] [--golden res://content/ghost/golden.json] [--out file.json]
##       [--only kind] [--limit n] [--confirm] [--no-cache] [--examples k] [--full-frames] [--no-examples] [--scale 1-6 [--stance-pass 1 [--stance-all 1]]] [--timeout ms] [--narrow 1] [--short 1] [--sparse 1 [--gate 1]]
##
## --confirm: model readings the game would check first ("Do you mean to threaten him?") count as
## asked back, not as answers (status "confirm").
##
## For every row: a fresh pocket (the row's `carrying`), then the frame for its text from the chosen
## tier, compared with the row's `expect` (a list means any of these; act_not: acts that must not come
## out). Prints accuracy overall, by kind and by field; false accepts (status ok, but wrong: the
## dangerous kind); abstentions (asked back or not understood where an answer was expected); latency.
## --out writes the full report with every miss.

const Bench := preload("res://ghost/ghost_bench.gd")
const FIELDS := ["route", "act", "object", "object2", "item", "quantity", "negated", "manner", "topic", "status"]


static var stance_axes: Array = []  # --stance-pass: axes scored by a second call
static var stance_calls := 0
static var gated := false  # --gate 1
static var stance_all := false  # --stance-pass 1 --stance-all 1: second call for every understood line
static var first_ms: Array = []
static var stance_ms: Array = []
static var stances := {}  # line -> stance, written to --out


func _init() -> void:
	var args := _args()
	var golden: String = args.get("golden", "res://content/ghost/golden.json")
	var tier: String = args.get("tier", "rules")
	var data = JSON.parse_string(FileAccess.get_file_as_string(golden))
	var rows: Array = data["rows"] if data is Dictionary else []
	if args.has("only"):
		rows = rows.filter(func(r): return r["kind"] == args["only"])
	if args.has("limit"):
		rows = rows.slice(0, int(args["limit"]))
	var bench = Bench.new("res://content/ghost", "")  # untyped: the model tier methods come later
	if tier != "rules":
		bench.use_model(args.get("model", "http://127.0.0.1:8091"), tier == "model")
		bench.model.cache_prompt = not args.has("no-cache")
		bench.model.dynamic_k = int(args.get("examples", bench.model.dynamic_k))
		bench.model.short_frames = not args.has("full-frames")
		bench.model.fixed_examples = not args.has("no-examples")
		bench.model.timeout_ms = int(args.get("timeout", bench.model.timeout_ms))
		bench.narrow = args.has("narrow")
		bench.model.short_prompt = args.has("short")
		bench.model.sparse_stance = args.has("sparse")
	if args.has("scale"):  # the scale test: a bigger world for the model (content/ghost/scale-world.json)
		var world = JSON.parse_string(FileAccess.get_file_as_string("res://content/ghost/scale-world.json"))
		bench.scale_extra = world["levels"][str(args["scale"])].duplicate()
		if args.has("stance-pass"):  # axes scored by a second call, only for social or moral acts
			stance_axes = bench.scale_extra["axes"]
			bench.scale_extra["axes"] = []
			stance_all = args.has("stance-all")
		elif args.has("gate"):  # --sparse reading, then a full second call only when it names an axis or hurts
			stance_axes = bench.scale_extra["axes"]
			gated = true
	var report := evaluate(bench, rows, tier, args.has("confirm"))
	if not stances.is_empty():
		report["stances"] = stances
	if bench.model != null:
		report["model"] = bench.model.model_name
		report["model_failures"] = bench.model.failures
		print("  model %s; failed or timed out: %d" % [bench.model.model_name.get_file(), bench.model.failures])
	print_summary(report)
	if args.has("out"):
		var f := FileAccess.open(args["out"], FileAccess.WRITE)
		f.store_string(JSON.stringify(report, " "))
	quit(0)


static func evaluate(bench, rows: Array, tier: String, confirm: bool = false) -> Dictionary:
	var right := 0
	var false_accepts := 0
	var abstained := 0
	var by_kind := {}
	var by_field := {}
	var misses := []
	var times := []
	var tiers_used := {}
	var confirmed := 0
	for row in rows:
		bench.facts.items = {}
		for item in row.get("carrying", {}):
			bench.facts.add_item(item, int(row["carrying"][item]))
		for b in row.get("before", []):  # earlier lines, so "it" has something to point at (not timed)
			var fb: Dictionary = bench.understand(b) if tier == "rules" else bench.understand_cascade(b)
			if fb.get("route", "") == "command" and str(fb.get("object", "")) != "":  # as acting on it would
				var known: Dictionary = bench.things.get(fb["object"], bench.scale_extra.get("things", {}).get(fb["object"], {}))
				bench.discourse.note({"status": fb["status"], "verb": fb["act"], "object": fb["object"], "item": "", "item_word": ""},
					{}, b, str(known.get("names", [fb["object"]])[0]))
		var t0 := Time.get_ticks_usec()
		var frame: Dictionary = bench.understand(row["text"]) if tier == "rules" else bench.understand_cascade(row["text"])
		var gate_open: bool = frame["status"] == "ok" and (frame.get("act", "") in ["attack", "throw"] or (frame.get("stance", {}) as Dictionary).values().any(func(v): return v != 0))
		if gated and gate_open:
			frame["stance"] = bench.model.stance(row["text"], frame, stance_axes)  # the full second call
			stance_calls += 1
		elif not gated and stance_axes.size() > 0 and frame["status"] == "ok" and (stance_all or frame["route"] == "talk" or frame["act"] in ["attack", "throw", "take", "give"]):
			var t1 := Time.get_ticks_usec()
			first_ms.append((t1 - t0) / 1000.0)  # the reading, which the player sees at once
			frame["stance"] = bench.model.stance(row["text"], frame, stance_axes)  # the second, short call
			stance_ms.append((Time.get_ticks_usec() - t1) / 1000.0)
			stance_calls += 1
		if frame.has("stance"):
			stances[row["text"]] = frame["stance"]  # kept for comparing stance modes (missed axes)
		times.append((Time.get_ticks_usec() - t0) / 1000.0)
		if confirm and bench.confirm_question(frame) != "":
			frame["status"] = "confirm"
			confirmed += 1
		tiers_used[frame.get("tier", "rules")] = tiers_used.get(frame.get("tier", "rules"), 0) + 1
		var e: Dictionary = row["expect"]
		var wrong := []
		for f in e:
			if f == "act_not":
				if frame.get("act", "") in e[f]:
					wrong.append("act")
				continue
			var ok := matches(frame.get(f), e[f])
			if not by_field.has(f):
				by_field[f] = [0, 0]
			by_field[f][1] += 1
			if ok:
				by_field[f][0] += 1
			else:
				wrong.append(f)
		var k: String = row.get("kind", "?")
		if not by_kind.has(k):
			by_kind[k] = [0, 0]
		by_kind[k][1] += 1
		if wrong.is_empty():
			right += 1
			by_kind[k][0] += 1
			continue
		var expected_answer: bool = str(e.get("status", "ok")) == "ok" and not e.get("status") is Array
		if frame.get("status", "") == "ok" and ("route" in wrong or "act" in wrong or "object" in wrong):
			false_accepts += 1
		elif expected_answer and frame.get("status", "") in ["ask_back", "not_understood", "confirm"]:
			abstained += 1
		misses.append({"text": row["text"], "kind": k, "wrong": wrong, "expect": e,
			"got": _brief(frame)})
	times.sort()
	var n := maxi(1, rows.size())
	return {"tier": tier, "rows": rows.size(), "right": right, "accuracy": float(right) / n,
		"false_accepts": false_accepts, "abstained": abstained, "by_kind": by_kind, "by_field": by_field,
		"tiers_used": tiers_used, "confirmed": confirmed,
		"latency_ms": {"p50": _pct(times, 0.5), "p95": _pct(times, 0.95), "max": times[-1] if not times.is_empty() else 0.0},
		"misses": misses}


## A frame's value against the expected one: a list means any of these; numbers compare as numbers
## (JSON makes 4 into 4.0); "" and null both mean "nothing".
static func matches(got, want) -> bool:
	if want is Array:
		return want.any(func(w): return matches(got, w))
	if got == null or (got is String and got == ""):
		return want == null or (want is String and want == "")
	if (got is int or got is float) and (want is int or want is float):
		return is_equal_approx(float(got), float(want))
	return str(got) == str(want)


static func _brief(frame: Dictionary) -> Dictionary:
	var out := {}
	for f in FIELDS + ["tier", "confidence"]:
		var v = frame.get(f)
		if v != null and not (v is String and v == "") and not (f == "negated" and v == false):
			out[f] = v
	return out


static func _pct(sorted: Array, p: float) -> float:
	return sorted[mini(sorted.size() - 1, int(p * sorted.size()))] if not sorted.is_empty() else 0.0


static func print_summary(r: Dictionary) -> void:
	print("tier %s: %d of %d right (%.1f%%); false accepts %d; abstained %d; latency p50 %.1f ms, p95 %.1f ms" % [
		r["tier"], r["right"], r["rows"], 100.0 * r["accuracy"], r["false_accepts"], r["abstained"],
		r["latency_ms"]["p50"], r["latency_ms"]["p95"]])
	if stance_axes.size() > 0:
		print("  stance pass: %d second calls for %d axes" % [stance_calls, stance_axes.size()])
		if not stance_ms.is_empty():
			first_ms.sort(); stance_ms.sort()
			print("  reading p50 %.0f ms, p95 %.0f ms; stance call p50 %.0f ms, p95 %.0f ms" % [first_ms[first_ms.size() / 2], first_ms[int(first_ms.size() * 0.95)], stance_ms[stance_ms.size() / 2], stance_ms[int(stance_ms.size() * 0.95)]])
	if r["tiers_used"].size() > 1 or not r["tiers_used"].has("rules"):
		print("  answered by: %s%s" % [JSON.stringify(r["tiers_used"]), ("; checked first: %d" % r["confirmed"]) if r["confirmed"] > 0 else ""])
	var kinds: Array = r["by_kind"].keys()
	kinds.sort()
	var line := PackedStringArray()
	for k in kinds:
		line.append("%s %d/%d" % [k, r["by_kind"][k][0], r["by_kind"][k][1]])
	print("  by kind: " + ", ".join(line))
	line = PackedStringArray()
	for f in FIELDS:
		if r["by_field"].has(f):
			line.append("%s %.0f%%" % [f, 100.0 * r["by_field"][f][0] / maxi(1, r["by_field"][f][1])])
	print("  by field: " + ", ".join(line))


func _args() -> Dictionary:
	var out := {}
	var a := OS.get_cmdline_user_args()
	var i := 0
	while i < a.size():
		if a[i].begins_with("--") and i + 1 < a.size() and not a[i + 1].begins_with("--"):
			out[a[i].substr(2)] = a[i + 1]
			i += 2
		else:
			out[a[i].substr(2)] = true
			i += 1
	return out
