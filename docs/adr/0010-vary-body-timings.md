# ADR 0010: Body timings never keep exact time

- **Status:** Accepted (9 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** tile-spec.md

## Context

Blinks, breaths and idle tics that play at a fixed rhythm look mechanical.

## Decision

Every biological function or tic (blinks, breathing, fidgets, idle faces) varies in timing. Live UI uses `vary()` (0.8x-1.2x, or a range). World animations must stay repeatable for the scenario pictures, so they vary from the clock and a hash: `fidgets.gd` scales each play 0.85x-1.15x by the window hash.

## Consequences

- Any new body animation gets variation by default.
- Scenario pictures stay deterministic.
