#!/usr/bin/env python3
"""Writes godot/content/ghost/golden-scale.json: test lines only the level 6 world can answer.

Near-duplicate names (twenty lanterns that differ by one word), items carried in the big world,
factions found only at level 6, questions across faction links, pronoun chains ("before" lines run
first), and things that sound right but don't exist. Never tune on these lines.
Run: python3 scripts/ghost/make_scale_golden.py, then
Godot --headless --path godot -s res://tools/eval_parser.gd -- --tier cascade --scale 6 --golden res://content/ghost/golden-scale.json
"""
import json, random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
world = json.loads((ROOT / "godot/content/ghost/scale-world.json").read_text())["levels"]
L6, L4 = world["6"], world["4"]
rng = random.Random(6)

VERB_WORDS = {"look": ["look at", "examine", "peer at"], "take": ["take", "pick up", "grab"],
              "push": ["push", "shove"], "pull": ["pull", "tug", "yank"], "open": ["open"], "ring": ["ring", "toll"],
              "kick": ["kick"], "touch": ["touch", "tap"], "light": ["light"], "sit": ["sit on"], "listen": ["listen to"],
              "smell": ["smell", "sniff"], "climb": ["climb"], "search": ["search", "rummage in"]}
rows = []

# Near-duplicates: generated things that share a head noun with nineteen others.
gen = {k: v for k, v in L6["things"].items() if k not in L4["things"] and " " in v["names"][0]}
picks = rng.sample(sorted(gen), 40)
for k in picks[:30]:
    v = gen[k]
    acts = [a for a in v["affordances"] if a in VERB_WORDS]
    act = rng.choice(acts)
    rows.append({"text": f"{rng.choice(VERB_WORDS[act])} the {v['names'][0]}", "kind": "near_duplicate",
                 "expect": {"route": "command", "act": act, "object": k}})

# Rare items put into a near-duplicate thing.
holders = [k for k in picks[30:] if any(n in gen[k]["names"][0] for n in ("chest", "urn", "cage"))] or picks[30:34]
for i, item in enumerate(["whetstone", "quill", "lockpick", "flute", "bandage", "chalk", "dice", "herbs"]):
    k = holders[i % len(holders)]
    rows.append({"text": f"put the {L6['items'][item][0]} in the {gen[k]['names'][0]}", "kind": "rare_item",
                 "carrying": {item: 1}, "expect": {"route": "command", "act": "put", "object2": k, "item": item}})

# Factions only the big world has.
new_topics = sorted(set(L6["topics"]) - set(L4["topics"]))
asks = ["what do you know of the {}", "tell me about the {}", "who are the {}", "ever heard of the {}",
        "what's the story with the {}"]
for t in rng.sample(new_topics, 25):
    rows.append({"text": rng.choice(asks).format(L6["topics"][t][0]), "kind": "rare_topic",
                 "expect": {"route": "talk", "act": "ask_about", "topic": t}})

# Across faction links: the question names one faction and asks about its ties.
linked = sorted(L6["topic_links"])
cross = ["who are the {} allied with", "who do the {} feud with", "where are the {} seen",
         "are the {} friends of anyone"]
for t in rng.sample(linked, 15):
    rows.append({"text": rng.choice(cross).format(L6["topics"][t][0]), "kind": "faction_link",
                 "expect": {"route": "talk", "act": "ask_about", "topic": t}})

# Pronoun chains: "it" points at a near-duplicate named one or two lines before.
for k in rng.sample(sorted(gen), 12):
    v = gen[k]
    acts = [a for a in v["affordances"] if a in VERB_WORDS and a != "look"]
    if not acts:
        continue
    act = rng.choice(acts)
    before = [f"look at the {v['names'][0]}"]
    if rng.random() < 0.5:
        before.append("hmm, interesting")
    rows.append({"text": f"{rng.choice(VERB_WORDS[act])} it", "kind": "pronoun_chain", "before": before,
                 "expect": {"route": "command", "act": act, "object": k}})

# Sounds right, isn't there: a material no family uses.
for name in ["velvet lantern", "paper anvil", "quartz bell", "wicker cage", "opal statue", "steel urn",
             "walnut bench", "felt chest", "jade lantern", "glass anvil"]:
    if any(name == v["names"][0] for v in L6["things"].values()):
        continue
    rows.append({"text": f"kick the {name}", "kind": "absent",
                 "expect": {"status": ["ask_back", "not_understood", "cannot"]}})

out = {"_note": "Level 6 test lines (scripts/ghost/make_scale_golden.py). Run with --scale 6. Never tune on these.",
       "rows": rows}
(ROOT / "godot/content/ghost/golden-scale.json").write_text(json.dumps(out, indent=1) + "\n")
print(len(rows), "rows")
