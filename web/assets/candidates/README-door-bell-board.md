# Door, bell and notice board candidates (2026-12-01)

The second sprite test (Tally's order: after the fireplace, the door, the bell and the notice board,
one try each before any batch). Nothing is installed: Kristian decides. 15 PixelLab generations.

`contact-door-bell-board.png`, left to right:

- `bell/try1.png`: the bell is tiny and off-centre. Not usable.
- `bell/try2.png` (64 × 44): a brass bell on a small wooden gallows stand, on a slab. **Usable.**
- `notice_board/try1.png`: the right shape, but the cork came out glowing orange (the first palette
  had no cork brown).
- `notice_board/try2.png` (64 × 76): framed board on two posts, cream papers, a stone footing; it
  faces lower right, as the board in the Entrance Hall must (its wall is to the west). **Usable.**
- `door/try1.png`: `create_image_pixflux` made a thick noisy slab, not a flat threshold. Not usable.

The bell and board retries used a second palette: the floor's stones, wood, cork (#6a4420…),
parchment (#a89a78 to #efe4c6) and brass (#6a4a14 to #f0d890).

## The flat pieces (`create_tiles_pro`, one sheet of 16, 10 generations)

The door is a flat 64 × 32 piece (tile-spec.md), so it came from `create_tiles_pro` as pixellab.md
says. The sheet has 16 cells either way, so it holds four of each flat piece the map uses:
`door/door_1..4.png` (planks with iron bands), `mat/mat_1..4.png`, `papers/papers_1..4.png`,
`compass_rose/compass_rose_1..4.png`. 64 × 64 with the diamond in rows 16 to 47, as tiles_pro sends
them (fine for floors, tile-spec.md). See `contact-flat.png`.

`preview-entrance-hall.png`: bell/try2, notice_board/try2, mat_2 and door_2 dropped into a
throwaway copy of the game (the talk box hides the front door).

Costs: bell 2, board 2, door 1 (pixflux), the flat sheet 10.
