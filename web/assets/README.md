# Drop-in sprites

Put a PNG here named after a tile id in `world/tiles.json` (for example `wall.png`, `floor.png`,
`shelf.png`) and the game draws it for that tile instead of its current art, lit by the room. Restart
the game or reload the page to pick up a new file. Walls can also differ by orientation
(`wall_left.png`, `wall_corner_inner.png` and so on), falling back to `wall.png`. The sizes, anchor and rules are in
[docs/tile-spec.md](../../docs/tile-spec.md). Open the test room (F9, or "Test room" in the Esc menu)
to see a file at every zoom, lit dark and bright, next to the current art.
