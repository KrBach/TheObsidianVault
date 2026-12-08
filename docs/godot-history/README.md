# The Godot client, as it was built

One entry per pull request with a picture of what changed: the scenario pictures each step stored as
known-good (scripts/godot_check.py). The list Tally sees with the `game_history` tool is in `entries/`, one file per PR
(`entries/<pr>.json`: `{"pr", "date", "title", "what", "pictures"}`, pictures beside this README), so
two PRs never conflict over it. **Add an entry with every PR that changes what the game looks like.**
The sections below stop at PR #115; later PRs are in `entries/` only.

## PR #59: The test harness (2026-11-30)

The Godot client's first screen: it starts the game's server and checks it; scenario pictures begin here.

![The test harness](pr59-shell.png)

## PR #60: The world (2026-11-30)

The vault drawn in Godot: floors with variety, furniture back to front, sprites; no light yet.

![The world](pr60-world.png)

## PR #61: Lighting (2026-11-30)

Each room's own light, firelight that flickers, glowing flecks, the edges darkened.

![Lighting](pr61-world.png)

## PR #62: The owner walks (2026-11-30)

OWNER appears at the front door with a lantern and can walk; walls in front fade.

![The owner walks](pr62-world.png)

## PR #63: Tally, and talking (2026-11-30)

Tally stands in the vault; OWNER can talk to Tally and the reply streams in.

![Tally, and talking](pr63-talk.png)

## PR #65: Alagard lettering (2026-11-30)

The gothic pixel font Alagard (by Hewett Tsoi) for all text; a framed talk box.

![Alagard lettering](pr65-talk.png)

## PR #67: Portraits (2026-11-30)

OWNER's and Tally's portraits beside the talk box.

![Portraits](pr67-talk.png)

## PR #68: Right-click menu and cursor (2026-11-30)

A right-click menu for every spot, and a pixel gauntlet as the pointer.

![Right-click menu and cursor](pr68-menu.png)

## PR #69: OWNER's second look (2026-11-30)

The dialogue only while talking: Tally on the left, OWNER on the right; Tally's moving portraits.

