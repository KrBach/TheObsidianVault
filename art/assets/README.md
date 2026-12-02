# Drop-in sprites

Put a PNG here named after a tile id in `world/tiles.json` (for example `wall.png`, `floor.png`,
`shelf.png`) and the game draws it for that tile instead of its current art, lit by the room. Restart
the game or reload the page to pick up a new file. Walls can also differ by orientation
(`wall_left.png`, `wall_corner_inner.png` and so on), falling back to `wall.png`. The sizes, anchor and rules are in
[docs/tile-spec.md](../../docs/tile-spec.md). Open the test room (F9, or "Test room" in the Esc menu)
to see a file at every zoom, lit dark and bright, next to the current art.

Optional: `<tile id>_glow.png` (for example `candle_glow.png`), the same size as the sprite, marks
the parts that stay at full brightness in any light (flames, runes). See "Self-lit mask" in the spec.

Before making art with PixelLab, read [docs/pixellab.md](../../docs/pixellab.md). To save a PixelLab image here: `python3 scripts/fetch_asset.py <url> art/assets/<name>.png [--expect WxH] [--force]`.
It takes only https URLs from `api.pixellab.ai` in the forms the PixelLab MCP returns, writes only under
this folder, never overwrites without `--force`, and checks the file is a valid PNG (size, partial alpha).
