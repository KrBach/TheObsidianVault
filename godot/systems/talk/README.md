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
