extends "res://tests/test_case.gd"
## The golden set through the rules tier: a floor so the parser never quietly gets worse. Raise the
## floors when the tables get better (docs/parser-eval.md has the history).

const Bench := preload("res://ghost/ghost_bench.gd")
const Eval := preload("res://tools/eval_parser.gd")

const FLOOR := {"golden": [0.77, 21], "golden-holdout": [0.56, 8]}  # accuracy at least, false accepts at most


func test_rules_hold_their_floor() -> void:
	for set_name in FLOOR:
		var data = JSON.parse_string(FileAccess.get_file_as_string("res://content/ghost/%s.json" % set_name))
		var r: Dictionary = Eval.evaluate(Bench.new("res://content/ghost", ""), data["rows"], "rules")
		check(r["accuracy"] >= FLOOR[set_name][0], "%s: accuracy %.3f under the floor %.2f" % [set_name, r["accuracy"], FLOOR[set_name][0]])
		check(r["false_accepts"] <= FLOOR[set_name][1], "%s: %d false accepts, the most allowed is %d" % [set_name, r["false_accepts"], FLOOR[set_name][1]])
