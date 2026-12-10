# The game's HTTP API

What the game's server (`obsidian_vault/server.py`) answers, for its client: the Godot client in
`godot/` ([godot-plan.md](godot-plan.md)), which starts it.

API version: **1** (`API_VERSION` in server.py; `GET /api/health` reports it).

**Examples:** `tests/api_examples/*.json` holds a real request and answer for every endpoint that needs
no model, recorded from a temporary test vault by `python3 -m obsidian_vault.api_examples`.
`tests/test_api_contract.py` fails when the server's answers change shape, or when an endpoint is
served but missing here.

**When you change an endpoint:** update this file, run `python3 -m obsidian_vault.api_examples`, and
raise `API_VERSION` if a client would notice (a key renamed or removed, a type changed, a new
required field). Adding an optional key is not a new version.

## Basics

- **Where:** `http://<host>:<port>/` from the settings file (`[server]`, default `127.0.0.1:8765`).
  Anything not under `/api/` is an image or font file from `art/` (portraits, sprites, assets, fonts);
  other types and folder listings are 404.
- **Format:** JSON in, JSON out, `Content-Type: application/json`. POST bodies are JSON objects (at
  most 6 MB); a body that is not an object is `400 {"error": "bad request"}`.
- **Errors:** `{"error": "<text>"}`, or `{"ok": false, "error": "<text>"}` on the POSTs that report
  `ok`. 400 bad input, 401 no or wrong token, 404 unknown, 409 conflict (ledger, queue),
  413 too large, 502 a model call failed.
- **Token:** the server makes a fresh session token when it starts (`python3 -m obsidian_vault --client`
  prints it in its handshake line). Every request carries it in `X-Vault-Token`; without it the answer
  is 401 `{"error": "bad token"}`. The token holder is the owner: there are no other roles (guests and
  the login were dropped on 2 Dec 2026).
- **No push channel:** the client polls (`/api/world`, `/api/brass`, `/api/pending`, `/api/board`,
  `/api/vault/stamp`, `/api/screenshot`). Only `/api/talk` streams.

## Basics

| Endpoint | Answer |
| --- | --- |
| `GET /api/health` | `{"ok": true, "server": "the-obsidian-vault", "api_version": 1}`. Check `api_version` before anything else. |
| `GET /portrait/owner` | The owner's uploaded portrait (PNG, JPEG or WebP); 404 without one. |

## The world

