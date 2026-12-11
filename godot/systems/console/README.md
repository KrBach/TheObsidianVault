# Console (portable module)

A typed debug console. `console.gd` holds the commands (name, handler, usage, help), runs a typed
line and answers in lines of text, with typo hints and `help`. `console_view.gd` is a plain Godot
panel that shows it: output above, a line to type below, history on Up/Down, Esc or backtick closes.
No game code in either; the game registers its own commands.

```gdscript
var c := Console.new()
c.register("flag", func(args, rest): return ["..."], "flag <name> [value]", "Set a flag.")
c.run("flag kobold spared")          # -> ["kobold = spared"]
Console.number("+5", 10.0)            # 15: "+n"/"-n" nudge, "n" sets, "=-n" sets a negative
```

The ghost test bench's commands are in `godot/ghost/ghost_bench.gd` (backtick in the game; `help`
lists them).
