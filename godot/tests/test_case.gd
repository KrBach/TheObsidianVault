extends RefCounted
## The base of every test script in godot/tests/ (run by run_tests.gd). A test is a method whose name
## starts with test_; it records failures with check() and eq() and keeps going.

var failures: Array[String] = []


func check(condition: bool, message: String = "") -> void:
	if not condition:
		failures.append(message if message != "" else "check failed")


func eq(actual, expected, message: String = "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%sexpected %s, got %s" % [message + ": " if message != "" else "", var_to_str(expected), var_to_str(actual)])


## The repository folder (the one holding godot/ and tests/api_examples/).
func repo() -> String:
	return ProjectSettings.globalize_path("res://").get_base_dir().get_base_dir()
