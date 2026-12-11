# ADR 0001: The parser's interpretation layer

- **Status:** Accepted (10 Dec 2026, OWNER). Nothing is built yet; the measurements below come first.
- **Research:** [0001-research-parser-interpretation-layer.md](0001-research-parser-interpretation-layer.md)
  (deep research, 10 Dec 2026: four research tracks covering classic parsers and embeddings, small local
  LLMs, hosted APIs, and prior art with failure modes; sources cited there).
- **Related:** [godot-plan.md](../godot-plan.md) "Everything answers the parser" and "Reputation test
  bench".

## Context

Every thing in the vault should in the end answer a typed sentence ("lick bench", "give the old cat a
scratch behind the ears", "don't touch the candle", "put all the papers on the desk"). The full game
adds reputation on several axes, a global factional one and a personal ledger, so *how* something is
said is worth knowing too.

The design rule, from OWNER (9-10 Dec):
- Inhabitants are scripted, not LLM agents, because agents are expensive.
- A model may only **understand**: it turns text into a typed command.
- Scripts and ledgers **decide**: outcomes and replies are written by hand.

The plan so far was a classic parser with words as data and no model calls. OWNER asked whether a local
lightweight LLM, or a "System 1" decision model such as TypeSafe's Jev, could be the interpretation layer,
and asked for research and an ADR.

What the research found, in short:

- **Nobody has published accuracy numbers** for an LLM parser layer in a shipped game. The closest
  prior art is hobby front-ends for Infocom-style games. They show the failure modes: dropped "and",
  invented verbs, inconsistency between runs, and "too slow" when every line goes to a model.
- **Negation is the main danger in every model family.** Sentence embeddings largely ignore it. Small
  LLMs and Jev are documented as weak on negation and on counting. So negation and quantity need rules
  and dedicated tests, whatever model is used.
- **Cost doesn't decide it.** Every hosted option is under $0.20 per player at about 2,000 commands. What
  decides it is offline play, latency on low-end Windows, and wrong commands executed with confidence.
- **Jev is fast, but not a first choice.** An independent review measured about 76-105 ms of server
  time, but accuracy around mid-price LLMs. Its own makers list negation as a weakness. It is hosted
  only, and the company is a few months out of stealth.
- **Small local LLMs are practical** with grammar-constrained output (llama.cpp): 1-2B models, about
  1-1.3 GB at Q4. Their speed on Windows laptops without a GPU is unmeasured. Licences matter: Qwen3 and
  Qwen3.5 small models are Apache-2.0; Gemma 1-3 and Llama 3.2 bring terms a game would have to carry.
- **The radial menu shrinks the problem.** When Interact already picks the object, the layer mostly
  chooses a verb and modifiers from under ten options. That is where tables and embeddings are strongest.

## Decision

**A cascade of tiers behind one versioned `Interpreter` interface.** The model only proposes, a
deterministic validator checks it, and scripts decide the outcome.

### The interface (v1)

This is the contract; tiers and vendors plug in behind it.

```
interpret(request) -> result

request:
  text: string                      # the player's sentence as typed
  focus_id: string | null           # the object picked in the radial menu, if any
  in_view: [{id, names[], class, affordances[]}]   # only what the player can see
  pronoun_stack: [id]               # most recent first, kept by the game
  locale: string                    # "en" to begin with
  allow_tiers: [rules, tables, embed, llm_local, llm_hosted]

result:
  status: "ok" | "ask_back" | "not_understood"
  commands: [{
      verb: one of the target's affordances | "none",
      object_ids: [ids from in_view],  # a list, never "pick one"
      second_id: id | null,           # "put X on <desk>"
      quantity: int | "all" | null,
      negated: bool,
      manner: gentle | rough | quick | slow | ... | null
  }]
  tone: hostile | curt | neutral | warm | effusive   # clamped; neutral when unsure
  confidence: 0..1                    # computed by the game, not the model's own number
  candidates: [command]               # the next best, for asking back
  source_tier, model_id, latency_ms
```

### The tiers, in order, stopping at the first accepted result

1. **Rules:** negators, quantities, "all", "and", pronouns and politeness markers.
2. **Classic parser on tables:** verbs, synonyms, adverbs and negators for each affordance. A large LLM
   writes the tables at design time, and Tally and OWNER review them, as with the art.
3. **Model tier:** for what the tables miss. Optionally an embedding ranker first, then an LLM whose
   output schema is built per request from the affordances and IDs in view, as enums.
4. **Validator and gate:** reject IDs not in view and verbs the object doesn't have. Ask back ("Did you
   mean…?") below the confidence or margin thresholds. Return "not understood" below the floor.

### Ranking for the tech demo (the Vault)

1. The cascade with **Claude Haiku 5.5 through the existing Python server** as the model tier: strict
   structured output, a cached static prompt prefix, and every call logged as a test-set candidate. About
   $0.05 per 1,000 commands.
2. A **llama-server sidecar** (Qwen3-1.7B, JSON schema) in the same server, behind a flag, to rehearse
   the offline path on the same test set.
3. **Jev** via OpenRouter, as a measured experiment only, scored on the negation and quantity tests.
4. Tables plus embeddings, without an LLM.
5. Tables alone.

### Ranking for a shipped, offline game (macOS and Windows)

1. The cascade with a **bundled Apache-2.0 Qwen3-1.7B or Qwen3.5-2B** model, run in the game process
   (NobodyWho, or a pinned llama.cpp GDExtension; Metal and Vulkan; grammar-constrained), loaded in the
   background at start.
2. If low-end Windows is too slow: **rules, tables and a small embedding ranker** (MiniLM or bge-small
   via ONNX, or Model2Vec in plain GDScript) as the floor. The LLM tier is enabled only on machines that
   pass a self-benchmark at start.
3. A hosted tier as an **opt-in online extra**, behind a proxy with spend caps, never required.
4. Rejected: a local LLM without the rule and table tiers, because of the negation and latency risk.
5. Rejected: hosted only, because it fails offline play.

## Consequences

- **Gained:**
  - Swapping Haiku, Jev, Qwen or a future model means writing an adapter and rerunning the test set,
    not redesigning.
  - A player's prompt injection can't change outcomes, because scripts decide.
  - Invented objects can't reach the scripts, because the validator checks every ID.
- **Must be built:**
  - A small parser of our own; no maintained Python or GDScript library exists.
  - A table-generation and review pipeline.
- **The test set becomes a real asset.** It needs upkeep, and it gates CI.
- **Only what the player can see may go in a prompt.** This limits how much world context the model
  gets, and keeps secrets out of reach.
- **Tone is a weak, clamped signal.** Reputation shouldn't hinge on phrasing alone; use small buckets,
  diminishing returns, and default to neutral.
- **The demo's hosted tier sends player text to Anthropic.** Testers should be told.
- **Saves and replays store parsed commands,** not raw text.
- **A shipped local LLM costs:** about 1-1.3 GB of download, an 8 GB RAM floor, Vulkan plus a CPU
  fallback on Windows, and NobodyWho's EUPL (changes to the plugin must be published). Gemma 1-3 and
  Llama 3.2 are out for licence reasons.

## Path from the demo to a shipped game

Going from the demo's option 1 (Haiku) to the shipped option 1 (an embedded model) should only mean
swapping the model tier. Two rules keep it that way:

- **The cascade lives in Godot from day one** ([ADR 0002](0002-portable-game-systems.md)). The rules,
  tables, validator and gate are written in GDScript, in the game. Only the model tier calls out, through
  the Python server, to Haiku. If the cascade were written in the server, a shipped game without the server
  would have to port all of it, which would cost as much as the swap itself.
- **Measure the gap from the start.** Turn on the demo's second option, a llama-server sidecar with the
  small model, as soon as the test set exists. Both models then run on the same phrases, and the gap
  between Haiku and the small model is a number that is watched, not a surprise at the end.

What the swap then involves (estimates, 10 Dec, not measured):

| Part | Work | Certainty |
| --- | --- | --- |
| Adapter: the same request schema as a llama.cpp grammar instead of Haiku's structured output | A day or two | Known |
| A prompt for a small model: tighter, with a few worked examples, tuned on the test set | A few days | Fairly known |
| The accuracy gap: more ask-backs, wider tables, or fine-tuning the small model | Days to weeks | **The real unknown** |
| Speed: ~0.5-1.3 s on the player's machine instead of a network call; parse without freezing the game, load the model in the background | A few days | Known pattern |
| Packaging: the native library for macOS (signed, notarised) and Windows (Vulkan plus CPU fallback), the 1-1.3 GB model, a startup self-benchmark that falls back to tables only | About a week | Known, fiddly |
| CI: the test set against the local model on GitHub's GPU-less machines | A day or two | Known |

So roughly two to three weeks besides the accuracy gap, which could be small or the bulk of the work.
Two things shrink it:

- **Haiku's logs are training data.** Every command Haiku parses in the demo is a sentence with its right
  answer. After a few thousand, the small model can be fine-tuned on them (distillation), which usually
  closes much of the gap for a narrow task like this.
- **The test set from the demo carries over unchanged.** It is the measure of "good enough to ship".

## Measured (11 Dec 2026)

The ghost of the vault is now the first home ([#199-#203](../parser-eval.md)): rules and tables in
GDScript (`godot/systems/talk/`), a golden set of 321 phrases plus 104 held out from all tuning, and a
llama-server sidecar on localhost as the model tier, called straight from Godot. Kristian asked to
put the weight on the parser's richness and on a lightweight model layer, so the local sidecar was
built first; Haiku through the Python server is still unbuilt and unmeasured.

On the held-out phrases, on an M2 (full table in [parser-eval.md](../parser-eval.md)):

| Tier | Right | False accepts | Model latency |
| --- | --- | --- | --- |
| Rules and tables alone | 56.7% | 8 | none (about 1 ms) |
| Cascade with Qwen3-0.6B | 70.2% | 12 | about 0.5 s |
| Cascade with Qwen3-1.7B | 73.1% | 11 | about 1 s |
| Cascade with Qwen3-4B | 90.4% | 4 | 2-3 s |
| Cascade with Qwen3-4B, prompt v2 (what changes goes last) | 94.2% | 3 | 2-3 s |
| The same, consequential guesses checked first | 94.2% read right | 2 | 2-3 s |

What this changes:

- **The demo's model tier is the local sidecar, Qwen3-4B by default** (`scripts/ghost/model.sh`). It
  is the only size that lowers false accepts below the rules alone. 1.7B is the fallback for lighter
  machines; 0.6B is out.
- **The interface gained what talk needs:** besides the command fields, the frame carries `route`
  (command, talk or none), `act` (a verb or a talk intent) and `topic`. It is `bench.understand()`, and
  every tier answers in it.
- **The gate is "unexplained words",** not a margin: each meaningful word the rules' reading leaves
  unexplained costs 0.7 of its confidence, and the model is asked under 0.75. Model answers must name
  only objects the line names (grounding), and when both tiers agree, the rules' frame stands.
- **Keep the prompt's prefix fixed.** What changes from line to line goes in the last message, so the
  server's cached prefix holds. Otherwise cold prompts time out, and the answers stop being repeatable.
- **Consequential guesses are confirmed.** When only the model reads a line as a threat, an insult,
  an attack, a yes, a no or a hand-over, the game asks first.
- **The shipped game's open question moves.** It is no longer whether a small model helps (4B does,
  a lot) but whether a 2.3 GB model at 2-3 s an answer is acceptable on the players' machines, or
  whether distilling 4B's answers into 1.7B closes the gap. The model log
  (`user://ghost-model-log.jsonl`) collects that training data.

## Before committing: what to measure

1. **Test set v0.** *(Done 11 Dec: 321 + 104 held out.)* At least 300 phrases over today's vault objects and inhabitants. It needs groups for
   negation, quantity, "all", pronouns, several objects, manner, tone that must not change the command,
   and injection. Run it on every tier and candidate. Report per-field accuracy, false accepts, the
   ask-back rate and out-of-scope rejection.
2. **Latency on low-end machines.** Run `llama-bench -p 300 -n 32` for Qwen3-0.6B, Qwen3-1.7B and
   Qwen3.5-2B on a base M1 and on an older Windows laptop, with Vulkan and CPU-only. This is the go or
   no-go for shipped option 1 versus option 2.
3. **Hosted latency through the server:** Haiku 5.5 at p50 and p95, and Jev on the same tests.
4. **Whether the embedding tier earns its place:** does it cut LLM calls without more false accepts?
5. **Thresholds:** tune confidence and top-two margin on held-out phrases; check calibration.
6. **Godot runtime:** frame-time spikes during inference, model load time, and RAM at 8 GB.
7. **Verifications:** the official licence cards for Qwen3.5 and Gemma 4; per-vendor enum guarantees and
   log-probabilities; Anthropic and TypeSafe data retention; NobodyWho's macOS and Windows builds and
   their size.
8. **Ask-back tolerance:** a playtest of how often players accept, rephrase or give up after "Did you
   mean…?".

A natural first home is the ghost of the vault (godot-plan.md "Reputation test bench"). It is scripted,
it is talked to through the parser, and its reputation readouts can show what the tone signal does.
