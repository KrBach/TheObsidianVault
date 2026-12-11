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
| 11 Dec, #203 | cascade, Qwen3-0.6B | golden | 256/321 (79.8%) | 38 | 19 | 4 / 554 ms |
| 11 Dec, #203 | cascade, Qwen3-0.6B | holdout | 73/104 (70.2%) | 12 | 14 | 509 / 599 ms |
| 11 Dec, #203 | cascade, Qwen3-1.7B | golden | 282/321 (87.9%) | 19 | 15 | 4 / 1654 ms |
| 11 Dec, #203 | cascade, Qwen3-1.7B | holdout | 76/104 (73.1%) | 11 | 12 | 855 / 1040 ms |
| 11 Dec, #203 | cascade, Qwen3-4B | golden | 292/321 (91.0%) | 12 | 14 | 2 / 3043 ms |
| 11 Dec, #203 | cascade, **Qwen3-4B** | **holdout** | **94/104 (90.4%)** | **4** | 3 | 2174 / 3039 ms |
| 11 Dec, #204 | cascade, **Qwen3-4B**, prompt v2 | **holdout** | **98/104 (94.2%)** | **3** | 1 | 1813 / 3361 ms |
| 11 Dec, #204 | cascade, Qwen3-4B, prompt v2 | golden | 303/321 (94.4%) | 13 | 2 | 3 / 2995 ms |
| 11 Dec, #204 | the same, consequential guesses checked first | holdout | 98/104 read right; 18 checked | **2** | 2 | 2191 / 3094 ms |
| 11 Dec, #205 | rules, tables widened from golden misses | golden | 304/321 (94.7%) | 6 | 7 | 1.2 / 4.1 ms |
| 11 Dec, #205 | rules, tables widened from golden misses | holdout | 60/104 (57.7%) | 7 | 33 | 1.4 / 5.7 ms |
| 11 Dec, #205 | cascade, Qwen3-4B, wider tables | golden | 311/321 (96.9%) | 6 | 0 | 2 / 3090 ms |
| 11 Dec, #205 | cascade, Qwen3-4B, wider tables | holdout | 96/104 (92.3%) | 5 | 1 | 1921 / 2607 ms |
| 11 Dec, #206 | cascade, Qwen3-1.7B, wider tables | holdout | 79/104 (76.0%) | 13 | 9 | 834 / 909 ms |
| 11 Dec, #206 | the same, 6 similar examples picked per line | holdout | 81/104 (77.9%) | 14 | 8 | 1184 / 2159 ms |
| 11 Dec, #206 | cascade, Qwen3-4B, 6 similar examples | holdout | 98/104 (94.2%) | 3 | 0 | 2470 / 4694 ms |
| 11 Dec, #209 | cascade, Qwen3-1.7B distilled from 4B (MLX LoRA, no examples) | holdout | 77/104 (74.0%) | 20 | 2 | 649 / 856 ms |
| 11 Dec, #207 | cascade, Qwen3-4B, one frame per route | holdout | 95/104 (91.3%) | 6 | 1 | **1216 / 1671 ms** |
| 11 Dec, #207 | cascade, Qwen3-4B, one frame per route | golden | 310/321 (96.6%) | 7 | 0 | 2 / 2163 ms |
| 11 Dec, #207 | cascade, Qwen3-1.7B, one frame per route | holdout | 79/104 (76.0%) | 15 | 5 | 854 / 1147 ms |
| 11 Dec, #203 | model alone, Qwen3-0.6B | holdout | 46/104 (44.2%) | 17 | 35 | 519 / 552 ms |
| 11 Dec, #203 | model alone, Qwen3-1.7B | holdout | 69/104 (66.3%) | 10 | 19 | 1465 / 1914 ms |
| 11 Dec, #203 | model alone, Qwen3-4B | holdout | 92/104 (88.5%) | 4 | 6 | 2225 / 3049 ms |
| 11 Dec, #203 | model alone, Qwen3-1.7B | golden | 220/321 (68.5%) | 27 | 54 | 1214 / 1478 ms |

