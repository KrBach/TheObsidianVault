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
- **Checks it** with `GET /api/health` and refuses to go on if the API version differs.
- **Window settings:** windowed, borderless (a frameless window covering the screen) or fullscreen,
  kept in Godot's per-user `settings.cfg`. Pixel art scales in whole steps with nearest-neighbour
  filtering.

## Settings it reads

| What | How |
| --- | --- |
| Python | `[server] python` in `settings.cfg`, else `VAULT_PYTHON`, else the python.org build, `/usr/local/bin`, Homebrew, `/usr/bin` |
| The game's folder | the folder above `godot/`, or `VAULT_REPO` |
| The server's own settings | as always: your settings file, or `VAULT_CONFIG`, `VAULT_STATE_DIR`, `TALLY_CORE_DIR` |

## Check it without a window

`godot --headless --path godot -- --smoke` starts the server, checks it, prints `SMOKE ready …` or
`SMOKE failed …`, and quits (exit 0 or 1). Point the `VAULT_*` variables at a temporary folder to keep
your own game state out of it.
