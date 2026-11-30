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
- **Wall pieces** (`wall`): **64 × 88** (56 + 32). There is one wall tile id; the same image is used
  wherever a wall cell is. Walls between the owner and the camera are drawn at 30% opacity.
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
  `brazier.png`. Lower case letters, digits and `_` only; other names are ignored.
- The server lists the folder when the page loads the world, so a new file shows after a reload.
  No file: the tile keeps its current art. A file that fails to load: the tile keeps its current art
  and the browser console shows one warning.
- Judge a file in the test room: **F9**, or **Test room** in the Esc menu.

Related: [web/assets/README.md](../web/assets/README.md), [release-process.md](release-process.md)
