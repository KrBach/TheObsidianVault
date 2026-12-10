# ADR 0014: Hidden-side door posts have their own picture

- **Status:** Accepted (10 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** tile-spec.md "Hidden-side jambs"

## Context

A door post whose door side faces away from the camera was drawn by mirroring the visible post, which put the post in the wrong place. Generators could not place it either.

## Decision

A post facing away uses its own `_back` picture (`wall_right_door_back.png`, `wall_left_door_back.png`), never a mirror (#188). The east post was drawn by hand; the south post is its mirror on north-south runs. Only the dressed-stone set has them; other wall sets fall back to the old mirroring.

## Consequences

- Each new wall set needs its own hidden-side posts, drawn by hand for now.
- The recipe, the learnings and the plan for other sets are in tile-spec.md "Hidden-side jambs".
