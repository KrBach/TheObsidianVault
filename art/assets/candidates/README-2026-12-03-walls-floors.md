# Walls and floors, heavy run (2026-12-03)

Candidates only: nothing here is a default. Each kind is an art version, so it shows in `art_versions`
and swaps live with `use_art` (or the test room, F9). 88.2 PixelLab generations in all.

## Walls (piece `walls`, 7 versions)

Made with `create_tiles_pro` as isometric blocks: `tile_size=64`, `tile_height=88`,
`tile_view_angle=30`, `tile_depth_ratio=0.875`, `outline_mode="segmentation"`. 15 generations per
sheet of 16; three sheets. Each version holds `wall`, `wall_left`, `wall_right` (two different blocks)
and `wall_left_door` / `wall_right_door` (the same jamb block in both; not mirrored). Corners, ends and
tees fall back to `wall.png`.

- `contact-2026-12-03-walls-1.png`, sheet 24512eb6, left to right in rows of 8: 0-3 dressed stone,
  4-7 cream plaster with timber, 8-11 damp cellar rubble, 12-15 dark panelling.
- `contact-2026-12-03-walls-2.png`, rows 1-2 sheet f1207635 (door jambs: 0-3 stone, 4-7 plaster,
  8-11 cellar, 12-15 panelling); rows 3-4 sheet ea0b9ac8 (0-3 brick with oak skirting, 4-7 ochre
  plaster, 8-11 stone with frieze, 12-15 brick with stone jamb).
- Versions: dressed-stone, plaster-timber, cellar-stone, dark-panelling, brick-skirting (wildcard),
  ochre-plaster (second plaster try), frieze-stone (second stone try).
- A first try with `create_image_pixflux` (64 × 88) made a thin pillar, not a block: `walls/tries/`.

## Floors (piece `floor`, 12 versions)

`create_tiles_pro` with the flat-floor settings in docs/pixellab.md, 10 generations a sheet, three
sheets. Each version is `floor.png` plus `floor_v1.png` and `floor_v2.png` (hearth-mosaic has two).

- `contact-2026-12-03-floors-a.png` (82e305c6): 0-3 worn flagstone, 4-7 dark oak, 8-11 pale boards,
  12-15 cellar cobbles.
- `contact-2026-12-03-floors-b.png` (6c6c5858): 0-3 hearth mosaic (0 and 1 are medallions that will
  not tile, unused), 4-7 herringbone brick, 8-11 sandstone slabs, 12-15 walnut parquet.
- `contact-2026-12-03-floors-c.png` (8cfbc8b6): 0-3 dark slate, 4-7 wide dark oak, 8-11 slate and
  terracotta checker, 12-15 earth with sunken cobbles.
- All 48 tiles are kept in `floors/sheet_a`, `sheet_b`, `sheet_c`.
- Not done: the 5 × 5 tiled patches per kind. Look at them in the game with the version chosen.

## Seats and tables (6 versions)

`create_image_pixflux`, isometric, 1 generation each: `contact-2026-12-03-seats-tables.png`, left to
right chair/high-back-oak, chair/high-back-slats (64 × 56), bench/window-green, bench/window-wine
(64 × 44), table/refectory-dark, table/refectory-trestle (64 × 48). Chairs are one facing only.

## How the files were saved

The per-tile links of a tile sheet are on the storage host, which `fetch_asset.py` refuses, and a
sheet's ZIP names tiles `<folder>_<n>.png`. Each chosen tile went through `reduce_colors`
(256 colours, 0.1 generation; the tiles have far fewer) to get a single-PNG link on api.pixellab.ai,
then was fetched under its tile name.

**9 Dec, Tally's table pick:** `round-pedestal` is installed as `art/assets/table.png`; `refectory-dark`
had its painted grey floor cut out by hand and stays as the second version; `oak-legs` and
`refectory-trestle` were dropped (floor patches baked in). They remain in git history.
