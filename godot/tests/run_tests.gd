extends SceneTree
## Runs every godot/tests/test_*.gd: `godot --headless --path godot -s res://tests/run_tests.gd -- --no-server`
## Prints PASS/FAIL per test and a last line "TESTS <passed> passed <failed> failed"; exits 1 on a failure.


func _initialize() -> void:
	var passed := 0
	var failed := 0
	var files := Array(DirAccess.get_files_at("res://tests"))
	files.sort()
	for f in files:
		if not (f.begins_with("test_") and f.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + f)
		if script == null or not script.can_instantiate():
			failed += 1
			print("FAIL ", f.get_basename(), ": the script does not load (see the error above)")
			continue
		for m in script.get_script_method_list():
			if not m.name.begins_with("test_"):
				continue
			var t = script.new()
			t.call(m.name)
			var name := "%s %s" % [f.get_basename(), m.name]
			if t.failures.is_empty():
				passed += 1
				print("PASS ", name)
			else:
				failed += 1
				print("FAIL ", name, ": ", "; ".join(t.failures))
	print("TESTS %d passed %d failed" % [passed, failed])
	quit(1 if failed else 0)