All on an Apple M2 with 24 GB, llama.cpp 1.1.1 (Metal), Q4_K_M weights, temperature 0, one request at a
time; latency is the whole line through the cascade, so rows the rules answer alone take about a
millisecond. Model sizes on disk: 0.6B 384 MB, 1.7B about 1.1 GB, 4B 2.3 GB.

### What the numbers say

- **The cascade beats either tier alone,** and by most for small models. 1.7B alone is worse than the
  rules on the golden set (68.5% against 77.3%): it loses the details the rules get exactly (manner,
  second objects, amounts) and makes up objects. 4B alone is nearly as good as the cascade (88.5%
  against 90.4% on the holdout) but waits 2-3 s on every line; the cascade answers 45% of the holdout
  in about a millisecond.
- **Size matters more than tuning.** 0.6B doubles the false accepts. 1.7B adds 16 points on the
  holdout but 3 false accepts too. 4B adds 34 points and *removes* half the false accepts, because it
  also catches lines the rules got wrong but weren't sure of.
- **Tuning on the golden set didn't carry to the holdout.** The first, untuned 1.7B cascade scored
  75.0% on the holdout (with 12 false accepts); after tuning on the golden set's misses it scored 73.1%
  there while the golden set went from 85.4% to 87.9%. The holdout is what to believe. (I looked at
  the holdout's misses once, after the first run; nothing was tuned on them.)
- **Latency.** Only lines the rules aren't sure of wait for the model: 35% of the golden set and 55%
  of the holdout. A 1.7B answer takes about 1 s here, a 4B answer about 2-3 s. In the game the ghost
  thinks on a thread, so nothing freezes; the talk box says the ghost is thinking.

### Prompt v2 and determinism (#204)

- **Two identical runs once disagreed** (90.4% and 78.8%). No request failed outright, but what the
  player carries sat in the system prompt, so the cached prefix broke whenever the pockets changed.
  Everything after that point (all the worked examples) had to be recomputed, and a cold 4B prompt
  takes long enough to hit the timeout. The tier then stepped aside for 15 s, and those lines got the
  rules' answer.
- **Prompt v2** keeps the long prefix fixed and sends what changes last, as JSON: `{"carrying": "4
  bricks", "line": "…"}`. The line is now plainly a string of data. The timeout is 15 s, and every
  report counts failed requests: none in any v2 run. Runs with the cache are identical from one to the
  next.
- **The result:** 4B on the holdout went from 90.4% to 94.2%, with 3 false accepts.
- **Checking consequential guesses first** ("Do you mean to threaten him?") brings false accepts to 2,
  at the cost of a question on 18 of 104 lines.

### Wider tables (#205): faster on known wording, no smarter

About 60 phrases were added to the tables, all taken from the golden set's misses (douse, rifle
through, well met, I'll pass, sounds good…). On the golden set the rules alone went from 77.3% to
94.7%, and the cascade asked the model about 90 lines instead of 120. On the holdout the rules moved
from 56.7% to 57.7%, and the 4B cascade from 94.2% to 92.3%. That drop is two lines whose model
answers shifted because the prompt lists the verb phrases; it's within the noise.

So hand-widened tables don't generalise. Their value is speed on wording that has been seen. The
loop that pays: the model log (`user://ghost-model-log.jsonl`) shows what players actually type, the
common lines go into the tables, and the model handles the long tail.

### Examples picked per line (#206): no real gain

A bank of 66 example lines (`content/ghost/examples.json`, none in either golden set). With each line,
the six most similar go to the model, after the fixed examples so the cached prefix holds. On the
holdout it gained two lines for both 1.7B and 4B, within the noise, for 0.4-0.5 s more per answer.
It's off by default (`ModelTier.dynamic_k`, `--examples k` in the evaluation).

So prompting doesn't lift 1.7B to 4B. The paths left for a smaller shipped model are distillation
(fine-tune 1.7B on 4B's logged answers) or accepting 4B's 2.3 GB and about 2 s.

### One frame per route (#207): a third faster

The model writes only what its route needs: a talk line has no objects or manner, and "none" is two
fields. Route comes first, then act. (Godot's JSON.stringify sorts keys by default, so before this the
model wrote `act` before `route`, alphabetically.) With 4B the wait fell from 1.9 to 1.2 s at the
median and from 2.6 to 1.7 s at p95, with accuracy within the noise (one line). It's the default now.

### Distillation, first try (#209): not yet

The 4B wrote 476 player lines for the cellar (none from the golden sets) and read each one; a LoRA on
Qwen3-1.7B (MLX, 4-bit, 200 steps at batch 2, about 50 minutes on the M2) learned those readings
without worked examples in its prompt. Validation loss fell from 3.9 to 0.06, so it learned the
teacher's lines, but on the holdout it scored 74.0% with 20 false accepts, against 76.0% and 15 for the
prompted 1.7B. It's faster (0.65 s at the median), because its prompt is shorter.

Why it didn't carry over:
- **The lines were wrong.** The generated lines are long and wordy; the holdout's misses are short
  talk ("I'm in", "no chance", "absolutely", "have you heard of me"), which the student folds into
  greet or ask_about. Training lines should look like what players type: the game's model log
  (`user://ghost-model-log.jsonl`) is the right source once people play.
- **No grammar.** `mlx_lm server` ignores the JSON schema, so the student could name topics that don't
  exist ("fruits", "poem"). `check()` now drops topics, items and manners not in play (it had relied
  on the grammar). To keep the grammar, fuse the adapter and serve it through llama.cpp.

Tools: `scripts/ghost/distill.sh lines | label | train | serve` and `godot/tools/distill_data.gd`;
`eval_parser.gd --no-examples` measures a trained model. Data and weights stay in
`~/Library/Caches/ghost-models/distill`.

### Speed on this M2 (llama-bench, Metal, Q4_K_M)

| Model | Reads a prompt | Writes | Cold 1,500-token prompt | A 45-token answer |
| --- | --- | --- | --- | --- |
| Qwen3-0.6B | 1,911 tokens/s | 148 tokens/s | 0.8 s | 0.3 s |
| Qwen3-1.7B | 769 tokens/s | 67 tokens/s | 2.0 s | 0.7 s |
| Qwen3-4B | 304 tokens/s | 33 tokens/s | 4.9 s | 1.4 s |

With the prefix cached, an answer costs about the writing time plus a fraction of a second. Writing
dominates, so fewer output tokens would be the next speed lever (a shorter frame for talk lines).

### What the tuning changed (all from golden-set misses)

- Rules confidence falls by 0.7 for every meaningful word the reading leaves unexplained, and the
  model is asked under 0.75. "I'll knock your wall down" read as "I will" (accept) is no longer sure.
- The model may not bring in an object the line doesn't name (a bare "climb" is no longer "climb the
  column").
- When the model agrees with the rules, the rules' frame stands: it has the details.
- The prompt says opinions about a thing are talk, threats are talk, and how status differs from
  asking for work.

### Not measured yet

- Low-end machines (ADR 0001 measurement 2): a base M1 and an older Windows laptop.
- Haiku through the Python server, for the hosted comparison.
- A real confidence for model answers. llama-server's log-probabilities are taken before the grammar,
  so the probabilities of the forced tokens say nothing; a usable number needs extra calls (scoring
  each candidate) or self-consistency.

### The rules alone

The rules are exact on what the tables cover: amounts, second objects, manner, split verbs, typos,
forms and "cannot" are all at 100%. They miss on wording the tables don't hold ("well met", "you build
well", "give the crate a shove"), and on the holdout they miss on almost half of the plain talk.
