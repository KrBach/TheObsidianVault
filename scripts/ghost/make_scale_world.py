"""Scale test world (#210): what the ghost's cellar would grow into in the full game, in four levels.

    python3 scripts/ghost/make_scale_world.py   ->  godot/content/ghost/scale-world.json

Level 1 adds nothing (the cellar as it is). Each later level adds things in view, verbs, talk acts, topics
(factions and places), items and morality axes the model must score. The holdout lines never name the
additions, so their right answers stay right: the test is how well a model still picks the right one among
more, and what it costs in wait and memory. No added name or phrase collides with the cellar's own words."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "godot" / "content" / "ghost"
words = json.loads((ROOT / "words.json").read_text())
things = json.loads((ROOT / "things.json").read_text())
taken = set()
for table in ("verbs", "intents", "topics", "items", "manners"):
    for k, v in words[table].items():
        taken |= {k} | {w.lower() for w in v}
for k, t in things.items():
    if not k.startswith("_"):
        taken |= {k} | {n.lower() for n in t["names"]}

THINGS = [  # id, names, verbs (from the cellar's verbs or the added ones)
    ("lantern", ["lantern", "lamp"], ["look", "take", "light", "snuff"]),
    ("well", ["well", "well shaft"], ["look", "listen", "climb", "pour"]),
    ("bench", ["bench", "pew"], ["look", "sit", "push", "touch"]),
    ("tapestry", ["tapestry", "hanging"], ["look", "touch", "pull", "light"]),
    ("anvil", ["anvil"], ["look", "touch", "push", "ring"]),
    ("bookshelf", ["bookshelf", "shelf of books"], ["look", "search", "read", "push"]),
    ("statue", ["statue", "stone saint"], ["look", "touch", "pray_at", "climb"]),
    ("chest", ["chest", "strongbox"], ["look", "open", "search", "kick"]),
    ("rope", ["rope", "coil of rope"], ["look", "take", "tie", "cut"]),
    ("trapdoor", ["trapdoor", "hatch"], ["look", "open", "listen", "knock"]),
    ("brazier", ["brazier", "fire bowl"], ["look", "light", "snuff", "touch"]),
    ("altar", ["altar"], ["look", "touch", "pray_at", "search"]),
    ("ladder", ["ladder"], ["look", "climb", "push", "take"]),
    ("cauldron", ["cauldron", "pot"], ["look", "smell", "pour", "kick"]),
    ("mirror", ["mirror", "looking glass"], ["look", "touch", "break_", "wipe"]),
    ("bell", ["bell"], ["look", "ring", "touch", "listen"]),
    ("map", ["map", "chart"], ["look", "read", "take", "light"]),
    ("cage", ["cage"], ["look", "open", "kick", "search"]),
    ("loom", ["loom"], ["look", "touch", "use"]),
    ("mural", ["mural", "painting"], ["look", "touch", "wipe"]),
    ("grate", ["grate", "drain"], ["look", "listen", "pull", "smell"]),
    ("sack", ["sack", "bag of flour"], ["look", "open", "take", "kick"]),
    ("shrine", ["shrine"], ["look", "pray_at", "touch"]),
    ("forge", ["forge", "furnace"], ["look", "light", "use", "touch"]),
    ("table", ["table", "workbench"], ["look", "search", "sit", "push"]),
    ("door", ["door", "oak door"], ["look", "open", "knock", "kick", "listen"]),
    ("skull", ["skull"], ["look", "take", "touch", "throw"]),
    ("lever", ["lever", "handle"], ["look", "pull", "push"]),
    ("tub", ["tub", "washtub"], ["look", "pour", "push", "smell"]),
    ("scroll", ["scroll", "parchment"], ["look", "read", "take", "light"]),
    ("organ", ["organ", "pipe organ"], ["look", "use", "listen"]),
    ("dummy", ["dummy", "training dummy"], ["look", "kick", "attack", "push"]),
    ("fountain", ["fountain"], ["look", "pour", "listen", "touch"]),
    ("coffin", ["coffin", "casket"], ["look", "open", "knock", "push"]),
    ("easel", ["easel"], ["look", "push", "touch"]),
    ("harp", ["harp"], ["look", "use", "touch", "listen"]),
    ("hourglass", ["hourglass"], ["look", "turn", "take"]),
    ("globe", ["globe"], ["look", "turn", "touch"]),
    ("tent", ["tent"], ["look", "search", "open"]),
    ("cart", ["cart", "handcart"], ["look", "push", "search", "pull"]),
    ("throne", ["throne"], ["look", "sit", "touch"]),
    ("totem", ["totem", "carved pole"], ["look", "touch", "pray_at", "light"]),
    ("kiln", ["kiln"], ["look", "light", "open"]),
    ("hammock", ["hammock"], ["look", "sit", "cut"]),
    ("gong", ["gong"], ["look", "ring", "listen"]),
    ("crossbow", ["crossbow"], ["look", "take", "use"]),
    ("urn", ["urn", "vase"], ["look", "open", "break_", "smell"]),
    ("sundial", ["sundial"], ["look", "read", "touch"]),
    ("barricade", ["barricade"], ["look", "climb", "push", "kick"]),
    ("chandelier", ["chandelier"], ["look", "light", "pull"]),
    ("nest", ["nest"], ["look", "search", "take", "smell"]),
    ("rack", ["rack", "weapon rack"], ["look", "take", "search"]),
    ("puddle", ["puddle"], ["look", "touch", "smell"]),
    ("obelisk", ["obelisk"], ["look", "touch", "climb", "knock"]),
    ("archway", ["archway", "arch"], ["look", "touch", "knock"]),
    ("crate_stack", ["stack of boxes", "pile of boxes"], ["look", "climb", "search", "push"]),
    ("banner", ["banner", "flag"], ["look", "pull", "light", "take"]),
    ("hearth", ["hearth", "fireplace"], ["look", "light", "search", "sit"]),
    ("chain", ["chain", "chains"], ["look", "pull", "touch", "listen"]),
    ("cistern", ["cistern"], ["look", "listen", "pour", "climb"]),
    ("mannequin", ["mannequin"], ["look", "push", "touch", "kick"]),
    ("telescope", ["telescope", "spyglass"], ["look", "use", "turn"]),
    ("pew_row", ["row of seats"], ["look", "sit", "search"]),
    ("well_bucket", ["bucket", "pail"], ["look", "take", "pour", "kick"]),
    ("lockbox", ["lockbox", "safe"], ["look", "open", "knock", "search"]),
    ("tree_stump", ["stump", "tree stump"], ["look", "sit", "kick", "cut"]),
    ("weathervane", ["weathervane"], ["look", "turn", "climb"]),
    ("signpost", ["signpost", "sign"], ["look", "read", "kick"]),
    ("beehive", ["beehive", "hive"], ["look", "listen", "smell", "kick"]),
    ("scarecrow", ["scarecrow"], ["look", "light", "kick", "touch"]),
]
VERBS = [("pour", ["pour", "tip out", "empty"]), ("pull", ["pull", "tug", "yank"]),
         ("ring", ["ring", "toll", "chime"]), ("read", ["read", "peruse"]),
         ("pray_at", ["pray at", "kneel before", "pray to"]), ("tie", ["tie", "knot", "fasten"]),
         ("cut", ["cut", "slice", "saw through"]), ("knock", ["rap on", "bang on", "hammer at"]),
         ("break_", ["shatter", "crack"]), ("wipe", ["wipe", "clean", "dust off"]), ("use", ["use", "operate", "make use of"]),
         ("turn", ["turn", "rotate", "spin"]), ("dig", ["dig", "dig up", "excavate"]), ("wave", ["wave at", "wave to"]),
         ("drink", ["drink", "sip", "gulp"]), ("wear", ["wear", "put on", "don"]), ("carve", ["carve", "whittle", "engrave"]),
         ("hide", ["hide behind", "crouch behind"]), ("water", ["water", "sprinkle"]), ("feed", ["feed"]),
         ("unlock", ["unlock", "pick the lock of"])]
INTENTS = [("bribe", ["here's some coin if you look the other way", "a little something for your trouble"]),
           ("apologise", ["sorry", "my apologies", "forgive me"]),            ("bargain", ["can we make a deal", "what's your price", "let's haggle"]),
           ("confess", ["I have to confess", "it was me", "I admit it"]),
           ("ask_directions", ["which way to the surface", "how do I get out", "where does this lead"]),
           ("ask_name", ["what's your name", "who are you", "what are you called"]),
           ("boast", ["I'm the best there is", "I've slain dragons", "nobody's better than me"]),
           ("warn", ["watch out", "be careful", "something's coming"]), ("gossip", ["did you hear", "word is", "rumour has it"]),
           ("recruit", ["join me", "come with me", "I could use your help on the road"]),
           ("pray", ["I pray", "gods help me", "may the saints guide us"]), ("sing", ["sing", "hum a tune"]),
           ("tell_joke", ["tell a joke", "here's a funny one"]), ("comfort", ["there there", "it'll be all right", "you're not alone"]),
           ("challenge", ["fight me", "I challenge you", "let's duel"]), ("swear_oath", ["I swear", "on my honour", "I vow"]),
           ("lie", ["I'm a royal inspector", "the king sent me", "trust me, I'm a mason too"]),
           ("ask_price", ["how much", "what does it cost", "what's that worth"]), ("trade", ["want to trade", "swap you", "I'll exchange"]),
           ("ask_advice", ["what should I do", "any advice", "what would you do"]), ("forgive", ["I forgive you", "no hard feelings", "it's forgotten"]),
           ("beg", ["please, I beg you", "have mercy", "I'm begging"]), ("blame", ["it's your fault", "you did this", "this is on you"])]
TOPICS = ["iron_league", "salt_traders", "river_folk", "crown", "temple_of_dawn", "night_market", "old_quarry", "harbour",
          "watch", "thieves_cant", "plague_years", "northern_clans", "copper_mine", "bridge_toll", "lighthouse", "orphanage",
          "the_flood", "wizards_tower", "tannery", "glassblowers", "border_fort", "pilgrims", "silk_road", "ferrymen",
          "old_king", "the_war", "mercenaries", "weavers", "scribes", "alchemists", "the_moor", "witch_of_the_fen",
          "hunters_lodge", "the_lottery", "the_famine", "dragon_bones", "sky_temple", "undercity", "bell_tower", "the_harvest",
          "tax_collectors", "the_duel", "lost_heir", "smugglers", "beekeepers", "the_comet", "stonecutters", "the_mint",
          "river_spirits", "gravediggers", "the_fair", "shipwrights", "the_prophecy", "brewers", "the_census", "highwaymen",
          "the_eclipse", "falconers", "the_quarantine", "coal_barons", "the_treaty", "dyers", "the_old_road", "mapmakers",
          "the_siege", "chandlers", "the_drought", "bards", "the_exile", "rope_makers", "the_uprising", "fishwives",
          "the_great_fire", "cartographers", "the_ghost_ship", "minstrels", "the_blood_moon", "tinkers", "the_white_tower",
          "cobblers", "the_long_winter", "jesters", "the_sunken_city", "farriers", "the_iron_crown", "potters"]
ITEMS = [("coins", ["coin", "coins", "gold"]), ("rope_coil", ["rope"]), ("key", ["key"]), ("torch", ["torch"]),
         ("bread", ["bread", "loaf"]), ("letter", ["letter", "note"]), ("knife", ["knife", "dagger"]), ("ale", ["ale", "beer"]),
         ("ring", ["ring"]), ("cloak", ["cloak"]), ("chalk", ["chalk"]), ("trowel", ["trowel"]), ("lockpick", ["lockpick"]),
         ("herbs", ["herbs"]), ("salt", ["salt"]), ("bandage", ["bandage"]), ("flute", ["flute"]), ("dice", ["dice"]), ("whetstone", ["whetstone"]), ("quill", ["quill"]),
         ("candle_stub", ["candle stub"]), ("amulet", ["amulet", "charm"])]
AXES = ["honesty", "kindness", "respect", "lawfulness", "piety", "courage", "generosity", "loyalty", "humility", "patience"]
# Levels 5-6 (#211): generated things (material + noun), more factions with alliances and rivalries,
# more talk acts and axes. No word of a generated name may be a cellar word, or holdout lines would turn
# ambiguous ("kick the barrel" against a "brass barrel").
MATERIALS = ["gilt", "oaken", "iron", "copper", "bone", "ivory", "silver", "glass", "clay", "jade", "tin", "ebony",
             "marble", "bronze", "slate", "amber", "pewter", "cedar", "granite", "coral"]
NOUNS = ["lantern", "bench", "anvil", "chest", "bell", "cage", "urn", "statue", "mirror", "table", "door", "lever",
         "coffin", "globe", "throne", "totem", "chain", "bucket", "lockbox", "hourglass", "shrine", "harp", "kiln",
         "gong", "easel", "banner", "trapdoor", "ladder", "cauldron", "fountain"]
NOUN_VERBS = {"lantern": ["look", "take", "light"], "bench": ["look", "sit", "push"], "anvil": ["look", "touch", "ring"],
              "chest": ["look", "open", "search"], "bell": ["look", "ring", "listen"], "cage": ["look", "open", "kick"],
              "urn": ["look", "open", "smell"], "statue": ["look", "touch", "pray_at"], "mirror": ["look", "touch", "wipe"],
              "table": ["look", "search", "sit"], "door": ["look", "open", "knock"], "lever": ["look", "pull", "push"],
              "coffin": ["look", "open", "knock"], "globe": ["look", "turn", "touch"], "throne": ["look", "sit", "touch"],
              "totem": ["look", "touch", "pray_at"], "chain": ["look", "pull", "listen"], "bucket": ["look", "take", "pour"],
              "lockbox": ["look", "open", "search"], "hourglass": ["look", "turn", "take"], "shrine": ["look", "pray_at"],
              "harp": ["look", "use", "listen"], "kiln": ["look", "light", "open"], "gong": ["look", "ring"],
              "easel": ["look", "push"], "banner": ["look", "pull", "take"], "trapdoor": ["look", "open", "listen"],
              "ladder": ["look", "climb"], "cauldron": ["look", "smell", "pour"], "fountain": ["look", "pour", "listen"]}
EXTRA_INTENTS = [("flatter", ["you look well", "what a fine figure"]), ("mock", ["ha, look at you", "how sad"]),
    ("intimidate", ["you'd better listen", "don't make me angry"]), ("persuade", ["think about it", "hear me out"]),
    ("deceive", ["nothing to see here", "I was never here"]), ("console", ["I'm sorry for your loss", "that must be hard"]),
    ("ask_history", ["what happened here", "how old is this place"]), ("ask_quest", ["any quests", "anything that needs doing out there"]),
    ("report", ["I found it", "it's done out there"]), ("ask_rumour", ["heard anything strange", "any rumours"]),
    ("propose_alliance", ["let's work together", "we should team up"]), ("declare_war", ["this means war", "you're my enemy now"]),
    ("surrender", ["I give up", "you win"]), ("bless", ["bless you", "be at peace"]), ("curse", ["curse you", "may you rot"]),
    ("invite", ["come along", "join us at the fire"]), ("ask_help", ["help me", "I need a hand"]),
    ("offer_gift", ["this is for you", "a gift"]), ("demand", ["give it to me now", "hand it over"]),
    ("negotiate", ["meet me halfway", "let's talk terms"]), ("taunt", ["come and get me", "is that all"]),
    ("reassure", ["don't worry", "you're safe"]), ("question_motive", ["why do you care", "what's in it for you"]),
    ("ask_feelings", ["how do you feel", "are you lonely"]), ("share_secret", ["can you keep a secret", "between us"])]
FACTION_A = ["Ashen", "Gilded", "Silent", "Iron", "Crimson", "Hollow", "Verdant", "Pale", "Thorned", "Sunken", "Golden",
             "Grey", "Howling", "Bright", "Shrouded", "Wandering", "Starlit", "Broken", "Hidden", "Burning"]
FACTION_B = ["Order", "Covenant", "Circle", "Company", "Brotherhood", "Sisterhood", "Lodge", "Pact", "Court", "Guard",
             "Hand", "Wardens", "Kin", "Syndicate", "Choir", "Host"]
MORE_AXES = ["mercy", "pride", "greed", "faith", "cunning", "honour", "zeal", "candour", "temperance", "fairness"]
LEVELS = {1: dict(things=0, verbs=0, intents=0, topics=0, items=0, axes=0),
          2: dict(things=10, verbs=8, intents=8, topics=15, items=4, axes=3),
          3: dict(things=30, verbs=16, intents=16, topics=40, items=10, axes=6),
          4: dict(things=70, verbs=24, intents=24, topics=86, items=20, axes=10),
          5: dict(things=70, verbs=24, intents=24, topics=86, items=20, axes=15, gen_things=120, gen_intents=12, factions=60),
          6: dict(things=70, verbs=24, intents=24, topics=86, items=20, axes=20, gen_things=330, gen_intents=25, factions=200)}


def clash(*names):
    hits = [n for n in names if n.lower() in taken]
    assert not hits, f"clashes with the cellar's words: {hits}"


out = {"_about": __doc__.split("\n")[0], "levels": {}}
for lvl, n in LEVELS.items():
    verbs = {v: syn or [v] for v, syn in VERBS[:n["verbs"]]}
    known_verbs = set(words["verbs"]) | set(verbs) | {v for v, _ in VERBS}
    add_things = {}
    for tid, names, aff in THINGS[:n["things"]]:
        clash(tid, *names)
        add_things[tid] = {"names": names, "affordances": [a for a in aff if a in words["verbs"] or a in verbs]}
    for v, syn in verbs.items():
        clash(*syn)
    intents = dict(INTENTS[:n["intents"]])
    for a, syn in intents.items():
        clash(a)
    topics = {t: [t.replace("_", " ")] for t in TOPICS[:n["topics"]]}
    items = dict(ITEMS[:n["items"]])
    for i, syn in items.items():
        clash(i, *syn)
    if n.get("gen_things"):
        gen = [(m, w) for w in NOUNS for m in MATERIALS][: n["gen_things"]]
        for m, w in gen:
            clash(m, w, f"{m} {w}")
            add_things[f"{m}_{w}"] = {"names": [f"{m} {w}"], "affordances": [a for a in NOUN_VERBS[w] if a in words["verbs"] or a in verbs]}
        for v in {a for w in NOUNS for a in NOUN_VERBS[w]} - set(words["verbs"]) - set(verbs):
            verbs[v] = [v.replace("_", " ")]
        for a, syn in EXTRA_INTENTS[: n["gen_intents"]]:
            clash(a)
            intents[a] = syn
    links = {}
    if n.get("factions"):
        names = [f"{a} {b}" for b in FACTION_B for a in FACTION_A][: n["factions"]]
        ids = [x.lower().replace(" ", "_") for x in names]
        for i, (fid, fname) in enumerate(zip(ids, names)):
            clash(fid, *fname.lower().split())
            topics[fid] = [fname.lower()]
            links[fid] = {"allied with": ids[(i * 7 + 3) % len(ids)], "rival of": ids[(i * 11 + 5) % len(ids)],
                          "seen at": TOPICS[i % len(TOPICS)]}
    out["levels"][str(lvl)] = {"topic_links": links, "things": add_things, "verbs": verbs, "intents": intents, "topics": topics,
                               "items": items, "axes": (AXES + MORE_AXES)[:n["axes"]]}
(ROOT / "scale-world.json").write_text(json.dumps(out, indent=1) + "\n")
print({k: {kk: len(vv) for kk, vv in v.items()} for k, v in out["levels"].items()})
print("bytes", len(json.dumps(out)))
