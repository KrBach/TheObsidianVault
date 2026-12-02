# Tally's desk with the ledger (2026-12-01): sprite run 1 of 6

Tally's first pick for the furniture run. The desk is three cells along x, so like the fireplace it is
painted as one piece over a guide (`guide.png`, the game's geometry: each cell's 64 × 72 canvas at its
screen offset) and cut into the three cells: `desk_side` (left end), `desk` (middle), `desk_side_e`
(right end, a new tile at map cell (27, 4)). 4 generations, `create_image_pixflux` at strength 45–60.

All four are **art versions** (swap them in the game: Tally's `use_art desk <id>`, or the test room's row
on the desk):

- `dark-brass` (`wide1.png`): dark wood, brass fittings, brass candlestick and inkwell.
- `panelled` (`wide2.png`): panelled front, brass corners, a candle in a brass holder.
- `mahogany-drawers` (`wide3.png`): warm mahogany with three drawers, a red ribbon in the ledger, a
  candle on a stack of books.
- `oak-notes` (`wide4.png`): plain dark oak, a black inkpot with a golden quill, loose notes.

`preview-hearth-all.png`: each one in the Hearth in the game (left to right, top to bottom, as above).
No glow masks yet: the flames are a few pixels and the Hearth is well lit. Until one is chosen, the old
one-image desk (`art/sprites/desk.png`) shows.
