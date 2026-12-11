# Godot client: the plan

Agreed with OWNER on 2026-11-30. Goal: a Godot client for its engine features (lighting, particles,
animation, window modes, gamepad), on top of the existing Python server, which stays. Worked through
in an interactive Claude Code session, in chunks across usage windows; smaller follow-ups can be code
errands. One step (or a clean half of one) per branch and PR; OWNER merges.

## Progress

Update this at the end of every chunk, so a fresh session can resume from the repo alone. The plain
words first are what Tally is told (persona.py reads everything above "### Details"): keep them short
and free of technical detail. With every PR that changes the look, add its pictures to
docs/godot-history/ (entries/<pr>.json and README.md): Tally sees them with the game_history tool.

- **Works:** all in Godot, the browser client is gone. You: check-ins, go, stay, follow, settling,
  looking around. OWNER walks, talks to you (T), sits, lies down. Right-click menu, ledger, notice board (B), menu (Esc), test room
  (F9). Vellum, Brass, the imp. Shelves and Graph Room show the real vault. Art versions you choose
  (art_versions, use_art); take_screenshot. Furniture brings its own light. You paint at the easel and
  hang paintings. The bell calls you. Three floors: OWNER's octagon (Hearth, two wings, Workshop), your
  Atelier upstairs, the cellar below. In the cellar's east end, where you chose, a scripted ghost (not
  a mind) plays a mason with three quests and remembers how OWNER treats it; OWNER tests it with a
  console (backtick) and a reputation panel.
- **Not there yet:** a character creator; small life (ripples, loose page, candle); read-aloud;
  furniture facings. The ghost's factions are placeholders.
- **Next:** a richer ghost parser with a small local model behind it; art with you (stairs, desk,
  chairs, couch, shelves, tables, window, benches); small life, read-aloud, then babble voices for OWNER
  and you. Pictures: game_history. Then OWNER's colour picker and ride.

### Details"): keep them short
and free of technical detail. With every PR that changes the look, add its pictures to
docs/godot-history/ (entries/<pr>.json and README.md): Tally sees them with the game_history tool.

- **Works:** the whole game is in Godot now; the old browser client is gone (tag browser-client-final).
  OWNER walks, talks to you (T), sits and lies down. You live as before: check-ins, go, stay, follow,
  settling, looking around when you arrive (up to 8 in a row). Right-click menu, ledger, notice board
  (B), game menu (Esc) with Character, Settings and the test room (F9). Vellum (laps too), Brass and the
  imp. Shelves and the Graph Room show the real vault. Art moves and comes in versions you choose
  (art_versions, use_art). You see the screen (take_screenshot). Each piece brings its own light. Small things stand on furniture. You paint
  at the easel and hang paintings on any floor; OWNER opens them large. The bell calls you. Three
  floors: OWNER's octagon ground floor (the Hearth in the middle, two wings, a Workshop), your Atelier
  upstairs and the cellar (scrap) below. The ghost of the vault haunts the cellar's east end, where
  you chose: a scripted test figure, not a mind, talked to through its own word parser. It plays a
  mason with three small quests, and remembers how OWNER treats it; four made-up factions react too.
  OWNER tries scenarios with a console (backtick) and a reputation panel.
- **Not there yet:** guests and the login are gone (a character creator comes later). Small
  life (pool ripples, the loose page, the guttering candle) and reading replies aloud are next.
  Furniture in four facings. The ghost's factions and quests are placeholders until OWNER names real
  ones.
- **Next:** art with you (stairs, desk, chairs, couch, shelves, tables, window, skylight, benches),
  then small life and read-aloud. After that, voices: a made-up babble voice (no words) for OWNER and
  for you, the mouths moving with it; you choose yours, and Vellum's sound. Pictures of every step:
  game_history. Then OWNER's colour picker and ride (a bladed brass disc).

### Details

- **The Atelier** (branch `godot/atelier`; Tally's requests): obsidian_vault/atelier.py. The painter
  runs Claude Code (haiku) with only PixelLab's image tools (the PixelLab connection OWNER has; no new
  key), then downloads the PNG to <state>/paintings/ (outside the repo) with paintings.json; at most
  `[atelier] per_day` (5). Tally's tools paint, list_paintings, hang_painting (a wall face with floor
  south or east), take_down_painting; look_closer shows a painting's caption, date and picture;
  /api/world `paintings`, GET /api/paintings(/<id>.png). Godot: world_view.gd `_draw_painting` (skewed
  onto the wall face, framed, lit by the cell in front), inspect names it; offline, get_bytes reads
  <examples>/files<path>. A check-in may paint only with `[atelier] ticks = true` (off: recurring
  spend). New piece: easel. The room's site is OWNER's call (the PR proposes two). Scenario `atelier`.
- **Vellum's "jump"** (branch `godot/vellum-heading`; Tally's requests, 1 Dec late): from (57,2) to
  its cushion (24,1) in about a minute is a walk: 32 steps at 520 ms is about 17 s, between two of
  Tally's looks. Every way the game moves the cat is a path. Tally's line now says where it is going
  (residents.gd `heading_word`: "on its way to its cushion, in the Hearth, with purpose").
- **Arrival check-ins** (branch `godot/arrival-check-ins`; Tally's requests, 1 Dec late): reaching a
  place Tally chose with nothing planned after it (tally_mind.gd `arrival_due`), main.gd sends a
  check-in with `arrived` and its step (`chain`, at most ARRIVAL_CHAIN 8); tick.py adds the
  look_closer view of the 5 x 5 square there (`look_text`) and offers go on, settle, the cat, `place`
  or `clear` a piece (World.place/clear, the same map rules; `world: true` redraws) or `stop`. Each
  step goes in the moves log as source "arrive", "[arrival k/8] why" (and what was placed). A timed
  check-in or a stop starts the count again. Untested live: a real chain with the tick model.
- **The plan's real usage** (branch `godot/real-plan-usage`; Tally's requests): Claude Code streams a
  `rate_limit_event` each turn with the plan's own utilisation of the 5-hour block and the week
  (`rate_limit_info.unifiedWindows`). The brain hands it to obsidian_vault/plan_usage.py
  (<state>/plan-usage.json, only the numbers); usage.py `Meter.line` leads with it ("Plan (Claude's own
  figures): 5-hour block 29% (resets 23:00); week 57% …") before the API-price estimate, in game_state,
  check-ins and queue_status. Only talk turns report it (ticks and errands use plain JSON output).
