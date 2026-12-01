# The Godot client (in progress)

The Godot version of the game's client ([docs/godot-plan.md](../docs/godot-plan.md)). The Python server
stays: this client starts it and talks to it over `/api/` ([docs/api.md](../docs/api.md)). The browser
client in `web/` keeps working until this one does everything.

## Run it

- Godot 4.7 (`brew install --cask godot`), and the game's usual setup (Python 3, your settings file).
- From the repository folder: `godot --path godot`, or open `godot/project.godot` in the Godot editor
  and press Play.
- Only one server runs per state folder: quit the browser game (`python3 -m obsidian_vault`) first,
  or the client says another copy is running.

## What it does so far

- **Starts the server** with `python3 -m obsidian_vault --client`: localhost on a free port, a fresh
  session token for every request, its log in `<state folder>/server.log`. Closing the client stops it.
- **Quitting with errands running** (Esc → Quit, the window's close, Cmd+Q): "Errands are currently
  running!" lists them, with Keep playing (default, Esc), Quit now (the errand is lost) and Quit when
  done: the window closes, the server finishes the running errands, starts no new one, posts a macOS
  notification and stops (at most the errand timeout plus 5 minutes). Reopening the client meanwhile
  attaches to that server instead of starting a second one (docs/api.md, "Reopening"). If the server
  cannot be asked, quitting goes ahead as before.
- **Checks it** with `GET /api/health` and refuses to go on if the API version differs.
- **The vault:** drawn and lit as in the browser (docs/godot-plan.md lists what is not there yet).
  Walk with the arrow keys, WASD or vi keys, or by clicking; the camera and your lantern follow.
- **Talking to Tally:** T or Enter within two steps of Tally (or right-click Tally) opens the dialogue:
  Tally on the left, you on the right, the reply streaming in between; Esc steps away. The dialogue
  also comes up for a while when you inspect or look at something. Text in it can be selected and
  copied. Esc otherwise opens the menu.
- **Portrait clips:** Tally's moving portraits are the MP4s in web/portraits/ turned into sprite
  sheets in godot/portraits/ by `python3 scripts/convert_portraits.py` (needs ffmpeg). Run it again
  after adding or changing a clip.
- **Window settings:** windowed, borderless (a frameless window covering the screen) or fullscreen,
  kept in Godot's per-user `settings.cfg` with the windowed size. The picture is laid out for
  960x540 and scales in whole steps with nearest-neighbour filtering (x2 on a 1920x1080 screen), with
  dark bars for a window in between; a window smaller than 960x540 shrinks the picture to fit.

## Settings it reads

| What | How |
| --- | --- |
| Python | `[server] python` in `settings.cfg`, else `VAULT_PYTHON`, else the python.org build, `/usr/local/bin`, Homebrew, `/usr/bin` |
| The game's folder | the folder above `godot/`, or `VAULT_REPO` |
| The server's own settings | as always: your settings file, or `VAULT_CONFIG`, `VAULT_STATE_DIR`, `TALLY_CORE_DIR` |

## Checking it

**`python3 scripts/godot_check.py`** runs everything and ends with `GODOT CHECK ok` or `failed`. Code
errands may run it (and not Godot itself).

1. **unit:** the tests in `godot/tests/test_*.gd`, headless, with a small runner of our own
   (`tests/run_tests.gd`; no add-on). A test script extends `res://tests/test_case.gd` and records
   failures with `check()` and `eq()`.
2. **smoke:** the client starts the real server on a temporary vault and state folder, checks it,
   sends one line to Tally through the real stream, and quits. The server is pointed at a `claude`
   that does not exist, so Tally answers with an error and no model is ever called. (An empty
   `CLAUDE_PATH` is not enough: the server then looks for the real `claude` on the PATH.)
3. **scenarios:** each scenario is drawn in a real window (a small window flashes up; headless Godot
   draws nothing), **offline**: the `Backend` answers from `tests/api_examples/`, so the picture is the
   same every time. Saved to `godot/.check/<name>.png` and compared pixel for pixel with the known-good
   `godot/tests/scenarios/<name>.png`. After a deliberate change, look at the new picture, then
   `--update`. A new scenario: a scene `godot/scenarios/<name>.tscn` and its name in `SCENARIOS` in the
   script.

Options: `--only unit|smoke|scenarios`, `--no-window` (skip the pictures), `--update`.

By hand: `godot --headless --path godot -s res://tests/run_tests.gd -- --no-server` (tests),
`godot --headless --path godot -- --smoke`, and
`godot --path godot --resolution 960x540 -- --offline <repo>/tests/api_examples --scenario shell --shot out.png`.
