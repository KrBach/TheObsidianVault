# The ghost test's content

Data for the ghost of the vault (godot-plan.md "Reputation test bench"). **Placeholders**: the
factions, deeds and people here test the systems and settle no lore (Tally, 11 Dec). OWNER names
the real ones. The systems that read these files live in `godot/systems/`.

- `tags.json`: what a deed can express, each as a vector over keys: the axes `law` (lawful +,
  chaotic -), `good` (beneficent +, maleficent -), the camps `nature`, `industry`, `magic`, and
  named interests (`property`, `guild_trade`, `the_forest`, `freedom`, `city_walls`).
- `factions.json`: each faction's values over the same keys, and its relations with the others
  (-1 rivals to 1 allies).
- `deeds.json`: each deed's size, tags, an optional regard change for the person it was done to,
  and optional overrides per faction.
- `people.json`: who can hold a view of the player, with their faction (and own values if any).
- `quests.json`: the quests (godot/systems/quests/quests.gd explains the conditions).
- `titles.json`: the archetypes for the player's title (adjective + noun) and their hearsay words.
