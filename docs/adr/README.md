# Architecture decisions

One file per decision: what was decided, why, and what it costs. A decision starts as **Proposed**,
and OWNER makes it **Accepted** or **Rejected**. A later ADR can replace it (**Superseded by NNNN**).
A research report behind a decision sits next to it as `NNNN-research-….md`.

| ADR | Date | Decision | Status |
| --- | --- | --- | --- |
| [0001](0001-parser-interpretation-layer.md) | 10 Dec | The parser's interpretation layer: a cascade of rules, tables and a model behind one interface | Accepted |
| [0002](0002-portable-game-systems.md) | 10 Dec | Game systems meant for a future game are portable Godot modules | Accepted |
| [0003](0003-godot-only-client.md) | 2 Dec | Godot is the only client | Accepted |
| [0004](0004-no-guests.md) | 2 Dec | No guest login; a character creator later | Accepted |
| [0005](0005-ci-on-every-pr.md) | 8 Dec | Every pull request runs CI; main is protected | Accepted |
| [0006](0006-fixed-characters.md) | 8 Dec | Fixed characters, drawn as frames | Accepted |
| [0007](0007-tally-approves-own-art.md) | 8 Dec | Tally approves their own art and Vellum's | Accepted |
| [0008](0008-art-rules.md) | 8 Dec | Art rules: contrast at game size, no floor under furniture | Accepted |
| [0009](0009-character-skins.md) | 9 Dec | Main character skins: one colour picker | Accepted |
| [0010](0010-vary-body-timings.md) | 9 Dec | Body timings never keep exact time | Accepted |
| [0011](0011-four-facings.md) | 9 Dec | All furniture comes in four facings | Accepted |
| [0012](0012-conversation-lock.md) | 9 Dec | A conversation holds both sides in place | Accepted |
| [0013](0013-scripted-inhabitants.md) | 9 Dec | The full game: scripted inhabitants and reputation | Accepted |
| [0014](0014-hidden-side-jambs.md) | 10 Dec | Hidden-side door posts have their own picture | Accepted |

0003-0014 record decisions made before this folder existed, with their original dates.
