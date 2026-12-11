# ADR 0003: Godot is the only client

- **Status:** Accepted (2 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** godot-plan.md

## Context

The vault began as a browser client (web/js) beside a Godot port. Keeping both in step doubled every feature, and by 1 Dec the Godot client did everything the browser did.

## Decision

Godot is the only client. OWNER stopped browser work on 1 Dec and had it deleted on 2 Dec (#123 removed web/js, index.html and style.css; web/ became art/). The tag `browser-client-final` keeps the last commit with the browser client, for reference only.

## Consequences

- New features go in `godot/` and the server only.
- Art paths are `art/assets`, `art/portraits`, `art/sprites`, `art/fonts`.
- `python3 -m obsidian_vault` without `--client` only says to start Godot.
- Old browser code may be read from the tag (for example the small-life port) but is never revived.
