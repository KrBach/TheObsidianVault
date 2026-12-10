# Tile spec

What a sprite for the isometric view has to look like, measured from the renderer as it is
(`godot/world/view.gd`, `godot/world/world_view.gd`, `godot/world/lighting.gd`, `world/tiles.json`). If the code changes,
this file changes with it. Drop-in files are loaded by `godot/world/world_view.gd` (see "Where files go").

## Grid and anchor

- **Tile footprint:** a 2:1 diamond, **64 × 32 px** at zoom 1 (`TW`, `TH` in view.js). Grid cell (x, y)
  has its diamond centre at screen ((x − y) · 32, (x + y) · 16).
- **Wall height:** **56 px** (`wall.iso.h`). A wall is a full-tile block: its top diamond sits 56 px
  above its floor diamond.
- **Anchor (where the foot sits):** the point in the image placed on the tile's diamond centre is
  **(width / 2, height − 16)**: the bottom edge of the image lines up with the diamond's bottom
  corner, horizontally centred. Draw every standing sprite so the base of the object fills the
  bottom 32 px of the canvas as a diamond. For a flat 64 × 32 tile that point is the exact centre.
- Drop-in files always use this anchor at scale 1. An `anchor` or `scale` in a tile's `iso` block
  applies only to the sprite named there, not to a drop-in file.

## Zoom

- Whole steps only: **1×, 2×, 3×, 4×** (`ZOOMS`). The default is floor(min(width / 960, height /
  540)) of the window, clamped to 1–4; the owner can change it with the wheel or + and −.
- Scaling is **nearest-neighbour** (`imageSmoothingEnabled = false`), and the canvas origin is
  snapped to whole device pixels, so one art pixel is always a z × z square on screen. Draw at
  zoom-1 size only; never supply a separate 2× file.

## Sizes

Width is 64 px for anything one tile wide. Height is the object's height plus 32 (its footprint
diamond). Keep the object inside the footprint `f` (fraction of the 64 × 32 diamond) where given;
outside it is transparent padding, so the anchor stays at (32, height − 16).

- **Floor tiles** (`floor`, `floor_glint`, and flat things: `door`, `mat`, `papers`, `pool`,
  `graph_edge`, `compass_rose`, `stairs_down`, `stairs_up`, the rugs `rug_round`, `rug_area`, `rug_runner`,
  `rug_runner_y`): **64 × 32**, the diamond filled edge to
  edge, corners transparent, no padding. A floor file replaces every floor variant. A **64 × 64** file with the diamond centred in it (rows 16–47, the rest
  transparent), as PixelLab's `create_tiles_pro` sends them, is fine as it comes: floors are placed by
  their centre, so both sizes draw the same. Do not crop it. For variety, add
  `floor_v1.png` up to `floor_v9.png` (same size) beside `floor.png`: each cell picks one by its
  position, and the plain `floor.png` stays three times as common as each `_vN` file. This works for
  any drop-in tile drawn through its variants, and only when the plain file is there.
- **Wall pieces** (`wall` and its variants): **64 × 88** (56 + 32), every variant the same size and
  anchor. There is one wall tile id in the map, but the file can differ by orientation; see "Wall
  variants" below. Walls between the owner and the camera are drawn at 30% opacity.
- **No floor under furniture.** A furniture picture holds the piece and nothing else: no floor square,
  rubble or patch of grass under it (the room draws its own floor, and a painted square shows on every
  other floor). A base that belongs to the piece (an orb's pedestal, a column's foot) is fine.
  `tests/test_art_floor.py` looks for a thin sheet at floor level; a version it flags says which it is in
  its version.json: `"floor": "own"` (looked at: its own base) or `"floor": "plate"` (a painted floor
  still to cut). The motes (`floor_glint`) are the same: specks on a transparent picture, over the room's
  floor.
