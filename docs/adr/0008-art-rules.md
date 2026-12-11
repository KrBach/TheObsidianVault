# ADR 0008: Art rules: contrast at game size, no floor under furniture

- **Status:** Accepted (8 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** tile-spec.md

## Context

The first mage sprites (charcoal robe, thin purple trim) almost vanished on the dark oak floor; a lighter robe with wide bands read clearly. Separately, furniture generated with a painted floor square showed a second floor on top of the real one.

## Decision

Sprites need clear contrast at game size: mid-tone main colours rather than near-black, wide bright accent bands, light glints on small features. New art is checked in the game at real size on a dark floor, with small features judged at 2x. A furniture picture holds the piece and nothing else: no floor square, slab or baked-in floor shadow.

## Consequences

- Every art prompt asks for contrast.
- `tests/test_art_floor.py` checks for painted floor under furniture; a piece whose base is its own (a stone foot, a crate's bottom boards) is listed there.
- Hand-edited sprites must be fully solid (no half-transparent pixels).
