# Fireplace candidates (2026-12-01)

The first sprite test, the fireplace on its own (Tally's order). Nothing here is installed: Tally picked
none from a description, and Kristian decides. 10 PixelLab generations in all.

All made with `create_image_pixflux` (1 generation each), `isometric`, palette forced to the 15 stone
colours of the installed `floor.png` plus 6 wood and soot browns and 7 ember colours (#4a1206 to
#fff6d0), so they sit on the floor we have.

## Single cells (64 × 66, the size tile-spec.md gives `fireplace` and `fireplace_side`)

`contact-singles.png`, left to right:

- `try1_mirrored.png` (**A**): grey stone, an arched opening, a straight wooden mantel, a hearth slab.
  Tally's lean of the two, from a description.
- `try3_mirrored.png` (**B**): darker stone, a glowing gold rim, a brighter fire with embers on the
  slab. Tally: the gold rim pulls toward the neon Kristian turned down on 30 Nov.
- `try2.png`: faces straight out of the picture, not along the isometric axes. Not usable.
- `side3_mirrored.png`: a plain stone block with a wooden top, the side cheek.
- `side1.png`, `side2.png`: side cheeks that came back with a fire in them. Not usable.

PixelLab draws the opening facing lower right; the fireplace is in the Hearth's north wall and faces
lower left (+y), so the usable ones are mirrored (`*_mirrored.png`, free). Each fireplace has a
self-lit mask (`*_glow.png`): its ember-coloured pixels.

**The flaw:** three single cells in a row (side, fireplace, side) read as a fireplace between two
separate stone blocks, not one fireplace: each has its own base, and the mantel doesn't carry across.
See the left half of `preview-hearth-A-vs-wide3.png`.

## One wide fireplace, sliced (Tally: "try fixing it once, with at most 6 generations")

`guide-three-cells.png` is a drawn guide of the three-cell block in the game's geometry (128 × 98: the
three cells' 64 × 66 canvases at their screen offsets, the front facing lower left, the opening in
the middle cell). PixelLab painted over it (`init_image`); `contact-wide.png`:

- `wide1.png` (strength 120), `wide2.png` (220): kept the guide almost as drawn. Too faithful.
- `wide3.png` (45): **holds together**: one piece, the mantel across the whole front, the fire in
  the middle cell. 
- `wide4.png` (80): plainer, the top left bare.

`wide3` cut into the three cells' canvases (cell i: x 32i to 32i + 64, y 16i to 16i + 66):
`wide3_cell_w.png`, `wide3_cell_mid.png`, `wide3_cell_e.png`, with masks for the two that hold
fire pixels. In the Hearth they read as one wide fireplace: right half of
`preview-hearth-A-vs-wide3.png` (a preview with the files dropped in, not the game as it is).

**To install wide3** the right cheek needs its own tile id: today both cheeks are `fireplace_side`,
and one id gets one file, but the left and right slices differ (each holds its own end). That is a
small world change (a `fireplace_side_e` tile like `fireplace_side`, and the map's cell (27, 1)), for
Kristian to decide. Then: `wide3_cell_mid.png` → `fireplace.png` (+ `_glow`), `wide3_cell_w.png` →
`fireplace_side.png` (+ `_glow`), `wide3_cell_e.png` → `fireplace_side_e.png`.

`preview-testroom-B.png`: candidate B in the Godot test room (#87): in the dark the fire stays bright
(the mask) and the stone dark.

## Round two: the missing corner, more detail, things on the mantel (Kristian, 1 Dec)

Kristian chose the joined fireplace, but the back corner of `wide3`'s top (towards the wall) is cut flat
in the sprite itself: rows 7 to 10 are empty where the point should be.

- `wide5`–`wide8` (128 × 112, the guide with 14 rows of room above it, a richer prompt, strength 35–60):
  **rejected**. Plainer than wide3, and the top still comes back flat (`contact-wide-rejected.png`).
- So the start image became **wide3 with its corner filled by hand** (the point in the top's own grey), with
  "keep exactly this shape, add much more detail":
  `wide9` (strength 150) keeps the corner and adds stone joints and chips; `wide10` (100) adds a stray
  pot on top; `wide11` (220) went flat on top again.
- `ornaments1.png`: one sheet of mantel things (a black cat figurine, a teapot, a candlestick, a candle, a
  clock, a potted plant). Their grey base plates were dropped and they were set by hand along the mantel
  of wide9: **`wide9_mantel.png`**, the one to look at (`contact-wide-detail.png`: wide3, wide9,
  wide9_mantel).
- `wide9_mantel` is cut into the cells like wide3: `wide9_mantel_cell_w` / `_mid` / `_e`, each with a
  `_glow` mask (fire, embers and candle flames) (`contact-wide9-mantel-cells.png`). It installs the same
  way as wide3, and needs the same `fireplace_side_e` id.

## Round three: the fire moved right, and moving (Kristian, 1 Dec)

The fire read as left of centre. It sat in the middle of the front face, but the right end's side face
makes the eye take the middle of the whole block.

- `wide9_shift.png`: the opening moved 10 px along the front by hand (rough seams), then redrawn over it:
  `wide12` (strength 300, clean but plain), `wide13` (200), **`wide14`** (150: an arch of voussoirs,
  embers under the logs). wide14 lost the back corner again, so it was filled by hand: `wide14_corner.png`;
  with the ornaments: **`wide14_mantel.png`**.
- The flame: PixelLab `animate_image` on a 40 × 40 crop of the opening (6 frames). Only the
  opening's pixels (fire, the dark inside, the logs) are taken from each frame; the stone stays put.
- **`anim14/`** is ready to drop into `web/assets/`, named as the game loads them (PR #94, "Moving
  art"): `fireplace.png`, `fireplace_side.png` (left cheek), `fireplace_side_e.png` (right cheek), each
  with `_f1`–`_f6` frames and a `_glow` mask per frame.
- `preview-wide14-fire.gif`: the flame playing (x4). `preview-hearth-wide14.png`: frame 0 in the Hearth
  in the game (a world copy with `fireplace_side_e` at (27, 1)): the cells join, the corner is whole.

## Round four: a little left, and the back of the fireplace lit (Kristian, 1 Dec)

- `wide15_shift.png`: wide14's opening moved 6 px back left along the front (the strip it leaves takes
  the stone 12 px to its right), so the fire sits a little left of the block's middle.
- The inside back wall was flat black. Now, in every frame, it is lit by the fire: four stepped
  shades of ember orange, dithered, brightest next to the flames and fading towards the arch, and
  pulsing with the flame (brighter on the tall frames, dimmer on the low ones). The shades are in
  each frame's `_glow` mask, so the inside stays lit in a dark room (it is lit by its own fire).
  The fireplace still lights the room as before (its light in world/tiles.json).
- **`anim15/`** replaces `anim14/`: ready to drop into `web/assets/`, the same names.
  `preview-wide15-fire.gif` (x4), `preview-hearth-wide15.png` (frame 0 in the game).

## Round five: the fire deeper in (Kristian, 1 Dec)

The fire (flames, logs, embers) slides right inside the opening with y unchanged, so it sits further back;
what would land on the arch is hidden behind it, and the back wall's glow fills the space it leaves.
Two amounts to choose from: **`anim16_dx3/`** (3 px) and **`anim16_dx5/`** (5 px; more of the logs go
behind the arch). Side by side, playing: `preview-wide16-dx3-vs-dx5.gif`.
- Kristian chose **5 px**. Grey specks (stone-coloured pixels from the animation, and ash marks on the
  logs just outside the moved area) are now left out of the fire, and the glow fills their place.
  **`anim16_dx5/`** is the set to install; `preview-wide16-dx5.gif` plays it, `preview-hearth-wide16.png`
  is frame 0 in the game.
- Frame by frame (Kristian): stray dark pixels inside the opening (from the animation, and dark bits
  next to the logs) are now background, and the back wall's glow has one fixed shape for all frames
  (one centre, the dither in place); it pulses by dimming whole shades. So nothing crawls, the wall
  just breathes. `tools/` holds the scripts that build `anim16_dx5/` (`anim.py`, with `mantel.py`
  for the ornaments and cells and `shiftl.py` for the move), for the next change.