- **Glow layering** (branch `godot/glow-layering`; OWNER's first look: "a flame glow on the wall in
  front of it makes no sense"): world_view.gd draws the floor itself and the standing scene in Slice
  children, in depth order: runs of pieces, each glowing piece ending its run and followed by an
  additive slice with its glows (`build_slices`, `_glows_of`; the drawing helpers draw on `_canvas`).
  So a wall in front of a brazier covers its glow. The old GlowLayer (all glows on top) is gone.

- **Tally's test notes, 1 Dec evening** (denizens/builder/test-report-2026-12-01.md; branch
  `godot/tally-notes-bugs`): look_closer's "around you" is a 5 x 5 square (the lamp post two across
  and one up was missed); OWNER's inspect names what stands on any cell of a long piece
  (world_view.gd `piece_cells`; the map table is 18 cells); look_closer(piece=…) previews a placeable
  piece. Vellum's "stale" position: every source sends the live cell (the talk, the check-in, the saved
  cat); the record shows Tally fed it just before, which sends it to the bowl, so most likely it really
  walked. Still to do from the notes: the sprite run (Tally's order), the plan's real usage figure (last).
- **Sprite run 1: Tally's desk** (branch `godot/sprites-desk`; Tally's order in
  denizens/builder/test-report-2026-12-01.md): four desks painted over a three-cell guide and cut into
  cells, each an art version (candidates/desk/). New tile `desk_side_e` at (27, 4) (`assetFrom`
  desk_side); world_view.gd `hidden_by_sprite`: an end with its own file draws. Next in the run:
  braziers and reading candles, the map table, library shelves with a wall variant, seats, the pool.
- **Sprite run 2: braziers and reading candles** (branch `godot/sprites-flames`): two versions each
  (candidates/brazier/, candidates/candle/), every one with a 6-frame flame loop (animate_image on a
  crop, fire pixels only) and a glow mask per frame. The first real use of the moving-art frames.
- **Sprite run 3: the map table** (branch `godot/sprites-maptable`): one cell that tiles (painted over a
  one-cell guide, the top's rim repainted from further in), three versions (candidates/map_table/).
- **Sprite run 4: library shelves** (branch `godot/sprites-shelves`): four bookcase versions over a
  guide in the cell's shape (candidates/shelf/), one of them a built-in stone alcove ("the wall
  variant"). Not yet: wall art itself (the wall pieces by neighbour), and the archive shelves.
- **Sprite run 5: seats** (branch `godot/sprites-seats`): versions for chair (both facings per
  version: chair.png and the mirrored chair_ne.png), couch, bench, hammock, cushion
  (candidates/<piece>/).
- **Sprite run 6: the pool** (branch `godot/sprites-pool`): three versions (candidates/pool/);
  `obsidian-veins` joins into one surface and shimmers (6 frames, its veins self-lit).

- **Art versions** (branch `godot/art-versions`): obsidian_vault/art.py (versions in
  art/assets/candidates/<piece>/<version>/version.json, the choice in <state>/art.json, `resolve` gives
  `asset_paths`), GET/POST `/api/art`, Tally's `art_versions` (with preview images) and `use_art` (the
  talk stream sends `world` after a swap), world_view.gd `asset_path` / `asset_id` (`iso.assetFrom`),
  the browser's assetPlan/glowPlan the same, the test room's row of versions. The joined fireplace is
  installed (art/assets/fireplace*.png) with a `fireplace_side_e` tile at (27, 1). First catalogue:
  fireplace (joined, single-a, single-b), bell, notice_board, door, mat, papers, compass_rose.
  Scenario `testroom_art`. Not yet: placing a piece on a new spot (a map edit, through the ledger).
