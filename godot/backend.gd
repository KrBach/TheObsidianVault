extends Node
## The one way the client talks to the game's server (docs/godot-plan.md, docs/api.md). Nothing else
## calls /api/ directly, so any part of the server can later move into Godot behind these methods.
##
## On start it runs `python3 -m obsidian_vault --client`, reads the server's one handshake line
## ({"ok", "port", "token", "api_version"}), and checks /api/health. Closing the client closes the
## server's stdin, which stops it; if it is still there after a moment, it is killed.

signal state_changed(state: String, message: String)

const API_VERSION := 1  # the server's API_VERSION this client is built for
const TOKEN_HEADER := "X-Vault-Token"
## Where Python usually is on a Mac; the python.org build first (it has its certificates installed).
const PYTHON_CANDIDATES := [
	"/Library/Frameworks/Python.framework/Versions/Current/bin/python3",
	"/usr/local/bin/python3",
	"/opt/homebrew/bin/python3",
	"/usr/bin/python3",
]

var state := "starting"  # starting, ready, failed, stopped
var message := ""
var port := 0
var token := ""
var pid := -1

var offline := {}  # "METHOD path" -> {"status", "body"}, from --offline DIR (tests/api_examples)

var _stdio: FileAccess
var _stderr: FileAccess
var _reader: Thread


func _ready() -> void:
	if GameSettings.flag("no-server"):  # unit tests: no server, no examples
		_set_state("stopped", "")
		return
	var examples := GameSettings.arg("offline")
	if examples != "":
		load_examples(examples)
		return
	start()


## Offline mode: answer every request from the recorded examples in `dir` (tests/api_examples), so
## scenarios and tests run the same every time without a server.
func load_examples(dir: String) -> void:
	offline.clear()
	var d := DirAccess.open(dir)
	if d == null:
		_set_state("failed", "No examples folder at %s" % dir)
		return
	for name in d.get_files():
		if not name.ends_with(".json"):
			continue
		var ex = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(name)))
		if typeof(ex) != TYPE_DICTIONARY or int(ex.get("status", 0)) != 200:
			continue
		if ex.get("role") != null and ex.get("role") != "owner":
			continue  # the client is the owner (client mode); a guest's answers are not its own
		offline["%s %s" % [ex["method"], ex["path"]]] = {"status": 200, "body": ex["body"]}
	_set_state("ready", "Offline: answers from the recorded examples.")


func _exit_tree() -> void:
	stop()


## The repository folder: the one holding obsidian_vault/ (this project is its godot/ folder).
## VAULT_REPO overrides it.
func repo_root() -> String:
	var override := OS.get_environment("VAULT_REPO")
	if override != "":
		return override
	return ProjectSettings.globalize_path("res://").get_base_dir().get_base_dir()


func python_path() -> String:
	if GameSettings.python != "":
		return GameSettings.python
	var override := OS.get_environment("VAULT_PYTHON")
	if override != "":
		return override
	for p in PYTHON_CANDIDATES:
		if FileAccess.file_exists(p):
			return p
	return "python3"


func start() -> void:
	if state == "ready":
		return
	_set_state("starting", "Starting the vault's server…")
	var repo := repo_root()
	if not FileAccess.file_exists(repo.path_join("obsidian_vault/server.py")):
		_set_state("failed", "Could not find the game's folder (no obsidian_vault/ in %s). Set VAULT_REPO." % repo)
		return
	OS.set_environment("PYTHONPATH", repo)
	var python := python_path()
	var info := OS.execute_with_pipe(python, PackedStringArray(["-m", "obsidian_vault", "--client"]), true)
	if info.is_empty():
		_set_state("failed", "Could not start Python (%s). Set its path in the settings." % python)
		return
	pid = int(info["pid"])
	_stdio = info["stdio"]
	_stderr = info["stderr"]
	_reader = Thread.new()
	_reader.start(_read_handshake)


## Runs on its own thread: the first line blocks until the server is listening.
func _read_handshake() -> void:
	var line := _stdio.get_line()
	call_deferred("_on_handshake", line)


func _on_handshake(line: String) -> void:
	if _reader:
		_reader.wait_to_finish()
		_reader = null
	var hello = JSON.parse_string(line)
	if typeof(hello) != TYPE_DICTIONARY:
		var err := _stderr.get_as_text() if _stderr else ""
		_set_state("failed", "The server did not start.\n%s" % (err.strip_edges().right(600) if err else line))
		return
	if not hello.get("ok", false):
		_set_state("failed", str(hello.get("error", "The server refused to start.")))
		return
	port = int(hello["port"])
	token = str(hello["token"])
	var health := await request("GET", "/api/health")
	if health["status"] != 200:
		_set_state("failed", "The server did not answer its health check (%s)." % health["status"])
		return
	var version := int(health["body"].get("api_version", -1))
	if version != API_VERSION:
		_set_state("failed", "This client speaks API version %d, the server %d. Update both to the same version of the game." % [API_VERSION, version])
		return
	_set_state("ready", "Connected (API %d, port %d)." % [version, port])


func stop() -> void:
	if pid < 0:
		return
	if _stdio:
		_stdio.close()  # the server sees its stdin close and stops by itself
		_stdio = null
	var deadline := Time.get_ticks_msec() + 3000
	while OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		OS.delay_msec(50)
	if OS.is_process_running(pid):
		OS.kill(pid)
	if _reader:
		_reader.wait_to_finish()
		_reader = null
	pid = -1
	_set_state("stopped", "")


## One call to the server: {"status": int, "body": Variant}. status 0 means it was not reachable.
func request(method: String, path: String, body = null) -> Dictionary:
	if not offline.is_empty():
		var key := "%s %s" % [method, path]
		return offline[key].duplicate(true) if offline.has(key) else {"status": 404, "body": {"error": "no example for " + key}}
	if port == 0:
		return {"status": 0, "body": {"error": "not connected"}}
	var http := HTTPRequest.new()
	add_child(http)
	var headers := PackedStringArray(["%s: %s" % [TOKEN_HEADER, token], "Content-Type: application/json"])
	var m := HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET
	var data := JSON.stringify(body if body != null else {}) if m == HTTPClient.METHOD_POST else ""
	var err := http.request("http://127.0.0.1:%d%s" % [port, path], headers, m, data)
	if err != OK:
		http.queue_free()
		return {"status": 0, "body": {"error": "request failed (%d)" % err}}
	var result: Array = await http.request_completed
	http.queue_free()
	var text := (result[3] as PackedByteArray).get_string_from_utf8()
	var parsed = JSON.parse_string(text) if text != "" else {}
	return {"status": int(result[1]), "body": parsed if parsed != null else {"raw": text}}


func get_world() -> Dictionary:
	return await request("GET", "/api/world")


func _set_state(s: String, msg: String) -> void:
	state = s
	message = msg
	state_changed.emit(s, msg)
