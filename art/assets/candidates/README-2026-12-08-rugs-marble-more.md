# Rugs, marble, easel, window and more (2026-12-08)

Candidates only: nothing here is picked or installed. 58.6 PixelLab generations in all (35 for three
tile sheets, 22 single `create_image_pixflux` tries, 1.6 for colour-reduce save links); no credits.

Each piece folder below holds versions in the art-versions format (`<piece>/<version>/version.json`
plus the file named after the tile id). Pieces whose tile id already exists in world/tiles.json show
in `art_versions` straight away; the three rug kinds do not until a tile exists for them.

## Shows in art_versions now (tile id exists)

- `floor`: marble-cream, marble-green, marble-dark-grey (three variants each; sheet `floors/sheet_marble`,
  tiles cb6f9213; a cooler grey-white set, tiles 4-7, is kept there unused). Cream is far brighter than
  the other floors: judge it under the room light.
- `easel` (64 x 72): landscape-sketch, walnut-blank, night-sky.
- `window` (64 x 88 block, like a wall): stone-arched, stone-lancet and stone-grille match the
  dressed-stone walls; plaster-timber matches the plaster-timber walls. Whole sheet in
  `window/sheet_windows` (b5f3ad02: 0-3 stone arched, 4-7 plaster, 8-11 stone lancet, 12-15 grille).
- `column` (64 x 88): square-ashlar, round-drums, octagonal.
- `scrying_orb` (64 x 62): cyan-pedestal, teal-claw, violet-runes.
- `lamp_post` (64 x 112): green-cage, warm-lantern, violet-prongs. Each has a glow mask (the crystal or
  the lantern's panes); warm and violet bring their own light colour in version.json (Builder, 8 Dec).
- `bed` (64 x 48): oak-grey, iron-blue. A bed is one cell on the map, so the whole bed in one file
  fits (checked in the test room, 8 Dec).
- `treadmill` (64 x 48): wood-brass (reads like a daybed, weak), iron-grey. Builder added three that
  read plainly as treadmills (64 x 64, tall uprights and a hand bar): console-blue, brass-frame,
  iron-ember (6 more generations, 8 Dec).

## Needs wiring first (no tile id yet)

- `rug_round` (64 x 32, flat, transparent around the ellipse): red-ochre, blue-ochre, braided-ochre.
- `rug_runner` (64 x 32): red-ochre, blue-ochre, ochre-stripe. Drawn upper-left to lower-right only;
  the strips stop short of the tile edges, so a run end to end will show gaps. The other axis needs a
  mirrored file.
- `rug_area` (64 x 64 canvas, the diamond filled, like a floor tile): red-border, blue-medallion,
  wine-diamond. Each tile is a whole small rug with its own border, so several side by side read as
  separate mats. Whole sheet in `rug_area/sheet_rugs` (2b8f6f60: 0-3 red, 4-7 blue medallion, 8-11
  ochre stripes, 12-15 wine).

The rugs need tile ids (flat, walkable, drawn under furniture and characters); that is Builder's
furniture work from the 8 Dec requests note, not done here.

## Not done (updated by Builder, 8 Dec)

- Glow masks: done for the three orbs and three lamp posts (the glass and crystals only); the teal and
  violet orbs bring a light colour that matches their glass. All checked in the test room.
- The runner rugs (seamless runs, the other axis) are done with the rug piece itself (requests item 4).
