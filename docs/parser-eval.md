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

### Bake-off and scale test (#210): Qwen3.5-4B

Kristian's question: does a small model still read lines right when the world is much bigger, with more
factions, more morality axes and more things, and what does that cost? `scripts/ghost/make_scale_world.py`
builds four levels (`content/ghost/scale-world.json`). Level 1 is the cellar. Level 4 has 79 things,
39 verbs, 35 talk acts, 96 topics and 22 items, and 10 morality axes the model scores on every line.
The 104 holdout lines stay the same, and no added name collides with the cellar's words, so the right
answers stay right. What's measured is how well each model still picks the right one among more choices.
Measured on this MacBook Air (M2, 24 GB), cascade, one model server at a time, `-c 8192`.

Right / confident misreadings / median wait, from level 1 to level 4:

| Model (Q4_K_M) | File | L1 | L2 | L3 | L4 |
|---|---|---|---|---|---|
| **Qwen3.5-4B** | 2.74 GB | **95.2% / 2 / 1.6 s** | 95.2% / 2 / 2.7 s | 95.2% / 2 / 3.5 s | **93.3% / 4 / 4.7 s** |
| Qwen3-4B (default before) | 2.50 GB | 91.3% / 6 / 1.6 s* | 90.4% / 6 / –* | 90.4% / 5 / 3.6 s | 87.5% / 8 / 5.0 s |
| Gemma-4-E4B | 4.98 GB | 93.3% / 3 / 2.0 s | 81.7% / 4 / 3.0 s | 88.5% / 3 / 3.8 s | 63.5% / 6 / 6.5 s |
| Gemma-4-E2B | 3.11 GB | 88.5% / 5 / 1.0 s | 85.6% / 9 / 1.6 s | 84.6% / 8 / 2.2 s | 65.4% / 5 / 3.2 s |
| Qwen3.5-2B | 1.28 GB | 83.7% / 8 / 1.0 s | 80.8% / 13 / 1.2 s | 79.8% / 16 / 1.6 s | 78.8% / 14 / 2.1 s |
| Qwen3-1.7B | 1.11 GB | 76.0% / 15 / 0.7 s | 76.0% / 18 / 1.4 s | 76.0% / 17 / 1.7 s | 75.0% / 18 / 2.4 s |
| Qwen3-1.7B distilled (LoRA 1e-4) | 0.9 GB + 20 MB | 70.2% / 24 / 0.7 s | 74.0% / 20 | 79.8% / 16 | 76.9% / 16 / 0.9 s** |

\* Qwen3-4B's L1 and L2 waits were measured while a training run shared the GPU; a clean L1 rerun gave
1.6 s. \** The distilled model runs on mlx_lm, which ignores the schema, so it never wrote the axes: its
waits aren't comparable. All four candidates are Apache-2.0. Memory: the server's own footprint went
from about 1 GB (L1) to 2 GB (L4) for the 4B models, on top of the model file, which is memory-mapped.

What it says:
- **Accuracy holds as the world grows; the wait grows instead.** The 4B models lose 2-4 points from L1
  to L4. The waits roughly triple, from the longer world description in the prompt.
- **Qwen3.5-4B is best at every level**, with the fewest confident misreadings (2-4). It costs the same
  wait as Qwen3-4B and 0.24 GB more on disk. It's the default now (`model.sh start`).
- **Gemma-4 collapses at L4.** Both sizes leave 28 lines unplaced. The cause isn't diagnosed: no prompt
  was truncated, and the answers were dropped.
- **The small models don't catch up.** Qwen3.5-2B is the best of them and keeps 14-16 confident
  misreadings at scale. Distillation (v2 on 1,163 lines, at 1e-5 and at 1e-4) didn't beat prompting.
- **Ready-made pruned models:** there's no pruned Qwen3-4B. NVIDIA's Minitron 4B is a pruned Llama base
  model, not instruction-tuned. Gemma-4-E2B, a nested sub-model of E4B, is the closest "already pruned"
  option, and it collapses at scale. Pruning the 4B ourselves wasn't tried: a smaller-but-same-family
  model (Qwen3.5-2B) already shows what losing that capacity costs.

What didn't cut the wait at L4 (Qwen3.5-4B):
- Scoring the axes in a second, short call, only for social or moral acts (`--stance-pass 1`): 4.8 s.
- Narrowing the grammar to the things and topics the line names (`--narrow 1`): 4.6 s.
- Narrowing the prompt as well kept the accuracy, but loses the cached prefix: p95 10 s at L1.

The wait is the answer being written over a long prompt. The next lever is a prompt that stays
short as the world grows: a fixed core that is cached, plus only the parts of the world near the line.

### Bigger worlds, more models, and what drives the wait (#211)

