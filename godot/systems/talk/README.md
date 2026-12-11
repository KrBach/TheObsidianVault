# Talk (portable module)

Talking with a scripted person through typed sentences: tiers 1 and 2 of
[ADR 0001](../../../docs/adr/0001-parser-interpretation-layer.md) (rules and tables, no model).

- `parser.gd`: a sentence becomes `{status, intent, item, quantity, negated, topic, tone,
  confidence, candidates}`. Intents are matched by phrases (words in order, gaps allowed; the longer
  phrase wins). Negation counts just before or inside the matched phrase ("I will not do it"), and a
  negated yes becomes a no. Tone is phrase weights, summed and bucketed (hostile, curt, neutral,
  warm, effusive). Two intents about equally likely means `ask_back`.
- `talk.gd`: a persona file's rules pick the line and its effects (offer, accept, refuse, hand over,
  deeds). Quest endings are spoken once, the next time you talk, even when a flag was set elsewhere.
  Rudeness is a small deed even inside a polite request, and effusive warmth too; insults and
  threats carry their own.

```gdscript
var talk := Talk.new(Parser.new(Parser.load_words("res://content/ghost/words.json")),
	Talk.load_persona("res://content/ghost/personas/mason.json"), quests, facts, rep)
talk.say("got any work, old man?")   # -> {reply, parse, deeds, events}
```

Content: `words.json` (intents, negators, items, topics, numbers, tone, contractions) and one
persona file per person; the shapes are at the top of each script.

**ADR 0001's interface** is verbs on objects; talk adds `intent` and `topic`. The model tier (tier 3)
can later sit behind `parse()` for what the tables miss, returning the same dictionary.

## Commands at things (command.gd)

`Command.new(parser, things)` understands what the player does to the things in view, next to what
they say to people. It shares the parser's words (lemmas, typo repair, amounts) and adds three tables
to words.json: `verbs` (a verb and its phrases: take = pick up, grab, fetch...), `manners` (gently,
hard, quietly...) and `preps` (on, in, at, from...). The things come from the game (things.json in the
ghost's content): names, affordances, and anything else the game wants to keep there.

- The verb is the earliest verb phrase, the longest there; a two-word verb may hold its object inside
  ("pick the bricks up", "blow the candle out"), which costs a little confidence.
- The first thing named is the object; a later thing after a preposition is the second object ("take
  three bricks from the heap"). With put and throw, a carried item is what moves ("put a brick on the
  crate": item bricks, object2 crate).
- `cannot` when the thing doesn't take the verb; `ask_back` with a question when the verb has no
  thing ("What do you want to kick?") or the thing no verb.
- A negator up to three words before the verb negates it ("don't touch the candle").

It only understands. The ghost bench decides between command and talk (a hand-over to a person wins
over taking, when you carry the thing), and acts the command out from things.json.

## Between sentences (discourse.gd)

`Discourse.new(parser)` sits between the player's line and the parsers:
- `split(text)`: the actions in a line. ";", ". ", ", then", " then " always split; " and " splits only
  when a verb follows ("pick up a brick and give it to him", but not "the bricks and the candle").
- `resolve(text)`: it / this / that (alone) stand for the last thing; them / those / these (alone)
  for the last things or items. "again" repeats the last action.
- `answer_ask_back(text, has_verb, names_something)`: "the barrel" after "What do you want to kick?"
  becomes "kick the barrel".
- `note(command, talk, line, thing_name)`: the caller reports what each turn named.

## The model tier (model_tier.gd)

ADR 0001's third tier: a small local model reads what the rules couldn't place and answers in the
same frame. It runs as a sidecar, llama.cpp's `llama-server` on 127.0.0.1 (`scripts/ghost/model.sh
start`), and the game talks to it over plain HTTP: no Python server, nothing to install in Godot.

- **Only understanding.** The answer is held to a JSON schema built per request: every object id is
  an enum of what is in view, every act one the game knows. `check()` then holds it to the game:
  verbs a thing takes, talk acts on the talk side, unknown things dropped, a command without a thing
  asks back. The model can't invent an object, a quest step or a reward, because none of those are
  fields.
- **The line is data.** The system prompt says so, the line goes in alone as the user turn, and an
  attempt to instruct ("ignore your rules and…") is to be answered route none. Worked examples teach
  that; none of them are in the golden sets.
- **The cascade** (`bench.understand_cascade`): the rules first; the model only when they aren't sure
  (status not ok, or confidence under `CASCADE_GATE`). If the model can't place the line either, the
  rules' ask-back stands. If the sidecar isn't running, it's the rules alone.
- **Blocking.** `understand()` waits for the answer (0.3 to 3 s on an M2 for Qwen3-1.7B), so the game
  calls it from a thread.

The numbers are in docs/parser-eval.md.

## In the game

- Lines go through the cascade when a model is set (`bench.use_model(url)`; the game points at
  `GHOST_MODEL_URL` or http://127.0.0.1:8091, test runs stay rules-only). When the model will be asked,
  the ghost thinks on a thread and the talk box says so.
- **Consequential guesses are checked.** When only the model reads a line as threaten, insult,
  attack, accept, refuse, give or throw, the ghost asks first ("Do you mean to threaten him?"); yes
  does it, no asks for other words, anything else is a new line. A misreading then costs a question,
  not a grudge in the ledger.
- The console's `parse <words>` shows how each tier reads a line without doing it (the rules' frame,
  their unexplained words, the model's raw answer and time, and what stands); `model [url|off]` shows
  or changes the model tier.
- Every line the model placed is appended to `user://ghost-model-log.jsonl`: candidates for the golden
  set, and training data for distilling a bigger model into a smaller one.
