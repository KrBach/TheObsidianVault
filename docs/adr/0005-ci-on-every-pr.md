# ADR 0005: Every pull request runs CI; main is protected

- **Status:** Accepted (8 Dec 2026, OWNER). Written up 10 Dec 2026.
- **Also recorded in:** CONTRIBUTING.md, .github/

## Context

Tests ran only locally, which cost time and tokens, and on 8 Dec a merge that kept both sides of a conflict dropped shared lines and broke main. CI on the combined code would have caught it.

## Decision

GitHub Actions runs two checks on every pull request and push to main (#149): `python` (unit tests, the API contract, the personal-data guard, the map check) and `godot` (headless unit tests and a smoke run). Main is protected: both checks must pass and the branch must be up to date.

## Consequences

- Locally, run the tests near a change; CI runs the rest.
- The speed bench and scenario pictures are not in CI (they need a window and a quiet machine); run `scripts/godot_check.py` locally when drawing changes.
- Each PR's history is its own file, `docs/godot-history/entries/<pr>.json`, so history never conflicts.