| Endpoint | Answer |
| --- | --- |
| `GET /api/world` | Everything to draw and run the vault: `map`, `legend`, `tiles`, `creatures`, `rooms`, `places`, `levels`, `stairs`, `lighting`, `ambient`, `shelves`, `assets` (drop-in sprite files) and `asset_paths` (each file's path under art/: art/assets/ or a chosen art version), `room_art` (only when a room chose its own walls or floor: `{room id: {file: path}}`, that room's whole set), `paintings` (Tally's paintings on the walls: `[{id, caption, date, at, level, face}]`), `names`, `role`, `status` (brain, writes mode, tick minutes, errands on), and where things were left: `cat_saved`, `tally_saved`, `brass_saved`. The owner's copy also has the vault rooms (`graph`, `vault_shelves`); a guest's leaves out Tally's reasons. See `world_owner.json`, `world_guest.json`. |
| `GET /api/vault/stamp` | `{"stamp": "…"}`. Changes when the vault does; fetch the world again then. |

## Talking

`POST /api/talk`. Body `{"text": "…", "where": "<one line of game state, at most 1000 chars>",
"cat": <cat snapshot>, "tally": <Tally snapshot>}`. Every line goes to Tally, one starting with `>` too
(the parser opens from the right-click menu's Interact since 8 Dec).

Otherwise the answer is a **stream** (`text/event-stream`): lines `data: <json>` separated by a blank
line, until the connection closes. Events, by `type`:

| `type` | Fields | Meaning |
| --- | --- | --- |
| `delta` | `text` | More of Tally's reply; append it. |
| `action` | `text` | Something Tally does (a tool, closing a conversation), shown as an action line. |
| `intent` | `kind`, `name`, `why`, `room`, `how`, `item`, … | Tally decided where to go or what to do; move her. |
| `close` | `why` | Tally took their leave (`end_conversation`): close the talk box when the turn ends, so both can move again. Sent before `intent`. |
| `cat` | `events` | Tally tended the cat. |
| `world` | | Tally changed the room; fetch `/api/world` again. |
| `error` | `text` | The turn failed; show the text. |
| `done` | | The turn finished. |

Other types may appear; ignore what you do not know.

| Endpoint | Answer |
| --- | --- |
| `POST /api/reset` | Close Tally's conversation and start a fresh one (with a handoff). `{"ok": true, …}` |
| `POST /api/brass/talk` | Owner only. `{"text"}` → `{"ok": true, "reply"}`, one small model call; 502 if it fails. |

## The cat (Vellum)

| Endpoint | Answer |
| --- | --- |
| `POST /api/cat/parse` | `{"text": "feed cat", "at": [x, y], "cat": <snapshot>}` → `{"ok", "verb", "text", "effect", "model": false, "cat"}`: a line typed after "Interact with Vellum" in the right-click menu. Scripted, never a model; with no object named, it means Vellum. |
| `POST /api/cat/<action>` | `<action>` is `pet`, `feed`, `play` or `call`. `{"at": [x, y], "cat": <snapshot>}` → the result and `"cat"`. 400 when too far away. |

## The client reporting to the server

The few places where the client tells the server what happened on screen. Keep this list short: it is
where the two sides can disagree.

| Endpoint | When |
| --- | --- |
| `POST /api/tally` | Owner only. Where Tally is and what she is doing (`x`, `y`, `level`, `doing: {kind, why, name, firm_until}`, `pose`, `goal`), so she is there after a restart. |
| `POST /api/cat` | The cat's snapshot (position, mood), owner's game. |
| `POST /api/brass/seen` | `{"errand"}`: Brass's walk to the notice board has been shown. Answers Brass's state. |
| `POST /api/brass/fetched` | `{"errand"}`: the imp reached Brass. Answers Brass's state. |
| `POST /api/activity` | `{}`: the owner did something; the idle timer starts again. |
| `GET /api/screenshot` | Asked about once a second: the picture Tally wants now (`{"id", "frames", "interval_ms", "focus", "strip", "zoom", "at"}`), or `{}`. Asking marks the client as running, so Tally's take_screenshot can say when the game isn't (screenshot.py). |
| `POST /api/screenshot` | `{"id", "frames": [base64 PNG], "width", "height", "focus"?, "note"?, "zoomed"?}`: the frames for that request, drawn from the game's own viewport at the 960x540 base picture or a crop of it, never the desktop. 1 to 8 frames, or none with a `note` when the focus is on a floor the screen isn't showing (Tally then gets the note, no picture); 400 for an unknown id or a non-PNG. Answers `{"ok": true}`. |
| `POST /api/tick` | Owner only in effect. The game state (`tally`, `player`, `here_minutes`, `doing`, `why`, `recent`, `recent_reply`, `cat`); a small model answers `{"go", "at", "say", …}` with where Tally goes next. `{"skipped": "off"}` when check-ins are off. |
| `POST /api/quit` | Owner only. `{"cue": "quit" \| "door"}`: close the conversation, answer, then the server stops. |
| `POST /api/quit_when_done` | Owner only, client mode (404 otherwise). `{"cue"?: "quit" \| "door"}`: "Quit when done". The server starts no new errand, closes the conversation in the background when a cue is given, and once the client's end of stdin closes it stops as soon as the running errands have finished (at most the errand timeout plus 5 minutes). Answers `{"ok", "running": [{"id", "title"}]}`. |
| `POST /api/client/attach` | Client mode only. A client reopened while the server was finishing: it stays, and the queue runs again. Sent by the relay (below). |
| `POST /api/client/gone` | Client mode only. The attached client has closed: the same as the first client's stdin closing. |

**Reopening while the server finishes.** A client-mode server writes `client.json` (port and token,
mode 0600) in the state folder and removes it when it stops. A second `--client` start that finds the
state folder locked reads it, checks `/api/health`, calls `/api/client/attach` and sends that server's
port and token as its own handshake, then stays as a relay: when its stdin closes it calls
`/api/client/gone`. No second server starts, and the running one is not killed.

## Ledger, errands and the board (owner only)

| Endpoint | Answer |
| --- | --- |
| `GET /api/pending` | `{"mode", "pending": [changes and errands waiting, errands with "estimate"], "size"}` |
| `POST /api/pending/<id>/approve` | `{"when": "now" \| "room"}` → `{"ok", "message"}`; 409 on a ledger error. |
| `POST /api/pending/<id>/reject` | `{"ok", "message"}` |
| `GET /api/queue` | `{"running", "scheduled", "next_check", "usage", "text"}` |
| `POST /api/queue/<id>/up`, `/down`, `/now` | Move a queued errand, or start it now. The queue again, with `"message"`; 409 when not possible. |
| `GET /api/errands` | `{"errands": [{id, kind, title, status}]}`, the last 20. |
| `GET /api/board` | `{"items": [{id, title, kind, where, updated}]}`; the queue's own paper first when errands are on. |
| `GET /api/board/report/<id>` | One errand's report: `id, kind, title, brief, status, result, branch, commits, cost_usd, est_usd, tokens, approved, finished, cost_line`. |
| `GET /api/board/file/<id>` | A file pinned to the board, as itself (Markdown, HTML in a sandbox, images). |
| `GET /api/brass` | Where Brass should be: `{"present", "name", …}` |

## The owner's settings

| Endpoint | Answer |
| --- | --- |
| `GET /api/paintings` | Tally's paintings (atelier.py): `{paintings: [{id, caption, prompt, made, date, hung: {at, level, face} or null}], today, per_day}`. Owner only. |
| `GET /api/paintings/<id>.png` | One painting's picture (PNG). Owner only. |
| `GET /api/art` | The art versions kept for each piece (obsidian_vault/art.py): `{pieces: {piece: {chosen, versions: [{id, title, note, tiles, files, preview, lights}], rooms}}}` (`rooms`: `{room id: version}` for rooms with their own; only `walls` and `floor` can have any); `lights` is `{tile id: light fields}` the version brings (often empty). `chosen` is `""` (the installed art), a version id, or `"drawn"`. |
| `POST /api/art` | `{piece, version, room?}`: show that version (`""` the installed art, `"drawn"` no file). With `room`, that room's own `walls` or `floor` (`""`: follow the vault-wide one again). `{"ok", "text", "pieces"}`; 400 when there is no such piece or version. The game then fetches `/api/world` again, whose `asset_paths` say where each drop-in file now is; a reply in which Tally used `use_art` ends with a `world` event, as for furniture. |
| `GET /api/character` | `{owner, companion, owner_portrait, timezone, uploaded}` |
| `POST /api/character` | Names, time zone, portrait upload. `{"ok", …names, timezone}`; 400 on bad input. |
| `GET /api/settings` | The settings window's view: vault folders and options. Holds the owner's own paths, so it has no stored example. |
| `POST /api/settings` | Save them. `{"ok", "changed", …}`; 400 on bad input. |
