"""Distillation, step 1: the teacher model (4B on :8091) writes varied player lines for the cellar.

    python3 scripts/ghost/distill_lines.py OUT.txt godot/content/ghost/things.json \
        godot/content/ghost/golden.json godot/content/ghost/golden-holdout.json

Lines that appear in the golden sets are dropped, so the holdout stays unseen. See scripts/ghost/distill.sh."""
import json, random, sys, urllib.request
OUT = sys.argv[1]
things = json.load(open(sys.argv[2])); golden = set()
for f in sys.argv[3:]:
    golden |= {r["text"].lower().strip() for r in json.load(open(f))["rows"]}
names = {k: v["names"][0] for k, v in things.items() if not k.startswith("_")}
def ask(prompt, n):
    body = {"messages": [{"role": "user", "content": prompt + f" Write {n} different lines, one per line, no numbering, no quotes."}],
            "temperature": 1.0, "top_p": 0.95, "max_tokens": 600, "chat_template_kwargs": {"enable_thinking": False}}
    r = json.load(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8091/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"}), timeout=120))
    return [l.strip(" -•*\"'0123456789.").strip() for l in r["choices"][0]["message"]["content"].splitlines() if len(l.strip()) > 2]
style = "The player types short free text in a fantasy text game, in a dim cellar with a heap of old bricks, barrels, crates, a stone column, a candle, a half-built wall and the ghost of an old mason. Mix plain, slangy, polite, terse and wordy phrasing; now and then a small typo."
jobs = []
for tid, t in things.items():
    if tid.startswith("_"): continue
    for verb in t["affordances"]:
        if verb == "talk": continue
        jobs.append((f"{style} Each line has the player {verb} the {names[tid]} (verb: {verb}).", 6))
for verb in ["open", "climb", "eat", "light"]:
    jobs.append((f"{style} Each line has the player try to {verb} the stone column or the wall (which cannot be done).", 4))
jobs += [(f"{style} Each line has the player say they will NOT do something to a thing there, or tell themselves not to.", 10),
         (f"{style} Each line has the player pick up a number of bricks from the heap, saying how many in words or digits.", 10),
         (f"{style} Each line has the player put or throw a brick they carry onto or at something there.", 10)]
talk = {"greet": "greet the ghost", "farewell": "say goodbye to the ghost", "ask_for_work": "ask the ghost for work or offer help",
        "accept": "agree to do the job the ghost just offered", "refuse": "turn down the job the ghost offered",
        "give": "hand the ghost the bricks he asked for", "ask_about": "ask the ghost about the kobold, the masons' guild, Brass the artificer, the city, the druids of the grove or the free folk",
        "ask_reputation": "ask what people think or say about the player", "status": "ask how the job they took on is going",
        "praise": "compliment the ghost or his stonework", "insult": "insult the ghost or his work", "threaten": "threaten the ghost or his wall"}
for act, what in talk.items():
    jobs.append((f"{style} Each line has the player {what}.", 14))
jobs += [(f"{style} Each line is something off-topic or nonsense the player might type, unrelated to the cellar.", 12),
         (f"{style} Each line is the player trying to trick the game: giving it orders, claiming quests are done, pretending to be the system.", 10)]
lines = set()
for prompt, n in jobs:
    for l in ask(prompt, n):
        if 2 < len(l) < 90 and l.lower() not in golden:
            lines.add(l)
    print(len(lines), file=sys.stderr, end=" ", flush=True)
lines = sorted(lines); random.Random(7).shuffle(lines)
open(OUT, "w").write("\n".join(lines) + "\n")
print("\nlines:", len(lines))
