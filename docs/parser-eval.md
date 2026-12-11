# The ghost's parser, measured

ADR 0001's first measurement: how well each tier understands the player. Every number here comes
from `godot/tools/eval_parser.gd` on two phrase sets in `godot/content/ghost/`:

- `golden.json` (321 rows): the working set. Tables and prompts may be tuned on its misses.
- `golden-holdout.json` (104 rows): written before any tuning and never used for it. This is the
  honest number.

Each row has a phrase, its kind (plain, paraphrase, typo, negation, quantity, wrapped, injection,
nonsense...), the pockets' contents if it matters, and the frame fields it should produce. The frame
is the same for every tier (`bench.understand()`): route (command, talk or none), act (a verb or an
intent), object, object2, item, quantity, negated, manner, topic, status, confidence.

- **right**: every expected field matches.
- **false accept**: status ok, but the route, act or object is wrong. This is the dangerous kind: the
  game would act on a misreading.
- **abstained**: asked back or didn't understand where an answer was expected. This is the safe kind
  of miss.

Run it:

    Godot --headless --path godot -s res://tools/eval_parser.gd -- [--golden res://content/ghost/golden-holdout.json] [--tier rules|model|cascade] [--out report.json]

`tests/test_parser_golden.gd` keeps the rules tier above a floor in CI.

## Results

| When | Tier | Set | Right | False accepts | Abstained | p50 / p95 |
|---|---|---|---|---|---|---|
| 11 Dec, #202 | rules (step 11 tables) | golden | 248/321 (77.3%) | 21 | 47 | 0.8 / 3.5 ms |
| 11 Dec, #202 | rules (step 11 tables) | holdout | 59/104 (56.7%) | 8 | 33 | 1.3 / 6.7 ms |

The rules are exact on what the tables cover: amounts, second objects, manner, split verbs, typos,
forms and "cannot" are all at 100%. They miss on wording the tables don't hold ("well met", "you build
well", "give the crate a shove"), and on the holdout they miss on almost half of the plain talk.
