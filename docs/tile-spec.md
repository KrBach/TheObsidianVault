# Tile spec

What a sprite for the isometric view has to look like, measured from the renderer as it is
(`web/js/view.js`, `web/js/iso.js`, `web/js/palette.js`, `world/tiles.json`). If the code changes, this
file changes with it. Drop-in files are loaded by `web/js/sprites.js` (see "Where files go").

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
  `graph_edge`, `compass_rose`, `stairs_down`, `stairs_up`): **64 × 32**, the diamond filled edge to
  edge, corners transparent, no padding. A floor file replaces every floor variant.
- **Wall pieces** (`wall` and its variants): **64 × 88** (56 + 32), every variant the same size and
  anchor. There is one wall tile id in the map, but the file can differ by orientation; see "Wall
  variants" below. Walls between the owner and the camera are drawn at 30% opacity.
- **Furniture** (height `h` → canvas 64 × (h + 32), object footprint `f`):
  - `shelf` h 46, f 0.85 → 64 × 78; `archive_shelf` h 30, f 0.85 → 64 × 62 (one file per cell; a run
    of shelves repeats it)
  - `desk` h 16, f 0.9 → drawn once, on the middle cell; its two `desk_side` cells are hidden while a
    desk sprite exists, so `desk.png` must span all three cells (wider than 64, anchor still at its
    bottom-centre minus 16)
  - `scribe_desk` h 18, f 0.6 → 64 × 50; `table` h 13, f 0.6 → 64 × 45; `map_table` h 12, f 1 → 64 × 44
  - `brazier` h 14, f 0.35 → 64 × 46; `candle` h 26, f 0.18 → 64 × 58; `bell` h 12, f 0.35 → 64 × 44
  - `notice_board` h 44 → 64 × 76; `fireplace` and `fireplace_side` h 34 → 64 × 66
  - `chair`, `chair_ne` h 9, f 0.5; `bench` h 8, f 0.75; `couch` h 7, f 0.85; `hammock` h 12, f 0.9;
    `bed` h 8, f 0.85; `treadmill` h 4, f 0.8; `cushion` h 3, f 0.45 → 64 × (h + 32)
  - `graph_node`, `cat_bowl`, `quill_toy`: no height set in tiles.json; 64 × 32 plus whatever stands up
  - Taller is allowed: the extra height simply reaches further up the screen.
- **Multi-cell pieces** other than the desk (`map_table`, `fireplace`, `couch`, `bed`, shelf runs) draw
  one file per cell, so for now a big piece is cut into one-cell pieces that tile together.
- Characters (`tally`, `cat`, `imp`, `brass`, `player`) are not covered by drop-in files yet; they use
  `iso.sprite` in tiles.json as before.

## Wall variants

The renderer works out each wall cell's variant from its four neighbours (`wallVariant` in
`web/js/sprites.js`); the map stays one `#` per wall. A neighbour that is a wall or a door joins the
wall, so a door is a gap in a wall line, never its end. Grid directions on screen: N (y − 1) up-right,
E (x + 1) down-right, S (y + 1) down-left, W (x − 1) up-left.

| File | Neighbours | What it is |
| --- | --- | --- |
| `wall_right.png` | E and W | a run along x, like a room's back-right wall (`\` on screen) |
| `wall_left.png` | N and S | a run along y, like a room's back-left wall (`/` on screen) |
| `wall_right_door.png`, `wall_left_door.png` | as above, one of the two is a door | the jamb beside a door (the door may be on either end) |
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
into the sprite, ×1.6 and clamped to 1 per channel, in 16 steps, keeping the sprite's own alpha.
Floors get a further ±7% per tile so they never look stamped.

- **Draw under neutral, even, white light**, at the full brightness the object should have in the
  best light. No baked-in fire glow, no cast shadows, no ambient occlusion on the floor around it,
  no coloured rim light. The same file then serves a gloomy cellar and the bright Scriptorium.
- Light can only darken and tint, never brighten past the file's own colours. Measured: the
  brightest preset (`bright`, level 1.9, warm 0.3) gives about 0.67 / 0.47 / 0.71 (r / g / b) of
  the drawn colour with no flame near; `gloom` about 0.08 / 0.07 / 0.14. Full colour shows only
  close to a fire.
- Flames: a `brazier` or `candle` file still gets the game's glow drawn over it. Paint the bowl or
  stick; a small flame in the art is fine, but it is darkened with the rest (there is no
  self-lit mask yet).

## Transparency

32-bit PNG with alpha. Use hard, 1-bit edges (fully opaque or fully clear) for pixel art; partial
alpha works but softens at zoom. The game keeps the file's alpha when it lights it.

## Where files go, and naming

- Folder: **`web/assets/`**.
- Name: the **tile id** from world/tiles.json, then `.png`: `wall.png`, `floor.png`, `shelf.png`,
  `brazier.png`, or a wall variant name from "Wall variants" (`wall_left.png`). Lower case letters,
  digits and `_` only; other names are ignored.
- The server lists the folder when the page loads the world, so a new file shows after a reload.
  No file: the tile keeps its current art. A file that fails to load: the tile keeps its current art
  and the browser console shows one warning.
- Judge a file in the test room: **F9**, or **Test room** in the Esc menu. The wall variants are in its
  list too; one without a file says which file it falls back to.

Related: [web/assets/README.md](../web/assets/README.md), [release-process.md](release-process.md)
