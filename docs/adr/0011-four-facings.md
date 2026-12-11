# ADR 0011: All furniture comes in four facings

- **Status:** Accepted (9 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** Tally's bug list, item 9

## Context

Furniture so far has one facing, so a desk or chair can't be turned to suit a room, and a scribe's desk can face away from its chair.

## Decision

All furniture is drawn in four facings. Tally can place furniture with a facing.

## Consequences

- New furniture art needs four pictures (two drawn, two mirrored where the piece allows).
- The game support is not built yet: a facing in the map data, `place_furniture` taking a facing, and art lookup by facing.