Kristian: "If we can manage something very complex, optimizing later will be easier." Two more levels:
- **Level 5:** 199 things, 146 topics (60 of them factions), 15 axes.
- **Level 6:** 409 things, 286 topics (200 factions, each allied with one, rival of another and seen at a
  place, all listed in the prompt), about 60 talk acts, 20 axes. Its prompt is about 13,000 tokens.

Every model on this MacBook Air M2, servers at `-c 32768`. Right / confident misreadings / median wait:

| Model (Q4_K_M) | Licence | File | L1 | L4 | L6 |
|---|---|---|---|---|---|
| **Qwen3.5-4B** | Apache-2.0 | 2.74 GB | **95.2% / 2 / 1.6 s** | **93.3% / 4 / 4.6 s** | **91.3% / 7 / 8.5 s** |
| Qwen3.5-4B, short prompt | | | 95.2% / 3 / 1.3 s | 92.3% / 6 / 5.0 s | 93.3% / 5 / 7.1 s |
| Qwen3.5-4B, sparse stance (reworded) | | | – | 93.3% / 4 / 1.9 s | 91.3% / 8 / 2.3 s |
| Qwen3.5-9B | Apache-2.0 | 5.68 GB | 96.2% / 3 / 2.9 s | 91.3% / 5 / 7.9 s | 90.4% / 8 / 13.9 s |
| Gemma-4-E4B | Apache-2.0 | 4.98 GB | 93.3% / 3 / 2.0 s | 93.3% / 3 / 6.9 s* | – |
| Ministral-3-8B | Apache-2.0 | 5.20 GB | 93.3% / 3 / 4.7 s | 88.5% / 6 / 13.4 s | can't read the prompt within 3 min |
| Qwen3-4B | Apache-2.0 | 2.50 GB | 91.3% / 6 / 1.6 s | 87.5% / 8 / 5.0 s | 86.5% / 10 / 14.0 s |
| SmolLM3-3B | Apache-2.0 | 1.92 GB | 89.4% / 6 / 1.1 s | 85.6% / 9 / 4.4 s | 83.7% / 11 / 9.5 s |
| Ministral-3-3B | Apache-2.0 | 2.15 GB | 88.5% / 5 / 2.8 s | 84.6% / 13 / 6.6 s | 84.6% / 13 / 17.6 s |
| Gemma-4-E2B | Apache-2.0 | 3.11 GB | 88.5% / 5 / 1.0 s | 83.7% / 8* | – |
| Qwen3.5-2B | Apache-2.0 | 1.28 GB | 83.7% / 8 / 1.0 s | 78.8% / 14 / 2.1 s | – |
| Granite-4.0-Micro | Apache-2.0 | 2.10 GB | 82.7% / 7 / 1.4 s | 76.0% / 15 / 3.9 s | 80.8% / 11 / 9.8 s |
| Phi-4-mini | MIT | 2.49 GB | 77.9% / 13 / 0.8 s | 74.0% / 16 | 76.9% / 17 |

Qwen3.5-4B at L5: 94.2% / 4 / 4.7 s. Qwen3-4B at L5: 86.5% / 9 / 8.0 s.

\* After the token-cap fix (below). The wait for E2B was measured while another run shared the GPU.

Skipped:
- LFM2.5-2.6B: licence free only below a revenue cap.
- Llama 3.x: community licence with use-policy terms.
- StableLM Zephyr: non-commercial.
- DeepSeek-R1 distills: reasoning output works against fast constrained answers.
- Gemma 3 and Mistral 7B: superseded by Gemma 4 and Ministral 3.
- TinyLlama: too weak.
- "LightLLM" is a serving framework, not a model.

What it says:
- **Qwen3.5-4B holds up to the biggest world:** 91-93% with 4-7 confident misreadings from 199 to
  409 things. Nothing tested beats it at scale. The 9B and the 8B cost twice the wait and the size for no
  gain; the 8B can't even take in the level 6 prompt in time.
- **The earlier "collapse at level 4" was a bug in the model tier,** not the models. Answers were capped at
  120 tokens, which a score for every one of 10-20 axes overruns; cut-off answers were dropped. The cap
  now grows with the axes. Gemma-4-E4B is as good as Qwen3.5-4B at level 4 once fixed, but slower and
  1.8x the size.
- **The wait comes from writing the axes,** not from the prompt. The short prompt (a cached core plus
  only the things and topics the line names, `--short 1`) keeps the accuracy but hardly changes the wait.
  Writing only the axes a line touches (`--sparse 1`) cuts the wait at level 6 from 8.5 s to 2.3 s, and at
  level 4 from 4.6 s to 2.0 s, at the same accuracy for the reading. But compared line by line with the
  full scores, the first wording ("usually none") wrote almost nothing: it missed 55 of the 59 non-zero
  axis scores. 

A second wording (threats, insults, help and the like touch axes) at level 4:

