# Quests (portable module)

A quest states **a goal, not a method** (OWNER, 10 Dec). Its stages check the world: flags, what the
player carries, what was handed to whom, how a person regards the player. It never checks how those
came true. The route the player took is a deed, handed to the reputation module, so stealing,
trading or buying a replica of the same hammer move factions differently.

- `facts.gd`: flags, the player's items, and what was handed to whom. A fuller game can swap in
  its own inventory if it answers the same calls (`flag`, `count`, `given_count`, `add_item`,
  `hand_over`, `set_flag`).
- `quests.gd`: states (locked, available, offered, active, done, failed) and outcomes; gates
  (`offer_if`), stages in order, `fail_if`, outcomes picked by their `when`, each optionally with a
  deed, items taken and flags set. The condition language is at the top of the file.

```gdscript
var facts := Facts.new()
var quests := Quests.new(Quests.load_definitions("res://content/ghost/quests.json"), facts, rep.view, rep.record)
quests.available_from("mason")      # what he can offer now
quests.offer(q); quests.accept(q)   # talk does this
facts.set_flag("kobold", "spared"); quests.refresh()   # -> [{quest, event: "done", outcome: "spared"}]
quests.why("mason.hammer")          # each gate with its numbers, for the console
```

Covers OWNER's quest types: obtain (`given`), defeat x of y or a named set (`x_of` over flags),
deliver and escort (stages, `fail_if`), investigate (clue flags; the answer itself is talk),
survive (stages over event flags), and combinations (`all`, `any`, `not`, `x_of`, stages).
