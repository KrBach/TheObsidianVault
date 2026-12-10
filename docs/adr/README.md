# Architecture decisions

One file per decision: what was decided, why, and what it costs. A decision starts as **Proposed**,
and OWNER makes it **Accepted** or **Rejected**. A later ADR can replace it (**Superseded by NNNN**).
A research report behind a decision sits next to it as `NNNN-research-….md`.

| ADR | Decision | Status |
| --- | --- | --- |
| [0001](0001-parser-interpretation-layer.md) | The parser's interpretation layer: a cascade of rules, tables and a model behind one interface | Proposed |
| [0002](0002-portable-game-systems.md) | Game systems meant for a future game are portable Godot modules, with game logic in Godot, not in the server | Proposed |

## Already decided, not yet written up

Decisions OWNER has made (dates from the build log and the plan). Each could become a short ADR
recording the decision and its reasons, marked Accepted with its original date.

| Date | Decision | Where it is recorded now |
| --- | --- | --- |
| 2 Dec | Godot is the only client; the browser client was removed (tag `browser-client-final` keeps it) | godot-plan.md |
| 2 Dec | No guest login in Godot; a character creator comes later | godot-plan.md step 6 |
| 8 Dec | Every PR runs the Python and Godot checks on GitHub Actions; main is protected | CONTRIBUTING.md, .github/ |
| 8 Dec | Fixed, premade characters in one animation format: frames, not rigs or paperdolls | build log |
| 8 Dec | Tally approves anything made for Tally or Vellum before it is built | build log only |
| 8 Dec | Art rules: strong contrast at game size; no floor under furniture | tile-spec.md |
| 9 Dec | Main character skins: one main colour, with secondary and accent derived from it | build log |
| 9 Dec | Body timings (blinks, breaths, fidgets) never keep exact time | build log |
| 9 Dec | All furniture comes in four facings (not built yet) | Tally's bug list, item 9 |
| 9 Dec | Characters in a conversation are held in place until it closes; either side can close it | godot-plan.md, #185 |
| 9 Dec | The full game: scripted inhabitants, not agents; reputation global (factional) and personal (a ledger) | godot-plan.md "Reputation test bench" |
| 10 Dec | A door post whose door side faces away has its own picture instead of a mirror | tile-spec.md "Hidden-side jambs" |