- **Furniture** (height `h` → canvas 64 × (h + 32), object footprint `f`):
  - `shelf` h 46, f 0.85 → 64 × 78; `archive_shelf` h 30, f 0.85 → 64 × 62 (one file per cell; a run
    of shelves repeats it)
  - `desk` h 16, f 0.9 → drawn once, on the middle cell; its two `desk_side` cells are hidden while a
    desk sprite exists. A three-cell desk does not fit one drop-in (its right end reaches below the
    anchor), so desks are cut into cells like the fireplace: `desk_side` (left), `desk` (middle),
    `desk_side_e` (right; borrows `desk_side`'s file when it has none), each 64 × 72; an end with its own
    file draws it instead of hiding
  - `scribe_desk` h 18, f 0.6 → 64 × 50; `table` h 13, f 0.6 → 64 × 45; `map_table` h 12, f 1 → 64 × 44
  - `brazier` h 14, f 0.35 → 64 × 46; `candle` h 26, f 0.18 → 64 × 58; `bell` h 12, f 0.35 → 64 × 44
  - `notice_board` h 44 → 64 × 76; `fireplace` and `fireplace_side` h 34 → 64 × 66
  - `chair`, `chair_ne` h 9, f 0.5; `bench` (runs north to south) and `bench_ew` (east to west, its mirror) h 8, f 0.75; `couch` h 7, f 0.85; `hammock` h 12, f 0.9;
    `bed` h 8, f 0.85; `treadmill` h 4, f 0.8; `cushion` h 3, f 0.45 → 64 × (h + 32)
  - `column` h 56, f 0.45 → 64 × 88, the same canvas and anchor as a wall piece: a free-standing
    stone column (base, shaft, capital) that can stand beside a wall end. One file, `column.png`;
    unlike walls it has no variants by neighbour.
  - `graph_node`, `cat_bowl`, `quill_toy`: no height set in tiles.json; 64 × 32 plus whatever stands up
  - Taller is allowed: the extra height simply reaches further up the screen.
- **Multi-cell pieces** other than the desk (`map_table`, `fireplace`, `couch`, shelf runs) draw
  one file per cell, so for now a big piece is cut into one-cell pieces that tile together. A bed is
  one cell: one file holds the whole bed.
- Characters (`tally`, `cat`, `imp`, `brass`, `player`) are not covered by drop-in files yet; they use
  `iso.sprite` in tiles.json as before.

- **Runners** (`rug_runner` east-west along x, `rug_runner_y` north-south along y): the band runs from
  the middle of one diamond edge to the middle of the opposite one and is cut square there, so cells in
  a row meet with no seam. Keep any pattern repeating evenly within the cell (the woven versions put a
  motif at each quarter, so the joins fall in plain field). `rug_runner_y` is `rug_runner` flipped
  left to right; a version brings both files.

## Scale guide (agreed 8 Dec)

Every figure, animation and piece of furniture is drawn to one scale, so a person fits the chair they
sit in and the door they walk through. The numbers live in `godot/ui/scale_guide.json`, in two sets:
`now` (today's art) and `proposed` (the guide). Tune them in the **scale room** (Esc menu, "Scale
room"): grey blocks at the guide's sizes, walkable with the arrow keys; walking onto a seat sits you
down. Tab switches now/proposed, 1 and 2 zoom 1x/1.5x, and F5 reads the file again after an edit.

- **Agreed (8 Dec):** extra size comes from drawing the art larger at the same pixel size, never from a
  non-whole zoom (1.1x makes some pixels 2 wide and some 3, and they shimmer as the camera moves). One
  pixel density for everything: a larger figure is not sharper than its chair.
- **A seat per cell.** A two-seat couch takes 2 cells and a three-seat couch 3, so figures can sit side by
  side; Vellum can also lie along a couch. Benches and other seating likewise: as many cells as seats.
- **Heights** are in art pixels above the floor (a 50 px person: 1 px is about 3.4 cm upright).
  `figure_seated` is the top of a seated figure's head above its seat. `door` is the opening; the wall
  above it closes the doorway.
- **Agreed 8 Dec (OWNER, after walking the scale room).** New art is drawn to the guide. Today's
  art keeps the sizes above until it is redrawn; replace a piece only by one drawn to the guide.

The agreed numbers (the `proposed` set), in art pixels above the floor:

| What | Height | Today |
|---|---|---|
| Standing figure, top of head | 50 | 45 |
| Seated figure, head top above the seat | 33 | 30 |
| Head | 11 | 10 |
| Chair seat / chair back | 13 / 28 | 9 / 17 |
| Couch seat / back / arm | 12 / 24 / 17 | 7 / 14 / 10 |
| Bench seat | 13 | 8 |
| Bed top / headboard | 14 / 30 | 8 / 14 |
| Table, desk | 22 | 13, 16 |
| Mantel | 38 | 34 |
| Door opening | 62 | 56 |
| Wall | 72 | 56 |
| Vellum sitting / lying / length | 20 / 8 / 22 | 23 / 9 / 16 |

Footprints in cells: chair 1, two-seat couch 2, three-seat couch 3, bench 2 (a seat per cell), bed 1 × 2,
desk 3. A wall piece drawn to the guide is 64 × 104 (72 + 32); the doorway's jambs and lintel leave a
62 px opening.

## Characters

Every person in the game is a **character**: a folder `art/characters/<name>/` with one standing picture
per facing, `south.png`, `south-west.png`, `west.png`, `north-west.png`, `north.png`, `north-east.png`,
`east.png`, `south-east.png` (what PixelLab's character tool exports as rotations). A creature in
world/tiles.json uses one with `iso.character: "<name>"`; the owner is `mage`, Tally is `tally` (Tally's
own choice and approval, 8 Dec: a slate-blue coat to the knee, a parchment collar, the loupe at the hip). Fixed characters, no
paperdolls: the character creator will offer more of them, all in this one format (8 Dec).

- **Facing:** a figure turns towards each step it takes and keeps that way when it stops. +x on the map is
  south-east on screen, +y south-west, both together south. A missing facing shows `south`.
- **Canvas and feet:** any canvas (PixelLab's is 64 × 64); the game finds the feet as the lowest drawn
  row of each picture and stands that on the cell, so empty rows under the feet are fine.
- **Size:** to the scale guide: a 50 px standing figure (the mage is 49).
- **Contrast (OWNER, 8 Dec):** at this size dark on dark vanishes. Mid-tone main colours, wide bright
  accent bands, a light glint on small things (glasses, eyes, brass); or, for a dark-coated figure, the
  contrast at the edges: pale collar and cuffs, a lighter rim along the silhouette. Check new art in the
  game on a dark floor at the 2× screen size before adopting it.
- **Tally and Vellum** change only with Tally's approval. A dark coat works when its body is a lighter dark
  (Tally: slate blue with darker folds), not an outline, which looks cut out and flickers when walking.
- **Portrait:** `portrait.png` in the folder is the character's talk-box picture (any size near 4:5; the
  mage's is 128 × 160, shown at 96 × 120). The owner's card uses it when OWNER has set no portrait of their
  own. `portrait_mouths.png` with `portrait_mouths.json` makes it talk: one row of the portrait with
  PixelLab's seven mouth shapes (rest, closed, small_open, medium_open, wide_open, round, teeth), only the
  mouth changed, rest the portrait itself. A sent line plays once, a shape per sound (portrait_card.gd);
  a streamed reply plays as it arrives and stops within a second of the last words. `portrait_blink.png`
  (the portrait's size, clear but for the closed eyes) blinks over it every 3 to 7 seconds for 0.12 s.
  Scenario screenshots hold portraits still. A creature's `portrait.image` in world/tiles.json wins over
  the character's portrait.
  The mage's (8 Dec): PixelLab regenerated from a description of OWNER element by element (face shape,
  jaw, hair, square glasses, brows, eyes, a neutral look, goatee, light lines at 40), then hand-fixed.
  Its colours (9 Dec, OWNER's choice): the grey wizards' of the old Warhammer winds of magic, a charcoal robe
  with slate trim (was grey with purple), recoloured over every picture with the shading kept.
  Its idle (9 Dec, OWNER's idea): a hand-drawn blink behind the lenses (`portrait_blink.json`: every
  3-6 s, 0.12 s, one in five soft through `portrait_blink_half.png`), and the lips drawn in, OWNER's
  habit: `portrait_idle.json` names idle faces, each a few overlay frames with their holds, played every
  [min, max] s while the card is quiet (never while talking or with the eyes shut). `lips_in` is half,
  in (2-4 s), half, every 15-40 s: both lips roll in, the moustache drops to close its middle gap, the lips
  meet in one tight line under it and the chin bunches below.
  Tally's (8 Dec, Tally's description and approval, every frame): the same way, then grey-green eyes
  with a three-pixel grid glint, one mouth corner lifted, the loupe ring at the bottom; the open mouths
  hand-drawn small and muted ("never outshine the eyes"), and a hand-drawn blink. It replaces the
  painted portrait and its clips, which stay in art/portraits/ (`portrait.stored_painted`).
  Vellum's (9 Dec, Tally's description and approval): a loaf, half-lidded amber eyes, the white left
  forepaw in full, the tail round the front ending in a 9 px black tip with a lighter rim so it shows on
  the card. It shows when OWNER interacts with Vellum. Its blink keeps a cat's pace
  (`portrait_blink.json`: every 5-10 s, 0.25 s, and one in four a slow blink through
  `portrait_blink_half.png`), and `portrait_mrrp.png` shows for 0.4 s when the parser's reply has a cat
  sound in it (mrrp, meow, purr…). No mouth shapes: Vellum never speaks.
- **Breathing** (OWNER, 9 Dec: "an animation, not magically hovering over the floor"): a standing figure no
  longer bobs. With `breath.json` beside its pictures (`{"split": 0.55, "every": 4.0}`), the game makes a
  breathing-in picture per facing from the standing one: the body above `split` (a share of the drawn
  height from the top) rises one pixel and the row at the split stretches to meet it, so the feet stay
  planted. It shows for about 40% of each breath of about `every` seconds, the clock warped per figure,
  whenever the figure stands (also while talking), except during a fidget. The mage has one, and Tally's
  (Tally's yes, 9 Dec: "as it stands").
- **Nothing alive keeps exact time** (OWNER, 9 Dec): body timings vary. A portrait's blink and idle holds
  last 0.8x-1.2x their number (or anywhere in a [min, max] given in its place), each fidget play runs
  0.85x-1.15x its frames' pace (picked per play from the clock, so pictures stay repeatable), and a
  sleeper's breaths come a little faster or slower in turn (`sleep_frame` warps the clock).
- Poses (sitting, lying) still use the placeholder handling on the standing picture until a character
  has pose art.
- **Vellum** is `vellum` (Tally's choice and approval, 8 Dec): one white left forepaw, 2 px where it can be
  seen, a black tail tip in every facing. Asleep it is still drawn as a loaf until it has sleeping art.

## Wall variants

The renderer works out each wall cell's variant from its four neighbours (`wallVariant` in
`godot/world/walls.gd`); the map stays one `#` per wall. A neighbour that is a wall or a door joins the
wall, so a door is a gap in a wall line, never its end. Grid directions on screen: N (y − 1) up-right,
E (x + 1) down-right, S (y + 1) down-left, W (x − 1) up-left.

| File | Neighbours | What it is |
| --- | --- | --- |
| `wall_right.png` | E and W | a run along x, like a room's back-right wall (`\` on screen) |
| `wall_left.png` | N and S | a run along y, like a room's back-left wall (`/` on screen) |
| `wall_right_door.png`, `wall_left_door.png` | as above, one of the two is a door | the jamb beside a door, with its frame on the right; the game mirrors it when the door is on the left end (W of an east-west run, S of a north-south one), and draws the plain run while the wall is faded |
| `wall_right_door_back.png`, `wall_left_door_back.png` | as above, the door on the far side | the jamb that turns its door side away from the camera (the east post of an east-west door, the south post of a north-south one): the plain run with the frame's top peeking over the back edge, never mirrored. Optional; see "Hidden-side jambs" |
| `wall_corner_inner.png` | S and E | top of the screen: a room's back corner, seen from inside |
| `wall_corner_outer.png` | N and W | bottom of the screen: the corner pointing at the camera |
| `wall_corner_left.png` | N and E | the left corner of a room on screen |
| `wall_corner_right.png` | S and W | the right corner of a room on screen |
| `wall_end.png` | one | the end of a wall line |
| `wall_pillar.png` | none | a wall standing alone |
| `wall_tee_ne.png`, `_se`, `_sw`, `_nw` | three | a T; the name is the screen direction of its stem (the arm opposite the missing one) |
| `wall_cross.png` | four | a crossing |

A 5 × 5 room, walls all round and a door at (0, 2), as the screen shows it (each letter is one wall
cell, where the renderer puts it):

```
          i                 i = wall_corner_inner   (0,0)
        D   R               R = wall_right          (E–W runs: upper right and lower left)
      +       R             L = wall_left           (N–S runs: lower right; upper left has the door)
    D   room    R           D = wall_left_door      (0,1) and (0,3), beside the door
  l               r         + = door                (0,2)
    R           L           l = wall_corner_left    (0,4)
      R       L             r = wall_corner_right   (4,0)
        R   L               o = wall_corner_outer   (4,4)
          o
```

### Hidden-side jambs

Found on Tally's bug list (9 Dec, item 1) and fixed 10 Dec. Every doorway has two posts. One turns its
door side towards the camera, so its frame (a column, a beam) is in view. The other turns it away. The
old rule drew that second post by mirroring the first, but mirroring an isometric block swaps its two
visible faces: the frame lands on the front face and looks out the wrong way (it faced south-west at
(24,16), (30,12), (58,16) and (64,12)). No mirror can fix that; the post needs its own picture.

What it looks like: the plain run (`wall_right.png` / `wall_left.png`) with only the top of the frame
showing, peeking over the back edge of the wall top near the doorway, about 7 px wide and 5 tall at
x 20-30, y 1-5 on the 64 × 88 east post. `wall_left_door_back.png` is the same patch flipped
(x → 63 − x) onto `wall_left.png`; the two blocks' top edges are exact mirrors, so it lines up.

| Post | Door on its | File | Before |
| --- | --- | --- | --- |
| west post, east-west run | E (down-right) | `wall_right_door` | as drawn |
| east post, east-west run | W (up-left) | `wall_right_door_back` | `wall_right_door` mirrored |
| north post, north-south run | S (down-left) | `wall_left_door` mirrored | the same |
| south post, north-south run | N (up-right) | `wall_left_door_back` | `wall_left_door` as drawn |

`walls.gd jamb_hidden()` names the posts; a set without `_back` files keeps the old mirroring, so the
other sets look as before. So far only dressed-stone has them (drawn by hand in Aseprite, 10 Dec).

What we learned making it:

- **Generators can't place it.** PixelLab edits and inpaints put the column on the wrong face or the
  wrong corner each time (60 generations); a mask over the empty pixels above the back edge found the
  place, and a hand pass in Aseprite made it look right.
- **Half-transparent pixels.** The first Aseprite pass had 22 pixels at 50-99 % opacity (a soft brush
  or a layer below 100 %). In the game those blend with whatever is behind, so the capital went dim and
  brown over the floor. Wall art is fully solid: check for alpha between 0 and 255 before a file goes in,
  and make soft edges with in-between greys, not transparency.
- **Light the rim, not the outline.** Its edge in the wall's dark outline colour made a hole; the lit
  rim (`#747e80`, the west capital's band) made a capital.
- **Check every doorway.** A 7 × 7 room with a door in each wall shows all four posts at once.
- **Jamb tint.** The dressed-stone and frieze-stone jamb files were a different stone from their walls
  (warm brown beside cool grey, Tally's item 4). They were recoloured by brightness rank to the wall's own
  palette: each jamb pixel takes the wall colour at the same brightness percentile.

**For later: other wall sets.** All seven sets share one block shape (the back edge sits on the same
pixels in every set), so the place is fixed and the colours can be taken from each set's own door
frame by brightness rank: a script could make `_back` files for any set in seconds. What does not carry
over is the shape. The round capital suits column frames (dressed-stone, frieze-stone); ochre-plaster,
plaster-timber, dark-panelling, cellar-stone and brick-skirting frame their doors with square beams,
planks or blocks, and need a square top. Plan: a few small hand-drawn shapes (round, square, perhaps flat),
each wall set naming one, and a check that a new set's back edge still lines up. Not built yet.

As before, any wall between the owner and the camera is drawn at 30% opacity, whatever its variant.

**Fallback**, per cell: the variant's own file, then for a jamb its plain run (`wall_left_door` →
`wall_left`), then `wall.png`, then the code-drawn wall. So `wall.png` alone still covers every wall,
and variants can be added one at a time.

**In the shipped maps** (counted by the tests): the ground floor has wall_right 196, wall_left 52,
wall_left_door 12, wall_right_door 8, wall_tee_ne 4, wall_tee_sw 4, wall_corner_left 2,
wall_corner_right 2, wall_end 2 (beside the braziers in the Hearth's walls), wall_tee_se 2,
wall_tee_nw 2, wall_corner_inner 1, wall_corner_outer 1, wall_cross 1. The cellar: wall_right 22,
wall_left 10, and one of each corner. No pillar is used yet.

## Light: draw neutral

The game lights every sprite itself (`shade()` in iso.js): each tile's light (the room's base light
from `world.lighting` in world/vault.json, plus every fire, brazier and candle in reach) is multiplied
into the sprite, ×1.6 (`SPRITE_GAIN`) and capped at 1.15 per channel (`SPRITE_CAP`), in 16 steps
(`spriteFactor()`), keeping the sprite's own alpha. Floors get a further ±7% per tile so they never
look stamped.

- **Draw under neutral, even, white light**, at the full brightness the object should have in the
  best light. No baked-in fire glow, no cast shadows, no ambient occlusion on the floor around it,
  no coloured rim light. The same file then serves a gloomy cellar and a bright room.
- What a sprite shows, as a fraction of its drawn colour (r / g / b), with no flame near:
  - `bright` (level 2.05, warm 0.1, white 1): **1.0 / 0.94 / 0.94**, full colour, neutral with a
    slight warmth. `white` swaps the cool violet base light for neutral white before `warm` tints it.
  - `lit` (level 1.6, warm 0.15, white 0.7): about 0.69 / 0.63 / 0.69.
  - `dim` (level 0.7): about 0.19 / 0.19 / 0.31, cool.
  - `gloom` (level 0.3): about 0.06 / 0.06 / 0.13, blue-black, on purpose.
  - Rooms with their own level instead of a preset keep the older violet base light: the
    Scriptorium (level 2.0, warm 0.35) shows about 0.7 / 0.5 / 0.7.
- **Brighter than drawn, only by a fire.** No room's light alone takes a sprite past 1.0 (a test
  checks every preset and room). A flame's light adds on top, and near one a sprite can reach
  1.15 of its colour (1.125 after the 16 steps), so the warm pool by a fire still reads in a bright
  room. Past 1.0 the game adds a second, darker copy of the sprite on top (a canvas multiply cannot
  brighten). Keep the brightest drawn colours a little below white if they should not clip there.
- Flames: a `brazier` or `candle` file still gets the game's glow drawn over it. Paint the bowl or
  stick, and mark the flame in a self-lit mask (below) so it is not darkened with the rest.

## Self-lit mask

An optional second PNG marks the parts of a sprite that give their own light: painted flames,
candle tips, glowing cyan and magenta runes.

- **Name:** the tile id, then `_glow.png`, beside the sprite in `art/assets/`: `candle.png` and
  `candle_glow.png`. Same naming rules as the sprite. A mask with no sprite is ignored.
  A wall variant can have one too (`wall_left_glow.png`), next to its own file.
- **Size:** exactly the sprite's size, pixel for pixel.
- **Content:** only the alpha counts. Opaque where the sprite is self-lit, clear everywhere else;
  colour is ignored (white is easiest to see). Partial alpha gives a partial glow, but keep hard
  edges as for the sprite.
- **Effect:** the sprite is drawn lit as usual, then the masked part is drawn again on top at its
  full drawn colour, ignoring the room's light. So a rune stays bright in the gloom, and in the
  bright preset (already at about full colour) it barely changes. Walls cut to 30% opacity cut the
  glow too.
- **No mask:** the sprite is lit as before. A mask that fails to load, or whose size differs from
  the sprite, is dropped with one console warning and the sprite is lit as usual.
- The test room shows a third column, "file, no glow", for a tile with a mask, so the mask's effect
  is side by side under each light.

## Moving art

Any drop-in can move: add frames beside it in `art/assets/` and the Godot client plays them. No
code per piece. (The browser shows the plain file.)

- **Loop frames:** `<id>.png` is frame 0, then `<id>_f1.png`, `<id>_f2.png`… (up to 24), played round
  and round at 6 frames a second: fire, candles, torches, a clock's pendulum.
- **Rare frames:** `<id>_r1.png`, `<id>_r2.png`… play once now and then (every 40 to 140 seconds,
  picked per place), at 8 frames a second, then the loop carries on: the imp at the mouse hole, a
  painting's eyes, a blink. A tile can have rare frames and no loop.
- **Every frame** is the same size as `<id>.png` and uses the same anchor; a frame can have its own
  mask (`<id>_f1_glow.png`).
- **Phase:** each place starts its loop at its own point, so two candles don't flicker in step. All
  the cells of one piece (a footprint group: the fireplace) share the first cell's phase, so they
  move together; make their frames in step.
- **Wall pieces** too: frames beside the piece a wall cell uses (`wall_left_r1.png`…) play there: the
  mouse hole is a wall piece with rare frames.
- **Figures** move the same way: frames beside a creature's `iso.sprite` (`tally_f1.png`…) play while
  it stands still: breathing, a blink.
- **Walking figures (planned; what the glide asks of the art).** Figures glide from cell to cell at a
  steady pace, one cell per step (`Walking.glide`, #154). Walk frames should fit that movement:
  - **Pace, one cell per step:** the owner 300 ms walking and 170 running (R toggles), Tally 380, Brass 430, Vellum 520 (about 360 when
    hungry), the imp 190. The frame will be picked by distance walked, not by time, so feet keep to the
    floor at any pace and a hurrying Vellum needs no frames of its own.
  - **A cycle is two cells** (left foot, right foot): 8 frames for a cycle, 4 a cell, is the target; 6 (3
    a cell) is the least that reads as walking. Frame 0 is a contact pose, with the feet at the cell's
    centre.
  - **Facings:** all eight, as a character's standing pictures (see "Characters"): routes step along
    the map's x and y, which on screen are the four diagonals; the keyboard adds the other four.
  - **Size and anchor as the standing picture:** the same canvas, feet at the same row, no floor under
    them, lit by their cell like the rest. Names, once the code reads them:
    `art/characters/<name>/walk/<facing>_f1.png`… `_f8`.
  - **Walking in place** (the treadmill, the `walk` pose) plays the same south-east cycle at the
    figure's own pace.
  - **Running** (the owner only, for now): its own cycle, `<name>_run_se_f1.png`…, same rules; without
    it the walk cycle plays faster, which reads as a hurried walk.
  - **In the game (#159):** the frame is picked by distance walked, a cycle of the frames every two cells;
    a figure with no walk frames glides on its standing picture. The mage's walk is PixelLab's
    `walking-8-frames` template on its character, all eight facings.
  - **Tally and Vellum (Tally approved, 8 Dec):** all eight facings drawn, none mirrored. Tally's walk
    is the same template on Tally's own skeleton (skeleton-v3), with a half arm swing in W, E and SE so
    the ledger stays under the arm; the ledger in W is a flat 5x7 book with a spine, and N, NE and NW
    show a parchment edge (N and NE a brass glint under the belt too). Vellum's is the cat
    `walk-8-frames` template, **one cycle per cell** (iso `"walk_cells": 1`; the default is 2), with
    the standing rules in every frame: the white left forepaw, 2 px, tracked frame to frame where it
    shows; no other white; the other feet #6e7784 or darker; the black tail tip; the two ambers.
  - **Tally's fidgets (Tally's design and approval, 9 Dec):** `characters/tally/fidgets.json` and
    `fidgets/<fidget>/<facing>_fN.png` (64x64, frame 0 is the standing picture, same feet). A loupe
    peer, a ledger tick and an ink rub, each only in the facings where it reads (the loupe from behind
    would read as a wave): standing only, not walking, sitting, talking or writing a reply
    (`tally.quiet`), one every 20-40 s from those the facing has. Picked from the clock alone
    (godot/world/fidgets.gd: 30 s windows, a start 2-12 s in), so test pictures at time 0 stand still.
    `order` lists frames, `hold` gives a frame's seconds (else `frame`, 0.15 s). Made from PixelLab clips
    with the body kept still where the clip redrew it, the standing picture's hand fixes carried in, the
    loupe's belt ring gone while it is in the hand, and lost faces pasted back.
  - **Vellum's fidgets (Tally's design and approval, 9 Dec):** `characters/vellum/fidgets.json` and
    `fidgets/<fidget>/<facing>_fN.png` (32x32, frame 0 is the sitting picture). A wash with the white
    forepaw (its foot leaves the floor while it is up; no white on the floor then, and in NW, where only
    one front foot shows, the floor foot is the grey other forepaw), in every facing but N; a tail flick
    that moves only the black tip, in S, SW, W, E and SE (from behind neither reads; in NW and NE the
    flick was a sweep). Sitting awake only (`cat.quiet`, residents.gd): not asleep, on a lap, walking,
    batting, in a purr or pounce, answering a call or following after being fed. Tally's cadence with
    `"offset": 15`, so Vellum starts 17-27 s into Tally's window and the two never fidget together.
    Made from PixelLab clips on the approved sitting picture: only the pixels the clip moves, the old
    reference's pale feet flattened to #6e7784, the tip black as deep as the sitting picture's.
  - **Vellum asleep (Tally approved, 9 Dec):** `characters/vellum/sleep/sleep_f1.png` and `_f2.png`, a
    curled ball, nose in the tail, the black tip lying over the muzzle with a lighter rim, the white
    forepaw clear at the front. One pose, never mirrored. It breathes: frame 2 raises only the top edge
    by a pixel, each frame held 1.5 s. On a lap it sits `LAP_SINK` (6 px) lower, on the knees, so the
    face shows. While Vellum is asleep its card keeps the closed-eye frame and does not blink. A cat
    without sleep frames keeps the drawn loaf.
- Pictures from `godot_check.py` stand still at time 0, so they show frame 0.
- To look at new art in place: `godot --path godot -- --offline <examples> --scenario world --at x,y
  --shot out.png` stands you at x,y first; `--time t` sets the clock (shots at several times show a
  light's pulse or a piece's frames).
- **Inspect lines:** a moving piece's `desc` in world/tiles.json is said whenever it is inspected ("A
  window. You feel a slight draft."). An optional `descStir` is added within 30 seconds of its rare
  frames starting ("The curtain is still settling."), so what you just saw move gets mentioned.

Ideas waiting for art: torches and candles, a grandfather clock's pendulum, a wall with a mouse
hole where a little imp looks out now and then (rare frames), a painting whose eyes move (rare),
a window where the curtain stirs in a draught or someone peeks in now and then (rare), Tally and the
residents breathing and blinking. Small things that make the place feel lived in.

## Art versions

Candidate art is kept side by side, never thrown away, and swapped in live (obsidian_vault/art.py).

- **A version** is a folder `art/assets/candidates/<piece>/<version>/` with a `version.json`
  (`{"title", "note", "tiles": [tile ids it draws], "preview": "preview.png"}`; `tiles` defaults to
  `[piece]`) and its files named as in `art/assets/` (`fireplace.png`, `fireplace_f1.png`,
  `fireplace_side_glow.png`…). Version ids: lower case, digits, `-`, `_`. Loose files in a piece's
  folder (tries, contact sheets) are not versions.
- **The choice** per piece is saved in the game's state folder (`art.json`): a version, `drawn` (no
  file: the game's drawn shape), or nothing (the installed art in `art/assets/`). A chosen version
  replaces every file its tiles have; `/api/world`'s `asset_paths` says where each file is.
- **Who swaps:** OWNER in the test room (F9: a row of buttons for the tile's piece), Tally with
  `use_art` (after `art_versions`, which shows the previews). The game draws it again at once.
- **A tile can borrow** another's file: `iso.assetFrom` (the fireplace's right cheek,
  `fireplace_side_e`, draws `fireplace_side.png` when it has no file of its own), so single-cell and
  joined versions both fit the same map.
- **A version can bring its own light:** `"light": {"<tile id>": {"color": "#ffa040", …}}` in its
  `version.json` changes that tile's `iso.light` fields while the version is chosen (a warm lantern on
  the lamp post lights warm, not green). Only tiles that already give light take it.
- To add a version: make the folder, its files and `version.json` (a preview helps Tally), and it is
  on the list the next time the world loads. To retire one, delete its folder; a piece showing it
  falls back to the installed art.
## Light kinds

A piece's light is part of its tile (world/tiles.json, `iso.light`), so it goes wherever Tally puts the
piece: `{"color", "radius", "strength", "kind", …}`. `color` is a palette name or any `#rrggbb`. Kinds
(godot/world/lighting.gd `light_now`), all worked out
from the clock and the piece's position, so two of them never move in step and a still picture repeats:

- **steady** (the default): always the same.
- **flicker** (`"flicker": true` still means this): rapid and irregular, a flame (0.76 to 1).
- **pulse**: a smooth, slow swell and fade; `period` seconds (4), dimming by `depth` (0.35) at the
  low. A scrying orb, a magical core.
- **strobe**: steady, with a sharp flash (`flash`, +1.5) about every `every` seconds (8) that is gone
  in a third of a second. A spark, a faulty rune.
- **shift**: steady strength, the colour drifting from `color` to `color2` and back over `period`
  (6). The arcane lamp post's two greens.

**Lit only when dark:** `"dark_only": true` on any kind (the reading candles; lamp posts later). In
a room that follows the day (its lighting row has `daylight`, as the Atelier), the light, its flame's
glow and its `_glow.png` pixels fade in through dusk (18 to 20) and out through dawn (6 to 8): its
strength times `1 - dayness` (lighting.gd `dark_share`, and the `l_par.w` flag in
floor_light.gdshader for the floor). By full day the flame stands still on its first frame. In a room
with no daylight (the ground floor, the cellar) it is always dark there, so the light stays lit.

**Halo:** `"halo": true` (or `{"radius": 24, "alpha": 0.45, "at": px above the anchor}`) draws a soft
glow on the piece in its light's colour now, swelling with its strength now, added to what is
beneath (the flames' glow layer). Put `at` on the glowing part (the orb, the crystal).

A new piece is one tile (look, `desc`, light, `"movable": true`, a letter in world/vault.json's
legend) plus its art in art/assets/ (with a `_glow.png` for the part that shines). Tally can then
place it anywhere (`place_furniture`).

### Light ideas (not built yet)

- **Sweep / pan**: a beam turning like a lighthouse: a light whose reach is a cone, its angle from
  the clock; cells light only inside the cone (a lantern swung, a searchlight in the cellar).
- **Wave / ripple**: bands of light travelling across the floor: add `sin(distance − t·speed)` to a
  light's falloff, so rings move outward (the still pool, a fountain, an energy wave).
- **Gobo / shadow play**: a pattern over the light (leaves in wind, blinds): a small mask texture
  scrolled with the clock and multiplied into the light a cell gets (a window's light on the floor).
- **Volumetric / god rays**: visible beams in dust: drawn shafts (additive, fading quads) from a
  window or a high light, drifting slowly, under the figures but over the floor.

## On furniture

Some pieces stand on furniture, not the floor: `"place": "surface"` in world/tiles.json (the small
scrying orb). Pieces with a top say how high it is: `"surface": {"top": 13}` (pixels above the floor
cell; the table 13, the writing desk 18, the map table 12, Tally's desk 16, the archive shelves 30, the
bookshelves 46).

- Tally sets one with `place_furniture` on the cell of the table, desk or shelf; it is refused on bare
  floor. One thing per cell. `clear_furniture` there takes it off first, then the furniture. Swapping
  the furniture for another piece takes what stood on it away too.
- Saved with Tally's other changes (`on` in the state folder's world.json); `/api/world` lists them in
  `on`: `[{x, y, level, item}]`.
- The Godot client draws it right after the piece under it, raised by the top, lit by that cell's
  light, with its own light and halo; inspecting the piece adds "On it: …". The browser game shows
  none of this (no new browser work since 1 Dec 2026).
- Art: as any drop-in (anchor at `(w/2, h − 16)`), the object's base at the anchor, small enough for a
  table (the small orb is about 28 px wide).

## Transparency

32-bit PNG with alpha. Use hard, 1-bit edges (fully opaque or fully clear) for pixel art; partial
alpha works but softens at zoom. The game keeps the file's alpha when it lights it.

## Where files go, and naming

- Folder: **`art/assets/`**.
- Name: the **tile id** from world/tiles.json, then `.png`: `wall.png`, `floor.png`, `shelf.png`,
  `brazier.png`, a wall variant name from "Wall variants" (`wall_left.png`), or a variety file (`floor_v1.png`). Lower case letters,
  digits and `_` only; other names are ignored.
- The server lists the folder when the page loads the world, so a new file shows after a reload.
  No file: the tile keeps its current art. A file that fails to load: the tile keeps its current art
  and the browser console shows one warning.
- Judge a file in the test room: **F9**, or **Test room** in the Esc menu. The wall variants are in its
  list too; one without a file says which file it falls back to.

Related: [pixellab.md](pixellab.md) (making tiles with PixelLab), [art/assets/README.md](../art/assets/README.md), [release-process.md](release-process.md)
