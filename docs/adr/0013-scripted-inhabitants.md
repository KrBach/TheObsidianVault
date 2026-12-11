# ADR 0013: The full game: scripted inhabitants and reputation

- **Status:** Accepted (9 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** godot-plan.md "Reputation test bench"

## Context

The vault is a tech demo. In a fuller game, an LLM agent per inhabitant would cost too much to run.

## Decision

In the full game the living things are scripted, not agents, and a rich word parser carries the life (ADR 0001). Reputation has two layers: personal (the history with each inhabitant: talks, tasks, trade) and global, which is factional (each inhabitant speaks for a group). It has several axes: lawful-chaotic, beneficent-maleficent, and a nature / industry / magic triangle. It reads as an adjective and a noun, varied per speaker, or as hearsay.

## Consequences

- The ghost of the vault is the test bench (godot-plan.md "Reputation test bench").
- Reputation is built as a portable module (ADR 0002).
- A new game would most likely be its own repository.
