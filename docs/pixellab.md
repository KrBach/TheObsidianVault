# Making art with PixelLab

Lessons from the first floor tiles (November 2026), so generations are not wasted. Read this before
any PixelLab call, together with [tile-spec.md](tile-spec.md) for sizes and anchors.

## Before you generate

- **Read the tool's reference first; it is free.** `search_help(tool="<tool name>")` lists every
  option, the price and the limits. `get_balance` is free too. Generations are the plan's monthly
  allowance (tier 1: 2,000 a month); the website's daily bonus only counts once that runs out.
- **Check the shape a tool can make before asking it for something.** The cheapest wasted
  generation is the one you never send.

## Which tool for what

| Want | Use | Not |
| --- | --- | --- |
| Flat 64 × 32 floor tiles (and other flat things: mats, inlays) | `create_tiles_pro`, `tile_type="isometric"`, `tile_size=64`, `tile_view_angle=30`, `tile_depth_ratio=0`, `outline_mode="segmentation"` | `create_isometric_tile`: its flattest shape ("thin tile") is still a slab with side faces on a square canvas, never a flat diamond |
| Opaque art that has to tile | `create_tiles_pro` | `create_image_pixen`: made opaque rectangles that do not tile |
| Standing furniture at its exact canvas (64 × 66 and so on) | `create_image_pixflux`, `isometric=True`, `no_background=True`, a palette image (`color_image_base64`): **1 generation** a try, any even size | `create_image_pro`, `create_1_direction_object`: 10 to 15 for a sheet, square or banded sizes |

- `create_tiles_pro` needs a tier 1 subscription. One call gives a **sheet of 16** tiles for **10
  generations** at 64px isometric (number up to 16 prompts; it fills every cell either way). Ask for
  4 ideas and you get 4 brightness steps of each, dark to light, which is useful for matching.
- `outline_mode="segmentation"` leaves no dark rim at the tile edge, so a floor does not show a grid.

## Matching a new tile to existing ones

- **Do not use `style_images` for floors.** In style mode the shape settings are ignored and the
  shape is copied loosely: a flat floor tile as reference came back as 64 × 22 slabs with 10px sides,
  and it cost 15 generations instead of 10. Wasted.
- **Pass the existing tile's palette instead.** Read the colours of the installed tile (a floor tile
  has about 15) and send them as `palette` with `palette_name`, plus any new colours the tile needs
  (the glint tiles added 4 violets). Every pixel then comes from that list, and the shape settings
  still apply.
- Then pick by **brightness**, not only by look: compare the average brightness of the candidates
  with the installed tile (ignoring accent colours like the violet flecks). A tile much darker or
  lighter than its neighbours reads as a hole or a patch in the game.
- Prefer the same **pattern** too: irregular flagstones next to four big square slabs stands out
  even at equal brightness.

## What comes back, and saving it

- Tiles come as a **64 × 64 canvas with the 64 × 32 diamond centred in it** (rows 16–47), hard
  alpha. Floors are placed by their centre, so install them **as they come; do not crop**
  (tile-spec.md allows both sizes for floors).
- Save with `scripts/fetch_asset.py` (errands may not run curl). It accepts the download links
  PixelLab's MCP hands out on api.pixellab.ai: `/mcp/<kind>/<id>/download` for any kind (lowercase
  letters and hyphens, so `tiles-pro` and future kinds work), plus the older
  `/mcp/{images,objects,characters,tilesets,isometric-tile}/<id>/{image,spritesheet}` forms. Other hosts
  (the backblaze storage links included) are refused (exit 3): stop and report it.
- **A `create_tiles_pro` download is a ZIP of its 16 tiles**, not a PNG. Give a folder as the
  destination and every tile is checked, then saved:
  `python3 scripts/fetch_asset.py https://api.pixellab.ai/mcp/tiles-pro/<id>/download
  web/assets/candidates/stone --expect 64x64` → `candidates/stone/stone_0.png` … `stone_15.png`.
  Then copy the chosen one to `web/assets/floor.png` (or `floor_v1.png`).
- Keep every candidate in `web/assets/candidates/<tile id>/` and install one; the others are free
  variety later.

## Before you install

- Look at the whole sheet, then **tile it**: put one candidate in a 7 × 7 floor and a mix of the
  installed tile with the candidate. Mixing all 16 of a sheet is far too busy; one variant beside the
  main tile (`floor_v1.png`) is enough.
- Glowing parts (flecks, runes, flames) get a **self-lit mask**: `<tile id>_glow.png`, same size,
  opaque only on the glowing pixels. With a fixed palette that is just "the pixels in the accent
  colours".
- In the game the room lights every tile, so a neutral, mid-grey tile is right. Judge it in the test
  room (F9) as well as in your own preview.

## Costs so far

| What | Generations |
| --- | --- |
| Floor sheet (16 flat flagstones) | 10 |
| Glint sheet with `style_images` (wrong shape, unused) | 15 |
| Glint sheet with the floor's palette (16 flat tiles) | 10 |
| Fireplace: 3 single-cell tries, 3 side cheeks (`create_image_pixflux`) | 6 |
| Fireplace: one wide three-cell piece over a drawn guide, 4 tries | 4 |
| Fireplace round two: 4 padded-guide tries, 3 detail passes over wide3, 1 ornament sheet | 8 |
| Fireplace round three: 3 clean-ups of the moved opening, 1 flame animation (40 × 40, 6 frames) | 4 |

## Furniture lessons (the fireplace, 2026-12-01)

- **It draws the front facing lower right.** Ask for that and mirror the image (free) when the piece
  faces lower left. A "direction" or "faces lower left" in the prompt did not change it.
- **A multi-cell piece made one cell at a time does not join:** each cell gets its own base and
  trim. Make the whole piece at once instead: draw a guide in the game's geometry (each cell's
  64 × (h + 32) canvas at its screen offset: along x, +32 right and +16 down per cell), pass it as
  `init_image`, and cut the result back into the cells' canvases. `init_image_strength` **45**
  painted it well; 80 stayed plain, 120 and 220 barely changed the guide.
- **A generated top can come back cut flat** where the guide's point is. A padded guide didn't help. What did:
  fill the point by hand in the image you like and use *that* as `init_image` at strength ~150 with "keep
  exactly this shape, add more detail" (220 flattened it again).
- **For small things on furniture, generate them as a separate sheet and set them by hand.** Asking the
  model to add them to a finished piece gives stray blobs.
- **To animate part of a big piece,** run `animate_image` on a crop of just that part and take back only
  its own pixels (a flood fill of the fire and the dark inside); the rest stays the still image, so
  nothing shimmers. `fetch_asset.py` refuses the frame URLs' `?index=N`: fetch them with curl.
- Cells that share a tile id share one file, so a sliced piece whose ends differ needs an id per
  end (see web/assets/candidates/fireplace/README.md).
- The self-lit mask is just the ember colours of the forced palette.

- **Flat pieces (doors, mats) need `create_tiles_pro`:** pixflux made the door a thick slab. One
  sheet holds four ideas × four, so put every flat piece you need in it.
- **Give the palette the object's own colours** (cork, brass, parchment): with only stone and embers
  the cork came out glowing orange.