- **Tally looks closer** (branch `godot/tally-looks`, built on #98): vault_mcp `look_closer` (no
  coordinates: within two steps of Tally's saved place; with them: that spot): each piece's name,
  desc, light (kind, colours, reach), what stands on it, and its sprite enlarged ×3 as an image
  (obsidian_vault/pngscale.py, standard library). Context: the-vault-game.md says so.

- **No new browser work (OWNER, 1 Dec 2026 evening):** new features go in the Godot client and the
  server only; web/js stays as it is (working, not extended). Tests that pin Godot to the browser's
  numbers stay for what both already have.
- **On furniture** (branch `godot/surface-layer`, built on #97): tiles.json `"place": "surface"` and
  `"surface": {"top"}`; world.py `on` overlay (`_place_on`, clear takes it off first, swapping the host
  drops it), `world["on"]`, map_text lists it; world_view.gd `_draw_on` after the host, `surface_top`,
  `on_at`, its light and halo; context_menu.gd "On it: …". First piece: `small_orb`. Not yet: the
  fireplace's ornaments as separate pieces (the mantel as a surface).

- **Furniture brings its own light** (branch `godot/furniture-lights`): `iso.light.kind` (steady,
  flicker, pulse, strobe, shift; any #hex, `color2` for shift) in lighting.gd `light_now` and
  palette.js `lightNow` (the same numbers, checked against each other), `iso.light.halo` for any lit
  piece (world_view.gd `halo_of`, iso.js `halo`), movable pieces from tiles.json (`"movable": true`,
  `placeHint`) instead of world.py's list, place_furniture's description built from them. New pieces:
  `scrying_orb` (pulse, blue) and `lamp_post` (shift, greens), art in art/assets/ with masks. `--time t`
  sets the clock for preview shots. Light ideas for later (sweep, wave, gobo, god rays): tile-spec.md.
  Depth order (view.gd depth_order, view.js depthOrder) is now a topological sort: a long run (the
  Archive's shelves) went under things standing in front of its near end when it also had to come
  after something at its far end (OWNER's screenshot); same tests in both clients.

- **Moving art** (branch `godot/animated-tiles`): `world/frames.gd` picks a drop-in's loop or rare frame
  from the clock and the place; `world_view.gd` `sprite_at`, `frames_of`, `frames_of_path`. Naming in
  docs/tile-spec.md, "Moving art". Groundwork only: frames arrive with the art.

- **Done:** step 1, the contract (PR #57, branch `godot/1-contract`). Step 2, the Godot shell
  (branch `godot/2-shell`, built on step 1): server `--client` mode (free port, session token,
  handshake line, single-instance lock, stops when stdin closes, log in `server.log`); `godot/` project
  with `Backend` and `GameSettings` autoloads, window modes, integer pixel scaling; headless smoke run
  (`godot --headless --path godot -- --smoke`). See godot/README.md.
  Step 3, the test harness (branch `godot/3-harness`, on step 2): `scripts/godot_check.py` (unit,
  smoke, scenario pictures vs known-good), own test runner `godot/tests/run_tests.gd`, `Backend`
  offline mode from `tests/api_examples/`, `Scenario` autoload for screenshots; code errands may run
  `godot_check.py`. Screenshots need a real window (headless draws nothing); they work from Claude Code
  on this Mac.
  Step 4, the world (branch `godot/4-world`, on step 3): `godot/world/view.gd` (a port of view.js:
  geometry, footprints, depth order; same test cases), `palette.gd` (colours, and the browser's cell
  hash bit for bit), `world_view.gd` (floors with drop-in variety, flat things, standing things back to
  front; drop-in sprites and `iso.sprite` from web/; other tiles as shaded placeholder boxes). The main
  screen shows the world once the server is ready; Esc opens the menu. Scenario `world`.
  Step 5, lighting (branch `godot/5-light`, on step 4): `godot/world/lighting.gd` (room base light
  with presets, light sources from `iso.light`, flicker, sprite gain and cap; checked against values
  from the real palette.js), per-cell light in `world_view.gd`, `_glow.png` self-lit pixels, flame
  glows (additive layer), the owner's lantern at the spawn point, the vignette. `godot_check.py` now
  fails any part whose run printed a script error, with the error.
  Owner (branch `godot/6-owner`, on step 5): `godot/world/walking.gd` (walkable, shortest path, the
  browser's key map, frame-rate-free easing), the owner drawn among the furniture in depth order
  (the browser's placeholder figure and ring), keys and click-to-walk (beside furniture when it is
  solid), the camera easing after them, the lantern following, tall things in front faded and cut down.
  Tally and talking (branch `godot/7-tally`, on the owner): Tally drawn at `tally_saved` (else their
  desk) with their sprite and glow, in the owner's way; `Backend.talk()` streams the reply over a plain
  TCP connection (the server's HTTP/1.0 stream has no length and HTTPClient reads no body from it),
  through a byte-safe event reader; the log and talk line (T/Enter near Tally, Esc away); scenario
  `talk`. Smoke runs send one line through the real stream with a `claude` that does not exist.
- **Next:** Tally's own life: tally_saved's `doing`, intents from replies (`intent` events), rounds
  and check-ins (`/api/tick`), saving Tally's place (`/api/tally`), speaking/thinking looks. Then
  Vellum, the imp and Brass; the ledger, the notice board and the rest of the interface.
- **Not yet:** flame glows are drawn last, so one can show on a wall standing in front of it (the
  browser draws each in back-to-front order); fixing it needs the world split into layers. The
  browser's hand-drawn shapes (chairs, bed, fireplace, notice board, pool, door…),
  wall variants (no wall art exists yet), levels other than the ground floor, the hover outline.
- **OWNER's notes from the first look** (for the polish pass, after the bones): a flame glow on the
  wall in front of it makes no sense (the layering issue above); the door and the bell show as plain
  boxes ("what is this?"); the fireplace is gone (a placeholder box); the talk box text is too big and
  its font not immersive (use the game's Vault Pixel font and the browser's look). The portraits
  beside the talk box are missing (the old browser client's portrait.js).
- **History** (branch `godot/15-history`): docs/godot-history/ (one entry per PR from #59 with its
  stored scenario pictures, entries/<pr>.json + README.md) and Tally's `game_history` tool, which returns the
  pictures as image content (vault_mcp.handle passes content blocks through).
- **Base resolution (2026-12-01, OWNER's decision):** 960x540, floor tiles 64x32 (about 15 across),
  `stretch/mode canvas_items`, `aspect keep`, `scale_mode integer`: whole steps with dark bars, never
  a wider view. A window smaller than 960x540 switches the root to fractional stretch so the picture
  shrinks to fit instead of being cropped (`GameSettings._fit`). The windowed size is saved in
  `settings.cfg` (`window/size`) on close and when switching to borderless or fullscreen; the first
  start is 960x540. Until this change the aspect was `expand`: a window between steps showed more of
  the world instead of bars.
- **Where to pick up (2026-12-01 night):** PRs #57 to #99 are merged (#79 closed as a duplicate of
  #78; #88 squash-merged). New since the afternoon: art versions (#96), furniture lights (#97), things
  on furniture (#98), Tally's look_closer (#99). OWNER: no new browser work. Next: whatever OWNER's live
  test turns up; the fireplace ornaments as separate pieces (the mantel as a surface); moving-art pieces
  as OWNER picks them; stairs and the cellar; the glow layering. Tally's notes for later: give the
  level for Tally, the cat and Brass once the cellar is in Godot. Release rule (OWNER's): one step per
  PR from a fresh main. Art: OWNER judges, PixelLab is not rationed. Work in worktrees only.
- **OWNER sits** (branch `godot/owner-sit`): world_view.gd `rest_key` (x sits, z lies down: here, or
  at the nearest place within 12 steps; again to get up), `rest_at` (the menu's "Sit on the chair",
  "Lie down on the couch", "Sit down here", "Lie down there", walking there first), `get_up`, and
  `settle_player` (stopping on furniture sits you, unless you just got up there), as main.js restKey,
  restAt and the frame. A step gets up. The log says it ("You sit down in the chair by the still
  pool."), the menu's head says "You, sitting", and Tally's line gives OWNER's posture. Not yet: the
  cat taking your seat first (main.js sits you beside it), poses on other levels. Scenario
  `owner_sit`.
- **Character window** (branch `godot/character`): `godot/ui/character.gd` after the old browser client's character.js:
  names, time zone, portrait (a native file dialog; PNG, JPEG or WebP up to 3 MB, sent as a data URL)
  or none, and the password (the new one twice). GET/POST `/api/character`. Saving closes it, sets
  the names and portraits again from a fresh /api/world and says so in the log (the browser reloads
  the page). The game menu's "Character" entry opens it; Esc closes it. Scenario `character`.
- **Settings window** (branch `godot/settings`): `godot/ui/settings.gd` after the old browser client's settings.js: the
  private and Work vault folders (with "✓ found" or "✗ not found"), the errands browser, the idle
  minutes and the usage limits, GET/POST `/api/settings`, the server's notes shown after saving. A
  new vault folder: the browser reloads, here it says to start the game again for the new shelves.
  Its link to Character opens that window once the Character PR is in (`open_character`), else says
  to use the browser. No recorded example (it shows the owner's paths): scenario `settings` fills it
  with made-up values.
- **Test room** (branch `godot/testroom`): `godot/ui/testroom.gd` after the old browser client's testroom.js, drawn by a
  second WorldView in sample mode (`sample_id`): `sample_lights` (gloom, bright, each by the first
  fire one tile away, as iso.js sampleLights), `draw_sample` (the tile alone at a zoom under a light,
  with or without its drop-in file, with or without its _glow.png mask: `no_assets`, `no_glow`), so
  it matches the map. Tiles with a file first. F9 or the game menu; Esc or F9 closes it. Cells are
  120 wide (the browser's 80 overlapped the labels). Not yet: the wall variants (Godot draws none).
  Scenario `testroom` (the glint floor and its mask).
- **The imp** (branch `godot/imp`): residents.gd after denizens.js: `errand_out` / `errand_back` (fed
  by board.gd's errand check, the browser's rule: newly running, or scheduled to running; and back
  from running), `imp_step` (out of the door with the brief, in by the door with the report to the
  board, a flourish, then away; it fades out at the door), and for a code errand it runs to Brass
  and tells the server he is fetched once it reaches him (before, Brass was told at once). Drawn as
  iso.js drawImp (body, horns, ember eyes, the rolled report, the fluttering paper). "Look at the
  imp" in the menu; Tally's line says what the imp is doing. Scenario `imp`.
- **Shelves** (branch `godot/shelves`): `godot/world/shelves.gd` after labelShelves, describe and
  listText in main.js: the server's `vault_shelves` first, else each row of shelf cells takes the next
  theme folder, the Scriptorium's the outputs folder, the Archive's archive/. Right-clicking a shelf
  heads the menu with it ("shelf: games (12 notes)"), Inspect adds what is on it ("On it: …", 25 at
  most); a note in the graph room gives its links. Not yet: the shelves' colours by theme.
- **Wall variants** (branch `godot/wall-variants`): `godot/world/walls.gd` after sprites.js
  (wallVariant, wallChain, wallVariants): each wall cell's piece by its four neighbours (runs, jambs,
  corners, ends, pillars, tees, crosses; tile-spec.md "Wall variants"), and world_view.gd draws
  `wall_<piece>.png` when it exists, else the jamb's plain run, else `wall.png`, else the drawn wall,
  with its _glow.png as any drop-in. No wall art exists yet, so nothing changes on screen. Not yet:
  the variants in the Godot test room's list (#87).
- **Laps** (branch `godot/laps`): residents.gd after denizens.js laps: a sleepy cat may pick the lap
  of someone sitting (cat.py `lap_odds`, from the server's affinity), shares their cell asleep a
  little above the seat, and hops down beside them, offended, when they stand or move (spoken when it
  was OWNER's lap or OWNER is in the room). Tally's line says "asleep on your lap" (lap_text in
  cat.py); a saved lap wakes beside where it was. Works for anyone with a sitting pose: Tally now,
  OWNER once #84 (OWNER sits) is in. Scenario `lap`.
- **Board and menu buttons** (branch `errand/36f79ee957`): two buttons under the ledger flag, same
  style and size, opening the notice board (as B) and the game menu (as Esc); they take no keyboard
  focus. Shown in every scenario picture.
- **Game menu** (branch `godot/game-menu`): `godot/ui/game_menu.gd`, the browser's MENU (the old browser client's index.html)
  in its order: window mode, larger talk box, new conversation (N, `POST /api/reset`), notice board,
  ledger (P), character, settings, log out, quit (asks first; `POST /api/quit` with cue "quit", then
  the closed screen says what Tally left, `quit_text`), test room; and the controls. Entries without a
  Godot screen yet are greyed out with why (tooltip). Esc in the game opens it (the start screen's
  menu stays for connecting). Scenario `game_menu`.
- **Notice board** (branch `godot/board`): `godot/ui/board.gd` after the old browser client's board.js (the list, a page
  per item: errand reports with head, result and brief; notes as Markdown; images; links open in the
  web browser, https only; the queue's paper read-only) and `godot/ui/markdown.gd` (the Markdown
  subset as BBCode, brackets kept as text, only http(s) links). B opens and closes it; "Read the
  notice board" on the board walks there and opens it. Finished errands are announced in the log
  (checked on the ledger's 20 s poll). Not like the browser: HTML pages are not shown (no sandboxed web
  view in Godot; the board says to open them in the browser), no "new papers" marker on the board in
  the hall, walking into the board with the keys does not open it. The example server now has a note
  in "Claude outputs" and a pinned link, at fixed times. Scenario `board`.
  Fix (branch `errand/d81685fefd`): pictures opened on an empty paper, because the TextureRect was
  laid out 0 px tall (EXPAND_FIT_WIDTH_PROPORTIONAL with no minimum height). Now `Board.image_view`
  reads PNG, JPEG and WebP by their signature and draws the picture as large as fits the panel
  (580x320), keeping its shape, nearest-neighbour so pixel art stays crisp; GIF and SVG get a note to
  open them in the browser. Scenario `board_image` (a PNG cushion made by `godot/tests/sample_png.gd`).
- **Sitting and lying** (branch `godot/settle`): `godot/world/poses.gd` after "furniture and resting"
  in main.js (canPose, poseOn, restPlace, poseText, restTiles, settleHere as `settle_goal`). TallyMind
  settles from a reply's intent and from a check-in's `rest`, takes the pose on arrival, a step clears
  it, and the save keeps it (`tally_saved.pose`). Tally's line and `doing_text` say the posture.
  Drawn as the browser's placeholders (sinking onto the seat with the part below its edge cut, lying
  turned on the side, walking in place bobbing). The settle bug from Tally's wishlist, in both
  clients: settling with no place while already in that pose now looks for another spot. Scenario
  `settle` (and `settle_sit`, not checked). Not yet: OWNER's poses, the cat on laps.
- **Owner's tile** (branch `godot/owner-tile`, Tally's wishlist "Owner's tile in game_state"): Tally's
  line in both clients gives OWNER's and Tally's exact tile and level ("at (29,11), level 0 (the
  ground floor)") and how far apart they are ("next to you" only when it is true, else "N steps from
  you", or up/downstairs). The check-in prompt (tick.py) gives OWNER's level too. Tally chose this
  over a /location command ("one line I always get beats a command I have to remember").
- **Residents** (branch `godot/residents`): `godot/world/residents.gd`, a port of the old browser client's denizens.js:
  Vellum (moods, places by mood, hunger to the bowl then Tally, sitting on the ledger when 4+ wait,
  following, "come" in its own time, the effects of tending, save/restore with its affinity) and Brass
  (pottering, the Outbox table for a code errand, pinning the report; told "fetched" at once since the
  imp is not ported). In main: steps every 150 ms, /api/brass every 4 s, the cat saved every 5 s,
  Tally's `cat` events played out, the cat snapshot in talk and check-ins, the right-click menu for
  Vellum (look, pet, feed, play, call) and Brass (look), and the game-state line with Tally's promise,
  the cat and Brass (`--print-where` prints it). Not yet: laps, the imp, levels.
- **Ledger** (branch `godot/14-ledger`): `godot/ui/ledger.gd` after the old browser client's ledger.js: the list, the
  queue (reorder, EXECUTE NOW with a confirmation), a review page per entry (diff coloured, Approve and
  write / Run now / When there's room / Reject); the flag top right with the count, P to open, Esc to
  close; checked after every reply ("Tally sets a page on the desk"). Scenarios `ledger`,
  `ledger_entry`. The example server now proposes a note and an errand, and reads an empty usage-log
  folder: the first examples had OWNER's real usage figures in queue.json (fixed here; the old file
  stays in the godot/1-contract branch's history).
- **OWNER's second look** (branch `godot/13-feedback`): the dialogue shows only while talking or
  interacting (12 s after a look or inspect), as [the other | dialogue | OWNER], the left card keeping
  its place when empty; log text selectable and copyable; the cursor sized by the screen's pixel
  density, not the window (it was enormous in fullscreen); the talk stream stops reading once the
  server closes (no more socket errors); portrait bytes recognised by their first bytes (no PNG errors
  for a JPEG); the cursor released at exit (no leaked texture). Portrait clips: Homebrew's ffmpeg has
  no Theora encoder, so `scripts/convert_portraits.py` turns each MP4 into a JPEG sprite sheet
  (godot/portraits/, 15 fps, 192x240) that `ui/portrait_card.gd` plays. Tally: a `read_game_plan`
  tool (they cannot open the repository; the context pointed at a file they could not read). Test
  runner note: a runtime error inside a test ends it without a recorded failure, so the runner counts
  it as passed; godot_check still fails the run on the printed script error.
- **Menu and cursor** (branch `godot/12-menu-cursor`): `godot/world/context_menu.gd`, a port of
  ctxOptions/describe (Tally, inspect, bell, board, desk, walk, look around), shown as a panel in the
  UI (a PopupMenu is its own window and closes without focus, so it never showed in scenario pictures);
  "Talk to Tally" from afar walks over and opens the talk line. `godot/cursor.gd`: an original pixel
  gauntlet (godot/cursors/, drawn for the game; OWNER asked for a hand like Baldur's Gate II, whose
  own cursors are that game's art), pressed while a mouse button is down, scaled in whole steps.
  Scenario `menu`. The bell rings since #119 (below). Not yet: residents and poses in the menu.
- **The bell** (#119): walking into the bell, clicking it or "Ring the bell" rings it (from afar, the
  owner walks over first). A small chime made in code (no sound file yet) and Tally comes to a free
  cell beside the owner from any floor, up or down the stairs, and stays at least two minutes
  (`TallyMind.answer_bell`, main.js ringBell). Test: from the cellar up to the bell.
- **Portraits** (branch `godot/11-portraits`): `godot/ui/portraits.gd`: the owner and Tally beside
  the talk box from `creatures.*.portrait` (image under art/, or the uploaded one via
  `Backend.get_bytes("/portrait/owner")`), framed in their colour, the browser's painted bust without
  an image; Tally's frame pulses while thinking and glows while speaking. Not yet: `portrait.videos`
  (MP4; Godot plays Ogg Theora only, so they need converting, e.g. with ffmpeg, which is not
  installed: OWNER's call).
- **Tally's life** (branch `godot/10-tally-life`): `godot/world/tally_mind.gd`, a port of "Tally
  moves" (doing: round/go/stay/follow with soft and firm holds, steps every 380 ms, waiting near the
  owner or while talking, the default round when check-ins are off, following, intents, check-ins via
  `/api/tick` every `tick_minutes`, saving to `/api/tally` every 5 s, restoring `tally_saved`), driven
  by main.gd; tested with time passed in. Checked live: headless for 15 s, Tally walked the round and
  `tally.json` was saved. Not yet: poses, stairs, the cat in the check-in body.
- **Lettering** (branch `godot/9-font`): Alagard by Hewett Tsoi (free, credit requested:
  CREDITS.md, godot/fonts/README.md), loaded from the file at 16 px with no smoothing, as the game's
  theme; the talk box restyled as a framed slab. OWNER's note on the font is done.
- **Tally knows** (branch `godot/8-tally-knows`): the plain words above go into Tally's game context
  (`<!-- GODOT_PROGRESS -->` in context/the-vault-game.md, filled by persona.py at start), and the
  Godot client's game-state line says OWNER is in it.
- **Open questions:** Windows has no single-instance lock yet (`single_instance` in server.py).

## Principles

- **The server stays the source of truth** for anything saved, anything involving Claude, and the
  vault: Tally, ledger, errands, saved world state, profiles. Godot owns what is on screen and moment
  to moment: movement, animation, lighting, camera.
- **One seam.** Every call Godot makes to the server goes through a single `Backend` autoload
  (`talk()`, `get_world()`, …). No script calls `/api/...` directly. Then any part of the server can
  move into Godot later, one method at a time.
- **Few client-to-server reports.** Places where the client tells the server something (the cat's
  position, Brass's walk finished) are listed in the contract and kept short; that is where sync bugs
  come from.
- **The browser client keeps working** until the Godot one does everything OWNER uses.
- **Check before relying on it.** Godot specifics (headless test add-ons, screenshots on macOS,
  starting processes) were not looked up when this plan was written; errand 1 and 3 check them
  against the current Godot docs and report.

## Errand 1: the contract (Python only)

- `docs/api.md`: every `/api/...` endpoint: method, what it takes, what it returns, owner-only or
  not, and which ones are the client reporting to the server.
- `GET /api/health`: `{ "ok": true, "api_version": 1 }`. Bump the version whenever an endpoint
  changes shape.
- `python3 -m obsidian_vault.api_examples`: runs the server on a small test world and saves real
  responses to `tests/api_examples/*.json`. Python tests check the server still matches them in shape.
- Report: the endpoint list, anything that looked inconsistent.

## Errand 2: the Godot shell (no world drawn yet)

- A Godot 4 project in `godot/`.
- Starts the server in the background; the server picks a free port and prints it with a random
  session token on its first line. Only localhost; every request carries the token (server side:
  refuse without it, when started this way).
- Waits for `/api/health`, checks `api_version`, shows a clear message on a mismatch.
- The server exits when Godot goes away (parent gone / stdin closed); only one copy at a time.
- Settings menu: windowed, borderless, fullscreen; window size; integer pixel scaling with
  nearest-neighbour filtering (the game's whole-step zoom).
- `Backend` autoload with the first methods (health, world).
- Report: how the server is started, what was checked in the Godot docs, what OWNER has to install.

## Errand 3: the test harness

- Headless Godot logic tests with a test add-on (GUT or GdUnit4); one test reading
  `tests/api_examples/` through `Backend`.
- A test mode: fixed seed, time paused, flicker off, fixed window size and zoom, temporary state.
  It loads a scenario, saves a PNG, quits.
- One scenario screenshot with a stored known-good image and a pixel compare.
- `scripts/godot_check.py`: runs the Godot tests, the contract checks and the scenarios; prints
  results and screenshot paths. Add exactly `Bash(python3 scripts/godot_check.py:*)` to the code
  errand allow list (as with fetch_asset.py), with a test.
- Brass can look at the PNGs with Read to judge visual work; OWNER still checks the look.
- Report: whether screenshots work on this Mac (headless draws nothing; it may need a real or
  off-screen window), and the Godot path setting it needs.

## Voices: babble speech (agreed with OWNER 8 Dec)

Characters speak in generated babble, not words: [mumble-speech](https://mumble-speech.github.io/)
(Rust core, Godot 4.3+ GDExtension, MIT or Apache-2.0; source github.com/basteez/mumble-speech). It
renders a line at run time from a voice (style beep, grunt or alphabet; pitch, speed, variation,
seed), deterministically, and reports each character's sound as it plays (`character_spoken`), with
`MumbleTypewriter` to reveal text in step. It draws nothing: the game maps the sounds to mouth shapes.
OWNER: "a perfect fit with minimal work". One PR per step:

1. **The add-on.** addons/mumble_speech/ from a release zip, with the Linux, macOS and Windows libraries
   (CI runs Linux headless: check it loads there, and that audio-less runs still pass). One test line
   played for OWNER's character.
2. **OWNER's voice.** A sent line is spoken; the portrait's mouth follows the sound events instead of
   portrait_card.gd's letter timing (`mouth_shapes` stays as the fallback when muted or without the
   add-on); the line reveals at the speaking speed. OWNER picks the voice (style, pitch, speed,
   variation, seed), kept with the character. Settings: a voice volume and a mute.
3. **Tally's voice.** Tally chooses and approves it (tally-approves-own-art covers voices too). Replies
   stream in faster than speech: queue the deltas and speak them in order; the text still arrives at
   once in the log or reveals with the voice (decide then). Tally's talking portrait comes from Tally's
   own description, element by element as OWNER's was (face shape and length, jaw, hair, props and
   their proportions, brows, eyes, expression, facial hair, age lines), then mouth shapes.
4. **Vellum.** Likely not speech: a short meow or chirp per line or mood. Tally's call.

Open: how this sits with "reading replies aloud" (real text-to-speech) from Progress; babble may
replace it or be the default with read-aloud as a setting.

## Main character skins: colour, preview and rides (agreed with OWNER 9 Dec)

Skins for the **main character only**: whichever premade character a player picks (the mage now; a
pixie or a pirate later). Tally and Vellum keep their approved looks; anything for them needs Tally's
yes. Characters stay fixed sprites (frames, not rigs): colour is a layer over the frames, and a ride is
a sprite of its own under the figure.

**Colour.**
- **One picker:** the player picks one main colour, and nothing else. A quiet clamp keeps it muted
  (saturation about 0.30) and in a lightness range, so the sprite keeps its contrast on a dark floor.
- **Derived colours:** the trim leans to gold, nudged slightly toward the main colour. Robes that are
  themselves yellow or orange get deep bronze trim instead. The accent (a ride's glow, small sparks) is
  the main colour's complement, from its bright tone. Gold trim on the sprite is simply yellow, a
  derived colour, not a material.
- **Material zones never change:** bone, metal, stone, leather, skin, hair, eyes.
- **Palette file:** each character gets `art/characters/<name>/palette.json`, listing its exact source
  colours per zone (`main`, `secondary`, `accent`, `material`). Pixel sprites use few colours, so an
  exact match is safer than hue ranges, which also caught eyebrows and shadows in tests.
- **Shader:** recolours every frame (standing, walking, fidgets, riding), keeping each pixel's light
  and dark.
- **Saved:** the choice is kept with the character.

**Portrait.** It is tinted by zone, using the portrait's own light and dark, not covered with a
separately painted clothes layer, so every fold stays. OWNER's portrait is pixel art, so the palette
file covers most of it; a hand-made mask is needed only where a clothes colour also appears elsewhere.
The mouth frames don't touch the clothes, so talking is unaffected.

**Preview (like Arkpedia's chibi viewer).**
- A Front/Back toggle (south and north pictures).
- A list of the character's animations: idle, walk, fidgets, and the ride's summon, fly and dismiss.
- It doubles as the place to review new animations.

**Rides.**
- **Tiers:** a ride is a skin in tiers. Plain: a shared summon puff, 4 facings mirrored. Fancy: 8
  facings, a bob, its own summon and dismiss. Flourish: effects too. The main character's ride is
  flourish.
- **One ride per character.**
- **Who:** the player, and Tally later on long trips (Tally's design).
- **Following the colour:** material parts stay; parts of the ride's own colour take the main colour,
  darkened; its glow takes the accent.
- **Running:** a double-click on a tile runs ("the impatient player"). Past a cutoff the ride is
  summoned. The cutoff comes from each ride's summon and dismiss time against walking (300 ms a tile)
  and running (170 ms): with a 0.5 s summon, a 0.3 s dismiss and 120 ms a tile riding, about 5 tiles
  beats walking and about 7 beats running. Below the cutoff, a double-click just runs.
- **R:** R toggles running, as now. With a ride, R also summons it on the spot and dismisses it when
  toggled off. While it is on, every move rides, with no cutoff: the player asked for it. The
  double-click's cutoff applies only when R is off.
- **Arriving:** the dismiss plays; any click cancels it. A new run within about 1.5 s keeps the ride
  without summoning again. A click during the summon turns it into a walk.
- **Size:** indoor rides fit under the character's footprint (about a tile wide, no taller than half
  the figure). Big rides are for outdoors only, if outdoors comes.
- **Later:** a teleport key (T is taken by talk; pick another).

**OWNER's ride (design agreed).** A brass disc that rises out of a vertical rift. It is OWNER's own
design and must not copy any existing game's (no borrowed eyes, faces or symbols). It is drawn in
code, because the image generator could only draw horns, claws or spikes, never the blades. The
prototype script is in the vault's Claude outputs, temp-ride-disc/glaive-disc-draw.py.txt.
- **Blades:** four glaives traced from OWNER's sketch: a base spur, a long shaft, a barb about two
  thirds up, and a hook curling back. Slender (80% of the sketch's width), with a lit rim round a
  slightly recessed face (a hint only), and outlined in a dark shade of the blade's own colour with
  stair-step corners removed. Each blade differs a little in height, lean and width.
- **Back pair:** at about 127° and 54° round the disc, tilted upright, close beside the rider.
- **Front pair:** grow from under the disc. The base arm runs inward beneath the brass and comes out
  below its edge.
- **Disc:** brass with engraved rings and a lit rim; it stays brass under any colour. The blades take
  the main colour, dark (obsidian with a purple tint for the default robe).
- **Glow:** a pool of light on the floor, about 1.5 times the disc's width and flat. Its centre is the
  accent's bright tone, paled; its edge is dithered in a checkerboard, so the floor shows through.
  Watch for the dither shimmering while the ride moves; lock the pattern to screen pixels if it does.
- **Draw order:** back blades, glow, front arms, disc, rider.
- **OWNER's colours (9 Dec, with the grey robe):** a near-colourless robe has no useful complement, so
  the ride carries the third colour. Blades charcoal obsidian (HLS 220/0.20/0.10 face, 215/0.50/0.10
  light) with a slate-blue lit rim (210/0.42/0.28); the glow a bright icy blue (198/0.76/1.0 for the
  centre). Rule for the picker: below about 0.15 saturation, the accent is a cool icy blue instead of
  the complement. Sheets: temp-ride-disc/grey-mage-ride-v2-*.

**Steps** (a stack of PRs; OWNER merges):
1. **Double-click run.** A double-click on a tile runs there (the running pace), and R still toggles.
   Nothing new to draw.
2. **The colour shader and the mage's palette file.** Tests check that every frame recolours, that
   material zones are untouched, and that the clamp holds. The colour is set from Settings for now.
3. **Derived colours and saving.** The trim and accent rules, kept with the character, with a picture
   of a sample of colours on the sprite.
4. **The portrait tint.** The palette file over the portrait, plus a mask where needed.
5. **The ride, standing and flying.** The disc ported from the prototype, in 8 facings by rotating the
   blade angles, with the bob and the floor glow. The cutoff and arrival rules, and R summoning and
   dismissing it, on a placeholder summon.
6. **Summon and dismiss.** The rift opens, the disc rises and the blades unfold; dismiss reverses it.
   Then the cutoff from the real timings.
7. **The preview.** Front/Back and the animation list, in the Character window now and in the
   character creator when that comes.

## Reputation test bench: the ghost (agreed with OWNER 9 Dec; reworked 11 Dec)

A tech demo for the full game OWNER has in mind, where the living things are scripted (no model per
character) and a rich word parser carries the life. **The ghost of the vault** (OWNER, 9 Dec) is a
scripted resident that tests **reputation**, **quests** and **talk through the parser**. It is a
test, not lore: the factions and quests are placeholders, and OWNER names the real ones (Tally,
11 Dec).

**What changed on 11 Dec:**
- [ADR 0002](adr/0002-portable-game-systems.md): game logic lives in Godot as portable modules
  under `godot/systems/`, with data files and tests that run without the server. Reputation moves
  out of the server (no `reputation.py`); state is a Godot save file.
- The **mason slice** (OWNER's design, 10 Dec; vault `games/obsidian-vault-mason-slice.md`): the
  ghost's first personality is a mason with three quests, gated by each other and by reputation.
  Combat outcomes are **flags only** at first, set from a debug console.

**Where:** the cellar's east end, at the spot Tally named `haunt` (15,5 on level -1), between the
scrap heap and the barrels (Tally, 11 Dec: rubble suits a mason, Vellum doesn't nap there, and you
cross the room from the stairs to reach it). **Look:** an existing figure recoloured pale and
see-through, no generations. **Clearly scripted** (Tally's request): the ghost never speaks about
Tally, OWNER or the vault's notes as if it knew them.

### The modules

- **`systems/reputation/`**
  - **Where you stand:** lawful–chaotic and beneficent–maleficent from -1 to 1, and a nature /
    industry / magic triangle (three weights that sum to 1).
  - **Personal:** a ledger per character (talks, tasks, gifts, insults, threats); regard and
    familiarity come from it.
  - **Factional:** each character speaks for one faction; each faction keeps a standing with you.
  - **Deeds are tagged once** (mercy, order, nature, theft …). Each faction has values on the axes
    and named interests, and its reaction to a deed is computed from the tags against its values,
    plus explicit overrides where the story needs them. Relations between factions spread a
    change, weaker, to allies and rivals.
  - **One character's view** blends personal and factional, weighted by familiarity.
  - **Words:** a title of adjective + noun from the nearest archetype, with hysteresis; voiced per
    speaker; hearsay ("I've heard you're a calm type, but …") from a character who only knows the
    faction's view.
- **`systems/quests/`**
  - A quest states a goal, not a method. Objectives check the world (has item, flag set, count
    reached, named set complete), never how it came true; the route the player took is a deed.
  - States: unavailable, offered, active, done, failed, each ending with an **outcome**. Gates on a
    flag, another quest's state or outcome, or a regard threshold. Stages join objectives: in
    order, all of, any of, x of y.
- **`systems/talk/`** (the parser for people)
  - Intents as well as verbs: greet, ask for work, ask about, accept, refuse, give, praise, insult,
    threaten, farewell. Rules first for negation and tone markers (see
    [ADR 0001](adr/0001-parser-interpretation-layer.md); its interface gains an intent field).
  - Lines chosen by intent and conditions (quest state, regard, flags), with variants.
- **`systems/console/`**: a typed debug console (backtick, owner only): `persona`, `quest`,
  `flag`, `regard`, `faction`, `factions`, `give`, `ledger`, `why`.

### The mason (first personality)

- **Quest 1, bricks:** offered when you ask for work, in any wording. Bring four bricks.
- **Quest 2, the kobold** (after quest 1): `flag kobold killed` pleases him. `flag kobold spared`
  ends the quest as "spared": the kobold ran back for revenge and the mason killed it himself.
  "Thanks for nothing."
- **Quest 3, the hammer** (after quest 2, and only if he regards you well enough): obtain Brass's
  hammer. Regard rises for a killed kobold, supportive talk and help to his guild; it falls for a
  spared kobold, talking down to him, and harm to his guild. Routes are flags for now: stolen,
  traded, replica.
- **Placeholder factions:** the Masons' Guild, the Grove, the City, the Free Folk.

### Steps, one PR each (a stack)

All done on 11 Dec, in one unattended run (#191 to #198, each building on the one before):

1. This plan; Tally told and asked where the ghost haunts. (#191)
2. The reputation module, its data and tests. (#192)
3. The quest module, the mason's quests as data, tests. (#193)
4. Talk: the intent parser, the mason's words and lines, tests. (#194)
5. The debug console. (#195)
6. The ghost in the vault: the pale figure at `haunt`, Interact opens talk, the save file. (#196)
7. Playthrough tests: scripted sentence runs checked headless, in CI. (#197)
8. The reputation panel: sliders, standings, presets, and what the ghost would say now, and why. (#198)

**Open for OWNER:** real names for the mason and the factions; whether a low enough regard should
close even the first quest; a scene and combat for the kobold (flags until then); bricks to find in
the cellar rather than from the console; the model tier of ADR 0001 behind `parser.parse()` for
what the tables miss.

## Everything answers the parser (OWNER, 9 Dec)

Looking at a thing is one way of interacting with it, and in the end every thing in the vault can be
interacted with through a simple text parser, the same engine as Vellum's: "lick bench" → "You
instantly wish you hadn't done that." The outcomes are scripted. How the sentence is understood is
[ADR 0001](adr/0001-parser-interpretation-layer.md) (accepted 10 Dec): rules and tables first, a model
only for what they miss, behind one interface.

- **One engine, words as data:** verbs with their synonyms; things grouped by what they are (wood,
  stone, cloth, food, light, books…), so a verb has a default answer for a whole group and a single
  thing can override it. Unknown verbs and objects get a plain "you can't do that" in the game's voice.
- **Look stays:** "look" and "examine" are verbs like the rest. The right-click "Look" is a shortcut
  for typing it.
- **Grows over time:** start with a dozen everyday verbs (look, touch, smell, lick, sit, push, take,
  open, knock, kick) over the furniture groups. A model can draft answers ahead of time, and Tally
  and OWNER trim them, as with the art. The full game's parser idea grows from this.
- **Tally and Vellum** keep their own parsers and voices. This is for things.

## After that (one errand each, roughly)

1. The world from `/api/world`: tiles from art/assets (tile-spec.md holds), depth order, levels.
2. Lighting as a shader: per-room light, flicker, light following furniture, `_glow.png` masks.
3. Residents: Tally, Vellum, the imp, Brass (movement, animation, states).
4. Talk box and the parser, through `Backend`.
5. Ledger, notice board, menus, the interface skin as a Godot theme.
6. Character creation and local profiles (OWNER, 2 Dec: guests are dropped; this comes later, so people
   can try the game on OWNER's machine): name, portrait, time zone; saved
   through `Backend` while the server runs. Keep owner vs visitor: only the owner profile reaches
   the vault; visitors get the guest Tally.
7. Parity check, then retire the browser client.

Voice: Godot has text-to-speech but no speech recognition; voice input needs a plugin or is dropped
(decide at step 4).
- **Stairs** (branch `godot/stairs`; OWNER, 2 Dec: "build the stair system"): world/floors.gd ports
  the old browser client's levels.js: every level a floor of its own (`Floors.all`: a world dictionary per level, so
  walking, poses, walls and lighting read it unchanged), `stair_at`, `flights_toward` (the first
  flights of the fewest-flights way, so cellar to attic goes through the ground floor), `land`.
  world_view.gd draws the owner's floor (`show_level`, `full`, `floors`, `shown`); stepping onto a
  flight takes it, and a click-walk never crosses one by the way. tally_mind.gd: Tally walks their
  own floor, routes to the stairs for a place on another (`via_stairs`), takes the flight the path
  ends on and carries on; follows the owner between floors; settles on any floor; levels in
  check-ins, arrivals and the save. residents.gd: Vellum walks every floor (its code runs with
  `world` set to its floor, `on_floor`): after a favourite who went up or down, to Tally or the bowl
  when hungry, when called; the cat line says the floor. Brass and the imp keep to the ground floor.
  main.gd: the talk line closes on the stairs and the log names the room; Tally's line gives each
  floor's name and "downstairs from you"; Tally's glow only on the floor shown; a reload keeps
  Tally where they stand and hands the new world to Tally's mind and the residents (they had kept
  the old map). Scenario `cellar`.
- **The Atelier floor** (branch `godot/atelier-floor`, on `godot/stairs`; OWNER: "circle, with big
  windows … an airy room", Tally's design): level 1 in vault.json, a circle 15 across, stairs up at
  (34,1) in the Hearth's NE corner. Five windows on the north arc, the west arc bare for paintings, a
  skylight round the easel, chair, benches, Vellum's cushion, a table and a candle; spot `atelier`.
  New tiles: `window` (a piece of wall: walls.gd joins it; world_view.gd `_draw_window` puts arched
  glass on the face toward the room, in its own light now) and `skylight` (floor with light). New
  light kind `daylight` (lighting.gd `dayness`, `Lighting.hour`, set from the local clock once a
  minute): its colour by day, gold at dawn and dusk, color2 at night at 0.3. A room may follow the
  day too (`{"daylight": {"day": …, "night": …}}`). Floors.all gives a level the ground floor's
  presets with its own rooms on top. --hour h for pictures. Scenario `atelier_room`.
- **The browser client removed** (branch `godot/retire-browser`, OWNER 2 Dec: "finish up the port and
  delete the browser aspect"): tag `browser-client-final` (c31f18f) keeps the last commit with it.
  web/ is now art/ (assets, portraits, sprites, fonts; every path follows); web/js, index.html,
  style.css and favicon.png are gone. The server hands out only image and font files from art/ (no
  folder listing, no pages). Tests that ran the browser's JavaScript are retired (test_view.py,
  test_seats.py, and the JS classes in test_sprites, test_lighting, test_levels, test_ambient,
  test_furniture_lights, test_rotation); the Godot tests cover the same rules. The palette check reads
  godot/world/palette.gd.
- **No login, no guests** (branch `godot/drop-guests`; OWNER chose option A, 2 Dec): the server runs
  only for its client (`--client`; without it, it says how to play and stops), answers only the session
  token, and the token holder is the owner. Gone: auth.py and the password (login.json, sessions),
  /api/login and /api/logout, the guest Tally (GuestClaudeBrain, context/tally-guest.md, closed
  shelves), guest branches in the world, the cat, the parser, ticks and talk, `[server] host/port`, the
  Character window's password fields and the menu's "Leave the vault". The API examples are recorded
  with the token (bad_token replaces the guest and login examples).
- **Atlases and quick reloads** (branch `godot/atlases-and-reload`; Tally's guardrails, steps 3 and 4): each
  floor gets a standing atlas (`_make_stand_atlas`: every frame of every piece, wall piece and thing on
  furniture, their self-lit masks, and a palette row for drawn shapes' colours); shaded slices draw from it
  (`_draw_region`) and box faces are `draw_primitive` quads, which batch (polygons do not). Reloads: the
  depth sort skips pieces side by side on screen and compares two pieces inline (`View.depth_order`),
  textures are kept across a reload unless the art changes (`_art_key`), floor variants are picked from a
  cached list, and each band keeps its cells' pictures. Bench: 834 to 102 draw calls, frame ~9 to ~7 ms,
  reload ~480 to ~100 ms (now in the budget: `reload_ms`).
- **A frame budget, and standing things lit on the graphics card** (branches `godot/frame-budget-bench`,
  `godot/standing-light-gpu`; Tally's performance guardrails, steps 1 and 2): `godot/bench.gd` times a
  crowded Hearth (`--scenario bench --bench`, cap and V-Sync off) and godot_check's `bench` stage fails
  past `godot/bench_budget.json`. `standing_light.gdshader` lights walls, furniture and what stands on it
  with the shared `light_common.gdshaderinc` (the floor's too, now worked out per corner): a draw's
  vertex colour carries a code (`_code`: unlit, a sprite, or a drawn shape's k with its colour from a
  palette texture) and the cell. Figures, and walls with a window or a painting, keep script light in
  their own slices. A shaded slice is drawn again only when `_slice_sig` changes (art frames, a tall
  piece fading near the owner, the epoch after a world or level change); `_item_moves`, the glow test and
  figures' fitting (`View.place_among_near`) are worked out once per floor or near only. Bench: drawing
  18 ms to 3.6 ms, frame ~23 ms to ~9 ms, 834 draw calls (atlases are next).
- **The floor lit on the graphics card** (branch `godot/floor-light-gpu`; Kristian's lag report and
  the debug log: the Hearth spent ~35 ms a frame re-laying and re-lighting ~1,000 floor cells in
  script): world_view.gd builds each level's floor once (`FloorChunk`, bands of 8 rows the map's
  width, `show_behind_parent`; bands, not squares, so tiles keep the old row order where their corners
  touch) and keeps it for the stairs (with the level's standing order). `floor_light.gdshader` lights
  it with lighting.gd's formulas: base light plus steady lights baked into a texture (one pixel per
  cell), the moving lights (flicker, pulse, strobe, shift, daylight) and the extra ones (lantern,
  Tally's glow) as uniform arrays, `sprite_factor` steps. The vertex colour carries the cell and its
  brightness, so the floor's pictures sit in one atlas and a band batches. Script light is now only
  for cells that are not plain floor (`_special`) and the cells under figures; paintings and windows
  work out the light in front of them directly. `--bench` lets a test run animate for timing with
  `--debug`. Every scenario picture is unchanged.
- **The octagon ground floor** (branch `godot/octagon-ground`; OWNER's sketch, layout draft 4 with Tally's
  fixes): 89 x 39. The Hearth an octagon 23 across in the middle (fire and desk on the north face, pool
  in the centre, braziers on the upper diagonals, a stair bay on each lower diagonal: up (33,25) to the
  Atelier, down (55,25) to the cellar), a stem south to the Entrance Hall (door (44,37), bell, board on
  the west wall), and two wings of four 15 x 11 rooms with a 3-wide gallery between: Graph Room (a
  cross), Library, Archive (an L), Map Room (an octagon) west; Scriptorium, Dormitory, Outbox and the
  new Workshop east. vault.json `ground` names the ground floor: a saved game made for another moves
  Tally's ground-floor changes out to world-before-<ground>.json, takes down paintings hung there
  (kept), and starts Tally and Vellum at the desk and the cushion (world.py `_move_to_new_ground`).
- **The cellar, the scrap room** (branch `godot/cellar`, on `godot/atelier-floor`; OWNER: "a vault
  should have a cellar … probably where scrap goes"): 21 x 9 (was 13 x 7), the stairs where they
  were. New movable pieces: crate (a surface, like a table), barrel, scrap_heap; four columns. Light
  level 0.42 (just under the Archive, darkest upstairs) with four candles: dark, but readable.
