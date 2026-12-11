# Reputation (portable module)

Where the player stands, what each person thinks of them, and each faction's standing. Plain
GDScript on plain data: no scene, no server, no autoload. Copy this folder and bring your own content
([ADR 0002](../../../docs/adr/0002-portable-game-systems.md)).

## Use

```gdscript
const Reputation := preload("res://systems/reputation/reputation.gd")
var rep := Reputation.new(Reputation.load_content("res://content/ghost"))
rep.record("kobold_spared", "", ["mason"])   # deed, target person, witnesses
rep.view("mason")          # what he thinks of you: regard and faction, blended by familiarity
rep.why_person("mason")    # the parts of that, and his ledger
rep.why_faction("grove")   # per deed: how much came from tags, overrides and relations
rep.title_text()           # "Peaceful Protector"
rep.hearsay("mason")       # "I've heard you're a calm type, but that ..."
rep.to_dict() / rep.from_dict(d)   # the state, for a save file
```

The console and the panel set numbers with `set_regard`, `set_standing` and `set_coord`.

## How a deed moves things

1. A deed is tagged once (`deeds.json`); each tag is a vector over keys (`tags.json`): the axes
   `law` and `good`, the camps `nature`, `industry`, `magic`, and any named interest.
2. Each faction's reaction is the deed's size times the dot product of its tags with the faction's
   values, plus the deed's explicit overrides.
3. Each direct change spreads once, at half strength, through the relations between factions.
4. The target and witnesses react from their own values (their faction's unless they have their
   own); the target also gets the deed's explicit `regard`.
5. The player's coordinate moves along the tags: law and good from -1 to 1, and the camps as a
   triangle that sums to 1.

## Content files

`tags.json`, `deeds.json`, `factions.json`, `people.json`, `titles.json`; see
`godot/content/ghost/README.md` for the shapes.

## Not yet

Who hears of a deed is only "the target and the witnesses" given to `record()`; gossip and delayed
hearsay are for later.
