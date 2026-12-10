# ADR 0012: A conversation holds both sides in place

- **Status:** Accepted (9 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** godot-plan.md, #185

## Context

Tally walked off mid-conversation, and the owner could walk away from a reply.

## Decision

Characters in a conversation are held in place until it closes (#185), and either side can close it: the owner by the talk box's close, Tally through the server's close event.

## Consequences

- The lock lives in Godot (`main.gd`, `tally_mind.gd`, `residents.gd`); ADR 0002 counts it partly portable.
- Walls cut away around everyone on the floor (#189), so a talk beside a wall needs no finagling.
