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

var offline_dir := ""  # the examples folder: offline, a file the server would serve is read from <dir>/files<path>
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
	offline_dir = dir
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
		if ex.get("role") == null and ex["path"] != "/api/health":
			continue  # an answer to a call without the token (bad_token): not the client's own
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


## Quit when done: let the server outlive the window. Close our end of its stdin (it sees the client gone
## and, after POST /api/quit_when_done, stops once its running errands are finished) without waiting
## for it or killing it, as stop() would.
func detach() -> void:
	if _stdio:
		_stdio.close()
		_stdio = null
	pid = -1
	_set_state("stopped", "")


## One call to the server: {"status": int, "body": Variant}. status 0 means it was not reachable.
func request(method: String, path: String, body = null, timeout: float = 0.0) -> Dictionary:
	if not offline.is_empty():
		var key := "%s %s" % [method, path]
		return offline[key].duplicate(true) if offline.has(key) else {"status": 404, "body": {"error": "no example for " + key}}
	if port == 0:
		return {"status": 0, "body": {"error": "not connected"}}
	var http := HTTPRequest.new()
	http.timeout = timeout  # 0: none; on a timeout the status is 0, as for a server that is not there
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


## A file the server serves as itself (the owner's uploaded portrait): its bytes, or empty.
func get_bytes(path: String) -> PackedByteArray:
	if not offline.is_empty():
		var f := offline_dir.path_join("files" + path)
		return FileAccess.get_file_as_bytes(f) if offline_dir != "" and FileAccess.file_exists(f) else PackedByteArray()
	if port == 0:
		return PackedByteArray()
	var http := HTTPRequest.new()
	add_child(http)
	if http.request("http://127.0.0.1:%d%s" % [port, path], PackedStringArray(["%s: %s" % [TOKEN_HEADER, token]])) != OK:
		http.queue_free()
		return PackedByteArray()
	var result: Array = await http.request_completed
	http.queue_free()
	return result[3] if int(result[1]) == 200 else PackedByteArray()


func get_world() -> Dictionary:
	return await request("GET", "/api/world")


## One line to Tally (POST /api/talk, docs/api.md). Tally's reply streams in as events, each passed to
## on_event as it arrives: {"type": "delta", "text"}, "action", "intent", "cat", "world", "error",
## "done". A line starting with ">" goes to the cat's parser and comes back as one {"type": "parser",
## "reply", …} event. Ends with a "done" event in every case (an "error" first when it failed).
func talk(text: String, where: String, extra: Dictionary, on_event: Callable) -> void:
	if not offline.is_empty():  # tests and scenarios: a fixed, short reply
		on_event.call({"type": "delta", "text": "(offline) Tally nods."})
		on_event.call({"type": "done"})
		return
	if port == 0:
		on_event.call({"type": "error", "text": "Not connected to the vault's server."})
		on_event.call({"type": "done"})
		return
	# A plain TCP connection: the server streams over HTTP/1.0 and ends the reply by closing the
	# connection, without a length, which HTTPClient does not read (it reports no body at all).
	var tcp := StreamPeerTCP.new()
	var err := tcp.connect_to_host("127.0.0.1", port)
	while err == OK and tcp.get_status() == StreamPeerTCP.STATUS_CONNECTING:
		tcp.poll()
		await get_tree().process_frame
	if err != OK or tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		on_event.call({"type": "error", "text": "Could not reach the vault's server."})
		on_event.call({"type": "done"})
		return
	var payload := JSON.stringify(extra.merged({"text": text, "where": where})).to_utf8_buffer()
	var head := "POST /api/talk HTTP/1.0\r\nHost: 127.0.0.1\r\n%s: %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % [TOKEN_HEADER, token, payload.size()]
	tcp.put_data(head.to_utf8_buffer())
	tcp.put_data(payload)
	var reply := TalkReply.new()
	var done := false
	while true:
		tcp.poll()
		if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			break  # the server closed the connection: the reply is complete (asking for bytes now is an error)
		var n := tcp.get_available_bytes()
		if n > 0:
			var got: Array = tcp.get_partial_data(n)
			for ev in reply.feed(got[1]):
				done = done or ev.get("type") == "done"
				on_event.call(ev)
		else:
			await get_tree().process_frame
	tcp.disconnect_from_host()
	for ev in reply.finish():
		done = done or ev.get("type") == "done"
		on_event.call(ev)
	if not done:
		on_event.call({"type": "done"})


## The raw HTTP reply to /api/talk, as it arrives: the status line and headers first, then either an
## event stream (passed through SseReader) or one JSON body (the parser's answer, or an error), which
## finish() turns into an event once the connection has closed.
class TalkReply:
	var status := 0
	var is_stream := false
	var _head := PackedByteArray()
	var _body := PackedByteArray()
	var _in_body := false
	var _sse := SseReader.new()

	func feed(bytes: PackedByteArray) -> Array:
		if _in_body:
			return _sse.feed(bytes) if is_stream else _keep(bytes)
		_head.append_array(bytes)
		var cut := -1
		for i in range(_head.size() - 3):
			if _head[i] == 13 and _head[i + 1] == 10 and _head[i + 2] == 13 and _head[i + 3] == 10:
				cut = i
				break
		if cut < 0:
			return []
		var lines := _head.slice(0, cut).get_string_from_utf8().split("\r\n")
		var first := lines[0].split(" ")
		status = int(first[1]) if first.size() > 1 else 0
		for line in lines:
			if line.to_lower().begins_with("content-type:") and "text/event-stream" in line:
				is_stream = true
		_in_body = true
		var rest := _head.slice(cut + 4)
		return _sse.feed(rest) if is_stream else _keep(rest)

	func _keep(bytes: PackedByteArray) -> Array:
		_body.append_array(bytes)
		return []

	func finish() -> Array:
		if is_stream:
			return []
		if status == 0:
			return [{"type": "error", "text": "The vault's server closed the connection without an answer."}]
		var parsed = JSON.parse_string(_body.get_string_from_utf8())
		if status == 200 and parsed is Dictionary:
			return [parsed.merged({"type": "parser"})]
		var msg: String = str(parsed.get("error", "")) if parsed is Dictionary else ""
		return [{"type": "error", "text": msg if msg != "" else "The server said %d." % status}]


## Server-sent events: `data: <json>` lines, events separated by a blank line. Feed it bytes as they
## arrive; it returns the whole events so far and keeps any partial one for the next feed.
class SseReader:
	var _buf := PackedByteArray()  # bytes, not text: a chunk can end inside a character

	func feed(bytes: PackedByteArray) -> Array:
		_buf.append_array(bytes)
		var events := []
		var cut := _find_blank_line()
		while cut >= 0:
			var block := _buf.slice(0, cut).get_string_from_utf8()
			_buf = _buf.slice(cut + 2)
			for line in block.split("\n"):
				if line.begins_with("data: "):
					var ev = JSON.parse_string(line.substr(6))
					if ev is Dictionary:
						events.append(ev)
			cut = _find_blank_line()
		return events

	func _find_blank_line() -> int:
		for i in range(_buf.size() - 1):
			if _buf[i] == 10 and _buf[i + 1] == 10:
				return i
		return -1


func _set_state(s: String, msg: String) -> void:
	state = s
	message = msg
	state_changed.emit(s, msg)