![OWNER's second look](pr69-talk.png)

## PR #70: The ledger (2026-11-30)

The ledger: what waits for OWNER, each change shown, to approve, schedule or reject.

![The ledger](pr70-ledger.png)
![The ledger](pr70-ledger_entry.png)

## Vellum and Brass (2026-12-01, branch godot/residents)

Vellum the cat and Brass live in the Godot client again: Vellum sits by a brazier near the front door, in its own colours.

![Vellum and Brass](residents-world.png)

## PR #74: Sitting and lying (2026-12-01)

Tally really sits, lies down and walks in place when settling (here lying on the couch, and sitting in the chair by the still pool).

![Sitting and lying](pr74-settle.png)
![Sitting and lying](pr74-settle_sit.png)

## PR #75: The notice board (2026-12-01)

The notice board: errand reports, pages from 'Claude outputs' and pinned links, opened with B or at the board in the Entrance Hall.

![The notice board](pr75-board.png)

## PR #76: The game menu (2026-12-01)

The game menu (Esc), with the browser's entries: a new conversation, the ledger, and quitting with Tally's handoff; the screens the Godot client does not have yet are greyed out, with why.

![The game menu](pr76-game_menu.png)

## Board and menu buttons (2026-12-01)

Two buttons under the ledger flag at the top right, in its style and size: the notice board (as B) and the game menu (as Esc). Top to bottom: ledger, board, menu.

![The ledger, board and menu buttons](hud-buttons-world.png)

## PR #78: Pictures on the notice board (2026-12-01)

Pictures from 'Claude outputs' open on the notice board instead of an empty paper, scaled to fit the panel (here a cushion).

![Pictures on the notice board](pr78-board_image.png)

## PR #81: 960x540, in whole steps (2026-12-01)

The picture stays 960x540 and grows only in whole steps (twice on a 1920x1080 screen, as here), with dark bars when the window is a size in between, and shrinks to fit a smaller window; the window keeps its size between runs. At its own size it looks the same as before.

![960x540, in whole steps](pr81-x2-talk.png)

![960x540, in whole steps](pr81-x2-board.png)

## PR #82: A bigger talk box (2026-12-01)

A wider, taller talk box with a Close button and the keys in its frame (Esc: close, Enter: send, Shift+Enter: new line); the text gets smaller where the window is scaled up enough to keep it crisp, and E makes the box larger still.

![A bigger talk box](pr82-talk.png)

## PR #84: You sit down (2026-12-01)

OWNER sits and lies down: x sits (here, or at the nearest seat), z lies down, again to get up; the right-click menu sits you on a chair or lies you on the couch, and Tally hears your posture (here in the chair by the still pool).

![You sit down](pr84-owner_sit.png)

## PR #85: The Character window (2026-12-01)

The Character window from the game menu: your name, your companion's name, your portrait (a picture from disk, or none), the time zone and the password; saved names change everywhere at once.

![The Character window](pr85-character.png)

## PR #86: The Settings window (2026-12-01)

The Settings window from the game menu: the vault folders (found or not), the browser for session errands, when the talk closes when idle, and the usage limits the errand queue keeps to (here with made-up values).

![The Settings window](pr86-settings.png)

## PR #87: The test room (2026-12-01)

The test room (F9, or the game menu): pick a tile and see its drop-in file next to the art drawn without it, at every zoom, in the dark, in bright light and by a fire, with a third column without the file's glow mask (here the glint floor).

![The test room](pr87-testroom.png)

## PR #90: The errand imp (2026-12-01)

The errand imp: it runs out of the vault with each errand's brief, comes back in with the report and pins it to the notice board with a flourish, and fetches Brass for code errands (here crossing the Entrance Hall with a report).

![The errand imp](pr90-imp.png)

## PR #93: Laps (2026-12-01)

Vellum on laps: a sleepy cat may pick the lap of someone sitting, as fond as it is of them; it sleeps there until they stand, then hops down, offended (here on Tally's lap in the chair by the pool).

![Laps](pr93-lap.png)

## PR #94: Moving art (2026-12-01)

Any drop-in can move: frames beside it (`<id>_f1.png`… loop, `<id>_r1.png`… play now and then) are played by the client, each place in its own phase and a piece's cells together; figures breathe and blink the same way. Groundwork only, no pictures yet.

## PR #88: The first sprites: the fireplace (2026-12-01)

The first sprite test: the fireplace. Single cells joined badly (a fireplace between two stone blocks, left); one wide piece painted over a drawn guide and cut into the three cells reads as one fireplace (right, dropped in for the preview). Candidates only, nothing installed.

![The first sprites: the fireplace](pr88-fireplace.png)

## PR #89: Sprites: the bell, the notice board, the door (2026-12-01)

The second sprite test: the brass bell, the notice board and, from one sheet, door thresholds, the welcome mat, loose papers and compass roses (here dropped into the Entrance Hall). Candidates only, nothing installed.

![Sprites: the bell, the notice board, the door](pr89-hall.png)

## PR #96: Art versions (2026-12-01)

Candidate art is kept in versions and swapped live: the test room (F9) has a row of buttons for the piece (installed, each version, drawn), and Tally can show the versions' pictures and swap them. The joined fireplace with its moving fire is installed in the Hearth.

![The test room on the fireplace, its versions in a row](pr96-testroom_art.png)

![The fireplace in the Hearth](pr96-hearth.png)

## PR #97: Furniture brings its own light (2026-12-01)

Each piece carries its light wherever Tally puts it: steady, flickering, pulsing, a rare flash or a slow colour shift, in any colour, with a halo. The first two new pieces, in the dark Archive: a blue scrying orb that breathes and an arcane lamp post whose green crystal drifts between two greens.

![The scrying orb and the arcane lamp post in the Archive](pr97-orb-lamp.png)

## PR #98: On furniture (2026-12-01)

Small things stand on tables, desks and shelves, set there by Tally like any piece: a small scrying orb with its own blue pulse, and six trinkets (a cat figurine with glowing eyes, a teapot, a candlestick, a brass candle holder, a mantel clock, a potted plant). Inspecting the furniture says what is on it.

![Trinkets on the Scriptorium desks](pr98-trinkets.png)

![The small orb on the library table](pr98-small-orb.png)

## PR #100: Tally's test notes (2026-12-01)

look_closer looks at a 5 x 5 square around Tally (diagonals too) and previews a placeable piece before it is placed (piece=…); OWNER's inspect names what stands on any cell of a long table.

## PR #101: Tally's desk, four versions (2026-12-01)

Sprite run 1: four desks with the ledger, each painted as one piece over a three-cell guide and cut into cells (a new right-end tile, desk_side_e); swap them with use_art.

![Tally's desk, four versions](pr101-desks.png)

## PR #102: Braziers and candles (2026-12-01)

Sprite run 2: two braziers and two reading candles, every flame a 6-frame loop with a glow mask; the iron-stand candles in the library here.

![Braziers and candles](pr102-candles.png)

## PR #103: The map table (2026-12-01)

Sprite run 3: one map-table cell that tiles across all 18 cells, in three versions; the vault plan in the Map Room here.

![The map table](pr103-map-table.png)

## PR #104: Library shelves (2026-12-01)

Sprite run 4: four bookcase versions, one built into a stone alcove; the brass-and-curios one fills the library here.

![Library shelves](pr104-shelves.png)

## PR #105: Seats (2026-12-01)

Sprite run 5: chairs (each in both facings), a settee, a bench, a hammock and a cushion; the armchair and settee by the pool here.

![Seats](pr105-seats.png)

## PR #106: The obsidian pool (2026-12-01)

Sprite run 6: three pool versions; the obsidian one joins into one surface and shimmers, its ink veins self-lit.

![The obsidian pool](pr106-pool.png)

## PR #108: Vellum heads somewhere (2026-12-02)

Vellum's "jump" was a walk (32 steps in about 17 s); Tally's line now says where the cat is heading: "on its way to its cushion, in the Hearth".

## PR #109: Arrival check-ins (2026-12-02)

Reaching a place they chose, Tally looks around (the look_closer view) and decides again: go on, settle, tend the cat, place or clear a piece, or stop; up to 8 in a row, each step in the moves log.

## PR #110: The plan's real usage (2026-12-02)

Tally's usage line leads with the plan's own figures (the 5-hour block and the week, from Claude Code's rate_limit_event) before the API-price estimate.

## PR #111: The Atelier (2026-12-02)

Tally paints small pictures to mark what happened in the vault (a few a day, kept outside the repository) and hangs them on the walls; an easel to place. Here a sample picture on the Hearth's north wall.

![The Atelier](pr111-atelier.png)

## PR #112: Glow layering (2026-12-02)

Glows are drawn in depth order: what stands in front of a fire covers its glow. Left: the brazier's glow on the wall in front of it; right: fixed.

![Glow layering](pr112-glow-before-after.png)

## PR #113: Stairs (2026-12-02)

Stairs: OWNER, Tally and Vellum go up and down between the vault's floors. Here OWNER has just gone down the stairs in the Archive into the cellar.

![Stairs](pr113-cellar.png)

## PR #114: The Atelier (2026-12-02)

The Atelier, Tally's round room up the stairs from the Hearth: tall windows on the north wall, a skylight over the easel, the west wall bare for paintings. The light follows the real time of day: white at noon, gold at dusk, moonlight at night (left: noon, right: night).

![The Atelier at noon](pr114-atelier-noon.png)
![The Atelier at night](pr114-atelier-night.png)

## PR #115: The cellar, the scrap room (2026-12-02)

The cellar becomes the scrap room: bigger, with crates (things can stand on them), barrels, heaps of scrap and stone columns holding the vault up; dark, but readable by candlelight.

![The cellar](pr115-cellar-scrap.png)
