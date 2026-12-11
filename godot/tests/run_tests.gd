extends SceneTree
## Runs every godot/tests/test_*.gd and godot/systems/*/tests/test_*.gd: `godot --headless --path godot -s res://tests/run_tests.gd -- --no-server`
## Prints PASS/FAIL per test and a last line "TESTS <passed> passed <failed> failed"; exits 1 on a failure.
## A script error inside a test (a bad call, a missing key) fails it too: without this, the error would
## end the test early and it would pass with whatever checks it had reached.


## Catches script errors while the tests run (Godot 4.5's Logger).
class ErrorCatcher extends Logger:
	var errors: Array = []
	var _lock := Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			return
		_lock.lock()
		errors.append("script error: %s (%s:%d)" % [rationale if rationale != "" else code, file.get_file(), line])
		_lock.unlock()

	func take() -> Array:
		_lock.lock()
		var out := errors.duplicate()
		errors.clear()
		_lock.unlock()
		return out


func _initialize() -> void:
	var passed := 0
	var failed := 0
	var catcher := ErrorCatcher.new()
	OS.add_logger(catcher)
	var files := []  # full paths: godot/tests/ and each portable module's own tests (ADR 0002)
	for dir in ["res://tests"] + _module_test_dirs():
		for f in DirAccess.get_files_at(dir):
			if f.begins_with("test_") and f.ends_with(".gd"):
				files.append(dir.path_join(f))
	files.sort_custom(func(a, b): return a.get_file() < b.get_file())
	for path in files:
		var f: String = path.get_file()
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			failed += 1
			print("FAIL ", f.get_basename(), ": the script does not load (see the error above)")
			continue
		for m in script.get_script_method_list():
			if not m.name.begins_with("test_"):
				continue
			var t = script.new()
			catcher.take()
			t.call(m.name)
			t.failures.append_array(catcher.take())
			var name := "%s %s" % [f.get_basename(), m.name]
			if t.failures.is_empty():
				passed += 1
				print("PASS ", name)
			else:
				failed += 1
				print("FAIL ", name, ": ", "; ".join(t.failures))
	print("TESTS %d passed %d failed" % [passed, failed])
	quit(1 if failed else 0)


## godot/systems/<module>/tests/ for every module that has one.
func _module_test_dirs() -> Array:
	var out := []
	if not DirAccess.dir_exists_absolute("res://systems"):
		return out
	for m in DirAccess.get_directories_at("res://systems"):
		var d := "res://systems".path_join(m).path_join("tests")
		if DirAccess.dir_exists_absolute(d):
			out.append(d)
	return out
