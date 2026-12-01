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
