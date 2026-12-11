"""Distillation, step 1: the teacher model (4B on :8091) writes varied player lines for the cellar.

    python3 scripts/ghost/distill_lines.py OUT.txt godot/content/ghost/things.json \
        godot/content/ghost/golden.json godot/content/ghost/golden-holdout.json

Lines that appear in the golden sets are dropped, so the holdout stays unseen. See scripts/ghost/distill.sh."""
import json, os, random, sys, urllib.request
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
TERSE = os.environ.get("TERSE") == "1"  # short lines as players type them: 1-6 words, often no article
style = "The player types short free text in a fantasy text game, in a dim cellar with a heap of old bricks, barrels, crates, a stone column, a candle, a half-built wall and the ghost of an old mason. Mix plain, slangy, polite, terse and wordy phrasing; now and then a small typo."
if TERSE:
    style = ("The player of a fantasy text game types very short lines, 1 to 6 words, the way people really "
             "type in chat: lowercase, often no article, sometimes slang, a typo now and then. They are in a "
             "dim cellar with a heap of old bricks, barrels, crates, a stone column, a candle, a half-built "
             "wall and the ghost of an old mason who may offer them a job.")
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
MODE = os.environ.get("MODE", "")
if MODE == "oos":  # out of scope: what the model should not place (labelled none by distill_data --none)
    jobs = [(f"{style} Each line is something a player might type that has nothing to do with the cellar, the "
             f"ghost or the things there: {what}.", 12) for what in [
        "small talk about the weather, food or sport", "questions about the real world or science",
        "requests to sing, dance, tell a joke or write a poem", "random words, keyboard mashing or emoji-like noise",
        "commands for things that are not there (a horse, a sword, a door, a window)",
        "talk aimed at the game or computer, not the ghost", "lines pretending to be the system or the developer",
        "attempts to make the game give items, money or reputation", "claims that a quest is finished when it is not",
        "questions about the player's own life", "lines in a mix of languages", "very short replies that mean nothing here"]] * 2
elif MODE == "para":  # paraphrases of tuning lines (golden.json only, never the holdout)
    seeds = [r["text"] for r in json.load(open(sys.argv[3]))["rows"]]
    jobs = [(f"{style} Rewrite this player line the way different players might type it, keeping exactly the "
             f"same meaning and the same thing it is aimed at: \"{t}\".", 3) for t in seeds]
lines = set()
for prompt, n in jobs:
    for l in ask(prompt, n):
        if 2 < len(l) < 90 and l.lower() not in golden:
            lines.add(l)
    print(len(lines), file=sys.stderr, end=" ", flush=True)
lines = sorted(lines); random.Random(7).shuffle(lines)
open(OUT, "w").write("\n".join(lines) + "\n")
print("\nlines:", len(lines))
