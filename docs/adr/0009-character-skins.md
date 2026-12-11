# ADR 0009: Main character skins: one colour picker

- **Status:** Accepted (9 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** this ADR

## Context

Players should be able to make their character their own without multiplying the art (ADR 0006).

## Decision

Only the main character takes a skin; Tally and Vellum keep their approved looks. The player picks one main colour; secondary and accent colours are derived from it by colour theory. Material zones (bone, metal, stone, leather, skin, hair) never change. Each character has a palette file marking its zones by exact source colours, and a shader recolours every frame, keeping the shading, with a quiet clamp to keep contrast. The portrait is tinted the same way. Summoned rides follow the colour (materials stay). The preview shows front and back and the animation list.

## Consequences

- One recolour shader, and one palette file per character.
- Not built yet.
