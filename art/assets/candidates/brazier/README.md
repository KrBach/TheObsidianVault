# Braziers and reading candles (2026-12-01): sprite run 2 of 6

Light sources, and a test of the moving-art loops (Tally's order). `create_image_pixflux` for each
piece, then PixelLab `animate_image` on a crop around its flame (6 frames). Only fire-coloured pixels
are taken back from each frame, so the iron, stone and wax stay still. Each frame has a `_glow` mask
for its flame. 8 generations (4 pieces, 4 animations).

Art versions (swap live: `use_art brazier iron-bowl`, the test room's row):

- `brazier/iron-bowl`: a round iron bowl on three legs, coals and a lively fire.
- `brazier/stone-basin`: a square stone basin on a short pillar, a tall flame with sparks.
- `candle/iron-stand`: a thick cream candle on a black iron stand.
- `candle/candelabrum`: a brass floor candelabrum with three candles (its flames are faint on some
  frames).

Each version folder has `preview.gif` (the loop, x4) and `preview.png`. `candle/preview-library.png`:
the iron-stand candles in the library, in the game. Until one is chosen, the old art shows.
