# Scrying orb and arcane lamp post (2026-12-01)

The first pieces made for "furniture brings its own light". `create_image_pixflux`, isometric, 64 px
wide, 2 tries each; one of each is installed in art/assets/ with a `_glow.png` for the part that shines.

- `scrying_orb/try1.png`: pale cyan glass on an iron tripod over stone. Not used.
- `scrying_orb/try2.png` (**installed** as `scrying_orb.png`): deep blue glass with a swirl of light,
  on a dark pedestal. Mask: the glass.
- `lamp_post/try1.png`: an ornate iron post with a caged crystal on a green plate. Not used.
- `lamp_post/try2.png` (**installed** as `lamp_post.png`, its lilac shadow removed): a black iron post
  crowned with a pointed green crystal. Mask: the crystal.

Their light is in world/tiles.json: the orb pulses blue (`pulse`, 5 s), the lamp drifts between two
greens (`shift`, 7 s); both have a halo.

`preview-orb-lamp.gif`: both in the Archive (the darkest room) over 6.5 seconds: the orb's pulse and
the lamp's green drifting. `preview-archive.png`: one moment, in the game. Placed in a throwaway copy of
the recorded world; on the real map Tally places them.
