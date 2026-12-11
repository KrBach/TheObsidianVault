# ADR 0006: Fixed characters, drawn as frames

- **Status:** Accepted (8 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** tile-spec.md, the scale room

## Context

Paperdolls (outfit layers) multiply every animation frame by every layer. Runtime rigs rotate parts and break the pixel look.

## Decision

Characters are fixed: each is drawn whole, with no outfit layers. Animations are frame sheets, not rigs; skeleton tools may be used offline to make frames. Every character follows one format: the same canvas and anchor, the same animation set and frame counts, so a new character is just a new set of files. The character creator offers premade characters to pick from.

## Consequences

- About 220 frames per character (two drawn facings, mirrored).
- Extra size comes from the art, never from a non-integer zoom (1.1x shimmers); zoom stays 1x, perhaps 1.5x.
- Everything is drawn to one scale guide (`godot/ui/scale_guide.json`, the scale room).
