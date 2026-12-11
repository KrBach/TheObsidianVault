extends SceneTree
## Training data for a smaller model (distillation, ADR 0001): a teacher model labels player lines
## through the model tier, and each becomes a chat example in the student's own prompt (no worked
## examples: the student learns the task instead).
##
##   Godot --headless --path godot -s res://tools/distill_data.gd -- --lines lines.txt --out dir
##       [--teacher http://127.0.0.1:8091] [--valid 0.1] [--none 1]   (--none: label every line route none)
##
## Writes dir/train.jsonl and dir/valid.jsonl ({"messages": [system, user, assistant]}) and
## dir/labels.jsonl (line, frame) to look over. Lines the teacher can't place are kept as route none.
## Half the lines are asked with 4 bricks in the pockets, half with nothing.

const Bench := preload("res://ghost/ghost_bench.gd")
const ModelTier := preload("res://systems/talk/model_tier.gd")


func _init() -> void:
	var args := {}
	var a := OS.get_cmdline_user_args()
	for i in range(0, a.size() - 1, 2):
		args[a[i].trim_prefix("--")] = a[i + 1]
	var lines := FileAccess.get_file_as_string(args["lines"]).split("\n", false)
	var out_dir: String = args["out"]
	var teacher := ModelTier.new(args.get("teacher", "http://127.0.0.1:8091"))
	var student := ModelTier.new()
	student.fixed_examples = false
	var bench := Bench.new("res://content/ghost", "")
	var valid_every := int(round(1.0 / float(args.get("valid", "0.1"))))
	var train := FileAccess.open(out_dir.path_join("train.jsonl"), FileAccess.WRITE)
	var valid := FileAccess.open(out_dir.path_join("valid.jsonl"), FileAccess.WRITE)
	var labels := FileAccess.open(out_dir.path_join("labels.jsonl"), FileAccess.WRITE)
	var done := 0
	for i in lines.size():
		var line := lines[i].strip_edges()
		bench.facts.items = {} if i % 2 == 0 else {"bricks": 4}
		var ctx: Dictionary = bench.model_context()
		if args.has("none"):  # out-of-scope lines: the right reading is no reading
			teacher.last_raw = JSON.stringify({"route": "none", "act": "none"}, "", false)
		else:
			var frame := teacher.understand(line, ctx)
			if teacher.last_raw == "" or frame.is_empty():
				continue
		var msgs: Array = student.request(line, ctx)["messages"]
		msgs.append({"role": "assistant", "content": teacher.last_raw.strip_edges()})
		(valid if i % valid_every == 0 else train).store_line(JSON.stringify({"messages": msgs}, "", false))
		labels.store_line(JSON.stringify({"line": line, "carrying": ctx["carrying"], "raw": teacher.last_raw.strip_edges()}, "", false))
		teacher.last_raw = ""
		done += 1
		if done % 50 == 0:
			print("%d / %d" % [done, lines.size()])
	print("labelled %d of %d lines" % [done, lines.size()])
	quit()
