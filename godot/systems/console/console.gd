extends RefCounted
## A typed debug console (a portable module, ADR 0002): commands are registered with a handler and a
## line of help; run() splits a line and returns the answer as lines of text. No UI here
## (console_view.gd shows it in the game), so it can be tested and reused anywhere.
##
##   console.register("flag", func(args, rest): return ["..."], "flag <name> [value]", "Show or set a flag.")
##   console.run("flag kobold spared")  -> ["kobold = spared"]

var commands: Dictionary = {}  # name -> {fn: Callable(args: Array, rest: String) -> Array, usage, help}
var history: Array = []  # lines typed, oldest first


func _init() -> void:
	register("help", _help, "help [command]", "List the commands, or explain one.")


func register(name: String, fn: Callable, usage: String, help: String) -> void:
	commands[name] = {"fn": fn, "usage": usage, "help": help}


## Runs one line. `rest` is everything after the command word, as typed (for `say`).
func run(line: String) -> Array:
	var text := line.strip_edges()
	if text == "":
		return []
	history.append(text)
	var words := text.split(" ", false)
	var name := words[0].to_lower()
	if not commands.has(name):
		var near := _near(name)
		return ["Unknown command '%s'.%s Type help." % [name, (" Did you mean %s?" % near) if near != "" else ""]]
	var rest := text.substr(words[0].length()).strip_edges()
	var args := Array(words.slice(1))
	var out = commands[name]["fn"].call(args, rest)
	return out if out is Array else [str(out)]


func _help(args: Array, _rest: String) -> Array:
	if not args.is_empty() and commands.has(args[0]):
		var c: Dictionary = commands[args[0]]
		return [c["usage"], "  " + c["help"]]
	var names := commands.keys()
	names.sort()
	var out := []
	for n in names:
		out.append("%-34s %s" % [commands[n]["usage"], commands[n]["help"]])
	return out


## The closest command name, for a typo; "" when nothing is close.
func _near(name: String) -> String:
	var best := ""
	var best_d := 3
	for n in commands:
		var d := _distance(name, n)
		if d < best_d:
			best_d = d
			best = n
	return best


static func _distance(a: String, b: String) -> int:
	var prev := range(b.length() + 1)
	for i in a.length():
		var cur := [i + 1]
		for j in b.length():
			cur.append(mini(mini(prev[j + 1] + 1, cur[j] + 1), prev[j] + (0 if a[i] == b[j] else 1)))
		prev = cur
	return prev[b.length()]


## A number typed at the console: "+5" or "-3" nudge the current value by that much; "7" sets it;
## "=-3" sets a negative value. Returns null for words that aren't numbers.
static func number(word: String, current: float):
	var w := word.strip_edges()
	var absolute := w.begins_with("=")
	if absolute:
		w = w.substr(1)
	if not w.is_valid_float():
		return null
	if not absolute and (w.begins_with("+") or w.begins_with("-")):
		return current + float(w)
	return float(w)