| Stance mode, Qwen3.5-4B, L4 | Reading | Wait | Axis scores matched (against the full scores) | Moral lines with at least one axis right | Extra axes |
|---|---|---|---|---|---|
| Every axis scored (dense) | 93.3% / 4 | 4.7 s | reference: 59 non-zero on 41 lines | 19 of 19 | - |
| Sparse, "usually none" | 93.3% / 4 | 2.0 s | 4 of 59 (7%) | - | 0 |
| Sparse, reworded | 93.3% / 4 | 1.9 s | 16 of 59 (27%) | 13 of 19 (68%) | 11 |
| No axes in the reading; a second call scores all axes for talk, attack, throw, take and give (`--stance-pass 1`) | 93.3% / 4 | 3.5 s | 34 of 59 (58%) | 13 of 19 (68%) | 42 |

The full scores aren't ground truth either: they mark about three axes on a moral line where the sparse
list names one or two. So the trade-off is real but not settled. For the reputation ledgers, a full score
costs about 3 s more per line at level 4 and about 6 s more at level 6. **Gated stance (`--sparse 1 --gate 1`):** the sparse reading first, then the full second call only when
that list names an axis or the act is attack or throw. Against the full scores:

| Level | Wait p50 / p95 | Second calls | Full scores matched | Moral lines left with no stance |
|---|---|---|---|---|
| 4 | 1.5 / 7.2 s | 21 of 104 | 32 of 59 (54%) | 6 of 19 |
| 6 | 2.2 / 11.3 s | 20 of 104 | 35 of 87 (40%) | 8 of 19 |
| 6, every axis | 8.4 / 12.2 s | - | reference | - |
| 6, sparse only | 2.3 s | - | 12 of 87 (14%) | 5 of 19 |

The gate misses greetings, offers and praise ("hiya", "can I be of use?", "solid craftsmanship"),
which the full scores read as kindness or respect. It also misses attacks the reading files under another
verb ("lay into the wall"). It is fast on most lines, but it isn't reliable for reputation. **For
reputation at scale, score every axis** (the most reliable mode, 8.4 s at level 6 on the Air). The
gated mode is a fallback for slow machines: open its gate for every talk act and every forceful verb
(for example, from a verb table in the game), not for the model's own sparse list.

