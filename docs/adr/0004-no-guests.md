# ADR 0004: No guest login; a character creator later

- **Status:** Accepted (2 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** godot-plan.md step 6

## Context

The browser client had a login door, a guest password, a guest Tally and guest branches in the server. The server only listens on localhost, so a guest was just someone at OWNER's computer, and a tester runs their own copy as owner.

## Decision

Guests are dropped (option A): no login and no guests in Godot, and the guest code left the server (#124). Letting other people try the game locally comes later through a character creator and local profiles (godot-plan.md step 6).

## Consequences

- One owner per server; there is no access control to maintain.
- Testers install their own copy (FOR_LLMS.md).
- When the character creator is planned, it replaces the guest idea.
