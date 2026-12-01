# The great map table (2026-12-01): sprite run 3 of 6

The map table is 18 cells (9 × 2), and the game draws each from one file, so it is designed as one
cell that tiles: `create_image_pixflux` at strength 60 over a one-cell guide (`guide.png`: the box,
h 12, f 1, with its parchment top), then the rim of each cell's top repainted from a little further
in, so neighbouring cells flow into each other. 3 generations.

Art versions (swap live: `use_art map_table vault-plan`, or the test room's row):

- `parchment`: an old map with ink coastlines; a faint frame per cell (reads as panels).
- `sea-chart`: a sea chart with brass-studded edges; a strong frame per cell.
- `vault-plan`: a pale plan of a vault; its cells join into one surface.

Each `preview.png` is a 4 × 2 piece of the table. `preview-maproom.png`: `vault-plan` in the Map Room in
the game. The compass rose and loose pages already have versions (candidates/compass_rose/, papers/).