The two-call mode is the middle way measured so far: it scores 60 lines (most of them not moral), so it adds axes the full scores leave at 0 as often as it agrees. A middle way still to test: a
fixed, short set of axes per kind of act (from the game's own design), or the second-call stance run only
for social or moral acts, with the main reading kept sparse. Axis truth labels would be needed to
measure either properly.

### Hard big-world lines, four cascade fixes, and hand-set stance labels (#215)

**How to read these numbers.** Kristian, 12 Dec: "It's ok to be testing a worst case unoptimised
scenario. In game, we wouldn't want to have more than 5s delay, but in game we will have many vectors of
optimisation. When we conclude testing under poor conditions, we can start designing for end state. That
requires me to start setting a morality system down in stone etc." So:
- The in-game budget is **at most 5 s per line**.
- These tests are deliberately worst case and unoptimised, so waits above 5 s here are expected.
- Designing for the end state waits until the morality system is settled.

**Recommendation (12 Dec, MacBook Air M2, Q4_K_M):**

| World | Model | Why | Trade-off |
|---|---|---|---|
| Cellar-sized (under about 100 things) | **Qwen3.5-4B** | 95.2% / 2 confident misreadings, 1.7 s | none worth paying for |
| Big (hundreds of things, many factions) | **Qwen3.5-4B with the specificity rule** | 86.7% / **0** confident misreadings on the hard set, 91.3% / 7 on the holdout, 10 s (every axis scored) | it asks back on items put into near-duplicates (8 lines) |
| Big, if the most lines read matters more than size | Gemma-4-E4B | 91.8% / 3 on the hard set (reads 5 of 8 rare items), 92.3% / 4 on the holdout at level 6, 17 s | 4.98 GB against 2.74 GB, about 1.6x the wait, and it guesses where Qwen asks |

Size and RAM: Qwen3.5-4B is a 2.74 GB file and stays under about 3 GB of memory on the Air; Gemma-4-E4B
is 4.98 GB. Both are Apache-2.0. For stance, run the scoring call after the reading (best measured recall,
reading shown first): see the stance table below.

**What the earlier scale numbers measured.** The level 2-6 rows in #210 and #211 asked only the 104 cellar
holdout lines with the bigger world added to the prompt. They measured whether a model stays accurate
under the **load** of a big prompt, and how long it waits. They never asked it to **read** a name only the big
world has: the cascade would have thrown that reading away (bug 1 below). The conclusions about prompt
load and wait stand; the conclusions about reading big worlds start here.

**`golden-scale.json`** (`scripts/ghost/make_scale_golden.py`, run with `--tier model --scale 6`): 98 lines
only the level 6 world can answer:
- 30 near-duplicates: twenty lanterns, statues or levers that differ by one word;
- 8 rare items, put into a near-duplicate;
- 25 factions found only at level 6;
- 15 questions about faction links;
- 12 pronoun chains ("look at the clay lantern" ... "light it"; the evaluator runs `before` lines first);
- 8 absent things that sound right ("kick the velvet lantern").

**Three bugs in the cascade, found by these lines and fixed:**
1. *Grounding* looked a name up only in the cellar's things, so a big-world object the model named was
   thrown away and the rules' ask-back kept.
2. *When both tiers agreed on the act,* the rules' frame was kept whole. A name only the model knew
   (object or topic) was lost. Now it fills the gap.
3. *Pronouns never reached the model resolved:* it got "light it" and had to guess. It now gets the line
   as the discourse resolves it ("light clay lantern"). This one matters in the game itself, not only at
   scale.

| Model, hard level 6 set (98 lines, `--tier model`) | Right / confident misreadings | Near-dup | Pronoun | Rare item | Factions / links | Wait p50 | File |
|---|---|---|---|---|---|---|---|
| Qwen3.5-4B, fixes 1-3 | 69.4% / 17 | 19/30 | 5/12 | 0/8 | 24/25, 13/15 | 11.0 s | 2.74 GB |
| Qwen3.5-9B, fixes 1-3 | 69.4% / 18 | 19/30 | 3/12 | 0/8 | 24/25, 15/15 | 19.1 s | 5.68 GB |
| Gemma-4-E4B, fixes 1-3 | 88.8% / 6 | 27/30 | 8/12 | 5/8 | 25/25, 15/15 | 16.6 s | 4.98 GB |
| **Qwen3.5-4B + specificity rule** | **86.7% / 0** | 30/30 | 11/12 | 0/8 (all ask back) | 24/25, 13/15 | 10.3 s | 2.74 GB |
| Gemma-4-E4B + specificity rule | 91.8% / 3 | 29/30 | 9/12 | 5/8 | 25/25, 15/15 | 17.0 s | 4.98 GB |

The 9B scores exactly what the 4B scores, with the same pattern: the gap is the Qwen family's habit,
not its size.

**The specificity rule** (fix 4, `most_specific()` in the bench): after grounding, a thing the model named is
replaced by a more specific thing whose whole name is in the line and shares a word with the name
matched ("touch the silver statue": `statue` → `silver_statue`). No model change. It took Qwen's
near-duplicates from 19/30 to 30/30, and its pronoun chains to 11/12, since the before-line now resolves to
the right thing. Holdout unchanged (level 1: 95.2% / 2, as before).

**Rare items (open):** on "put the whetstone in the slate cage" Qwen fills both slots, the plain `cage` as the
object and `slate_cage` as the place. The line ends as an ask-back, not a misreading. A grammar that
leaves `object` empty for item verbs, or a check that drops an object the place already names, may fix it.
Not tried.

What was still wrong before fix 4:
- **Near-duplicates:** both models sometimes name the plain base thing ("touch the silver statue" →
  `statue`): Qwen on 11 lines, Gemma on 3. Fix 4 closes this.

**Hand-set stance labels** (`stance-labels.json`, `scripts/ghost/score_stance.py`). These are strict labels
on the level 4 axes for the 104 holdout lines: 24 moral lines (45 axis scores), 80 neutral lines. They are a
test aid, not game canon. Every saved stance run, Qwen3.5-4B:

| Mode | Axis recall L4 / L6 | Precision L4 / L6 | Moral lines with no stance (of 24) | Neutral lines given one (of 80) |
|---|---|---|---|---|
| Every axis, in the reading | 64% / 62% | 49% / 44% | 8 / 9 | 3 / 4 |
| Stance call after the reading (background) | **69% / 71%** | 38% / 44% | 6 / 7 | 12 / 10 |
| Two-call, talk and forceful acts only | 67% / - | 39% / - | 7 | 8 |
| Gated (sparse first) | 56% / 49% | 41% / 48% | 10 / 13 | 3 / 3 |
| Sparse list | 36% / 18% | 59% / 50% | 10 / 16 | 6 / 5 |

No mode ever got a sign wrong. The extra scores are neighbouring axes in the same direction (an insult
also marked humility -1). Some of the "moral lines with no stance" are lines the reading didn't accept (a
brick thrown when none is carried), so no stance call ran.

**Stance after the reading** fits Kristian's bias best: the best recall, and the player sees the reading
first. On the Air the reading comes back in 1.7 s at level 4 and 2.1 s at level 6. The stance then takes
another 3.9 s and 5.8 s, so reputation settles about 6-8 s after the line. Whether the server overlaps the
stance call with the player's next line wasn't measured (one slot by default; `-np 2` would allow it).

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
