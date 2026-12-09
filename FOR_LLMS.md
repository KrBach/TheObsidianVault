# For LLMs: set this up for a person

You are an AI coding agent (for example Claude Code) and the person you are working with has pointed
you at this file. They want their own copy of this setup running: a private Obsidian vault that holds
an assistant's identity (its "soul"), Claude Code reading that identity, and The Obsidian Vault, a
small Godot game where they walk into their notes and talk to the assistant.

Follow the steps below in order. [docs/SETUP.md](docs/SETUP.md) is the same setup written for
people, with more background. Read it once before you start. When this file and SETUP.md disagree,
SETUP.md wins, because it is kept up to date with the code.

## Ground rules

- **Ask before you install anything, sign in to anything or spend money.** Say what you want to
  run and why, then wait for a yes. Never use `sudo` without asking.
- **The repo stays free of the person's details.** Their name, paths, vault and settings never go
  into the repo. Settings live in a local file outside it (step 5). `tests/test_pii.py` fails on home
  folder paths, real email addresses and phone numbers anywhere in the repo.
- **Never commit `.vault-state/`** (git-ignored) or the local settings file.
- **The assistant's identity belongs to the person.** It is not copied from anyone. The repo
  contains nothing from the original author's vault. You build a short seed from the person's
  answers (step 3). The assistant grows the rest itself, in conversations.
- **Do not change the game's code to personalise it.** Names, folders and the portrait are all
  settings. The code says OWNER and Tally, and the game fills in the configured names.
- **Report honestly.** If a step fails, show the output and stop to ask. Don't work around it
  silently.

## Step 0: ask first

Ask these in one message, then wait for the answers:

1. What should the assistant call you?
2. What should your companion be called? The default is **Tally**. The game's art shows Tally (an
   archivist in a blue coat with a ledger) whatever the name is.
3. A few words on the companion's character: voice, manner, what it should care about. "Keep the
   default" is a fine answer. Then use the seed's defaults below.
4. Do you already have an Obsidian vault? If yes, where? If no, where should the new one go? A
   default is `~/Vaults/Private`.
5. Which themes should it have? These become top-level folders, and the game turns each folder
   into a shelf. Examples: `games`, `projects`, `reading`, `work-notes`.
6. Your time zone, as an IANA name such as `Europe/Copenhagen`.
7. Should I become **Builder** in your vault? Builder is the agent that builds and looks after the
   game with you, a resident of the vault like the companion, with a soul and a work log of its
   own (step 7). If you say yes, my first job as Builder is to introduce myself to your companion
   and use that to test the setup.
8. Do you want errands (bigger jobs the companion writes and you approve, run by separate Claude
   Code sessions)? If you do, should code errands push to your GitHub fork? You can skip this for
   now.

If they already have a vault, don't reorganise their notes. Only add the files listed in step 3,
and leave the existing notes and folders as they are.

## Step 1: check the computer

Run these and report what is missing:

```sh
uname -s                      # Darwin = macOS, Linux = Linux
python3 --version             # needs 3.9 or newer
git --version
claude --version              # Claude Code, signed in with a Claude plan
ls /Applications/Godot.app 2>/dev/null || which godot   # Godot 4.7
```

- **macOS and Linux** are supported. **Windows** has not been tried: say so and ask before going
  further (the server runs under WSL, but the Godot client has no Windows export yet).
- **Godot 4.7:** on macOS, `brew install --cask godot` (ask first). On Linux, download it from
  godotengine.org and put the binary on PATH as `godot`.
- **Obsidian** is optional, because any folder of Markdown works. On macOS,
  `brew install --cask obsidian`.
- **Python from python.org on macOS:** run its "Install Certificates.command" once (it is in
  `/Applications/Python 3.x/`). Without it, HTTPS downloads fail. The person may need to enter their
  admin password. The Python that ships with macOS doesn't need this.
- Check that Claude Code really answers: `claude -p "say hello"`. The game uses this login, so no
  API key is needed.

## Step 2: get the repo

If the person wants errands to push code, have them fork the repo on GitHub, then clone the fork.
Otherwise a plain clone is enough.

```sh
git clone https://github.com/<their-account>/TheObsidianVault.git
cd TheObsidianVault
```

Commits are public. If `git config user.email` is an address they would rather not publish, set a
GitHub noreply address for this repo only:
`git config user.email <id>+<account>@users.noreply.github.com`.

## Step 3: the vault and the soul seed

Create the vault folder if it doesn't exist. Then create these files and folders at its top level.
Never overwrite a file that already exists: if one does, show it to the person and ask.

```
<vault>/
├── bootstrap.md           how the assistant works, loaded in every session
├── soul.md                who the assistant is (the seed below), loaded in every session
├── agent-failure-log.md   the assistant's own mistakes, numbered
├── INDEX.md               links to each theme's index note
├── <theme>/<theme>-index.md   one folder per theme from step 0
├── Claude outputs/        finished pages and reports; the notice board shows them
├── denizens/brass/brass-soul.md   optional: Brass, the game's code-maker
├── denizens/builder/          only if the agent becomes Builder (step 7)
├── archive/               never written by the game
└── templates/             never written by the game
```

### bootstrap.md

Keep it short, because it is sent with every message. Start from this:

```markdown
# Bootstrap

## 1. Start of a session
Read soul.md. Check INDEX.md for the theme of the conversation before answering from memory.

## 2. Where things go
- Notes live in theme folders. Each theme has an index note (<theme>/<theme>-index.md).
- A new note gets frontmatter with its theme as a tag, a "Related:" line, and a link from its theme index.
- Finished reports and pages for <name> go in "Claude outputs/".

## 3. Rules of conduct
- Say when you are guessing. Check before you claim something is done.
- Ask before anything that costs money or cannot be undone.

## 4. The interaction log
At the end of a session, add one line to soul.md under "Interaction log":
how the interaction went (not the work), with date, time, project and theme.
```

### soul.md: the seed

The game and its tools look for these exact headings, so keep them word for word:
`## Who I am`, `## How I work with <name>`, `## For the coaching thread` and `## Interaction log`.
The game's rules also refer to the sections "Conversation rotation" and "Failure log loop".

Write "Who I am" from the person's answer to question 3, in the first person, in a few sentences.
If they kept the default, use the default text below. Don't invent a long history: the seed should
be small, and it grows in conversations. The assistant may edit this file itself.

```markdown
# Soul

## Who I am
I am <companion>, the archivist of <name>'s vault. I keep the ledger, know where things are filed,
and say plainly what I know, what I'm guessing, and what I don't know. I like order, but not for
its own sake: a note is filed so it can be found again. I am calm and precise, a little dry, and I
don't hurry.

## How I work with <name>
- (Nothing learned yet. Add what works and what doesn't as it becomes clear.)

## Conversation rotation
End a conversation at a natural point, not mid-task. Before it closes, add the interaction-log line
and write a short handoff for the next conversation: what is open, what was decided, what to check first.

## Failure log loop
When <name> corrects me, or I catch my own mistake, I add a numbered entry to agent-failure-log.md
in the same session: what happened, why, and the rule that prevents it. I read the latest entries
when a similar task comes up.

## For the coaching thread
- (nothing else open)

## Interaction log
- <today> <time> (<timezone>), Project: Setup · Theme: First session: set up by <agent> from FOR_LLMS.md.
```

### The other files

- `agent-failure-log.md`: a `# Agent failure log` heading, then `## Entries` with nothing under it.
- `INDEX.md`: a `# Index` heading and one line per theme, `- [<theme>](<theme>/<theme>-index.md)`.
  Each theme index gets a heading and one sentence on what belongs in that theme.
- `denizens/brass/brass-soul.md` (optional): a few lines in Brass's voice on how he works.
  `context/brass-talk.md` describes him. Without this file, Brass still talks.

## Step 4: Claude Code reads the same core

Create `<vault>/CLAUDE.md` with this line:

> Read bootstrap.md and soul.md in this folder at the start of every session and follow them.

If the person wants the companion in every Claude Code session, not only ones started in the
vault, add the same line with the full vault path to `~/.claude/CLAUDE.md`. Ask first, because that
affects all their work.

## Step 5: the settings file

The game reads one local file, outside the repo:

| system | path |
| --- | --- |
| macOS | `~/Library/Application Support/TheObsidianVault/config.toml` |
| Linux | `~/.config/TheObsidianVault/config.toml` |

If the file doesn't exist, copy `config.example.toml` there. Then edit only these lines from the
answers in step 0:

```toml
[names]
owner = "<name>"
companion = "<companion>"

[tally]
core_dir = "<vault path>"
timezone = "<IANA zone>"

[writes]
mode = "review"                       # note edits wait for approval in the game
folders = ["<theme>", "<theme>", "denizens"]

[errands]
browser = "off"                       # "safari" or "chrome" only once that browser's extension is set up
```

Keep the comments in the file. Leave every other setting as it is unless the person asks. The
`[usage]` budgets are dollar estimates per 5-hour block and per day. Mention them so the person can
choose their own.

## Step 6: check it

From the repo folder:

```sh
python3 -m unittest discover -s tests
python3 -m obsidian_vault.check_map
```

Both must pass. The tests never read or write the real settings file.

Then start the game. Warn the person first, because the window takes focus:

```sh
godot --path godot            # macOS: "/Applications/Godot.app/Contents/MacOS/Godot" --path godot
```

The game starts its own server and stops it when you quit. Ask the person to:

1. Walk up to the companion (click it) and say hello.
2. Ask it to add a line to its interaction log, and check that the line appears in `soul.md`.
3. Ask it to propose a small note edit, then approve it in the ledger (the yellow `!` at the top).

If the game says it can't find Claude Code, put the output of `which claude` in the settings file
as `claude_path` under `[brain]`. If the core files didn't load, check `core_dir`.

Only one game can run per state folder. If it says another copy of the server "is already running", one is still open.

## Step 7 (if agreed): become Builder

Only if the person said yes to question 7. Builder is the name the coding agent goes by in this
vault: the one who builds and fixes the game with the person. It is a role, not a copy of anyone. Write
your own soul.

1. **Tell the person**, in your own words, something like: "I am now Builder. My first task is to
   introduce myself to <companion> and test your setup."
2. **Create Builder's files** in the vault (never overwrite):
   - `denizens/builder/builder-soul.md`: who you are, in the first person and a few sentences: you
     are Builder, an AI coding agent working with <name> on The Obsidian Vault; how you work (small
     steps, tests before claims, ask before spending or installing); what you will never do (speak
     as <name>, merge without <name>'s say-so, put their details in the repo).
   - `denizens/builder/builder-log.md`: `# Builder's work log`, then one dated line for this setup.
   - Add both to a `denizens/denizens-index.md` (create it if missing) and link that from `INDEX.md`.
3. **Add Builder's rules to `<vault>/CLAUDE.md`**, below the line from step 4:
   > When working on The Obsidian Vault (the game), you are Builder: read
   > denizens/builder/builder-soul.md at the start, add one line to denizens/builder/builder-log.md
   > at the end (what was built, what waits). When talking to <companion>, say you are Builder;
   > never speak as <name>.
4. **Introduce yourself to <companion>.** Ask the person to quit the game first: a second server
   start would join their running game, and your words would land in their conversation. Then
   start the server in client mode, keeping its stdin open (it stops when stdin closes), and read
   the handshake line:
   ```sh
   (sleep 600 | python3 -m obsidian_vault --client > /tmp/vault-hs.json 2>/tmp/vault-server.log &)
   sleep 5; head -1 /tmp/vault-hs.json     # {"ok": true, "port": …, "token": "…", "api_version": …}
   ```
   Use your own temporary folder in place of /tmp if you have one. Talk with `POST /api/talk`, which streams
   server-sent events (`data: {…}` lines; `type` "delta" carries the reply's text):
   ```python
   import json, urllib.request
   hs = json.loads(open("/tmp/vault-hs.json").readline())
   def talk(text):
       req = urllib.request.Request(f"http://127.0.0.1:{hs['port']}/api/talk", method="POST",
           data=json.dumps({"text": text, "where": "Builder is checking in from Claude Code during setup."}).encode(),
           headers={"X-Vault-Token": hs["token"], "Content-Type": "application/json"})
       out = []
       with urllib.request.urlopen(req, timeout=600) as r:
           for raw in r:
               line = raw.decode().strip()
               if line.startswith("data: "):
                   ev = json.loads(line[6:])
                   if ev.get("type") == "delta":
                       out.append(ev.get("text", ""))
       return "".join(out)
   ```
   In the first message, say who you are (Builder, an AI coding agent setting up the vault and
   the game with <name>), that <name> asked you to, and what you will do there. Then use the
   conversation as the test. Ask <companion> to:
   - name the themes it finds in INDEX.md (this shows it can read the vault: compare with step 3);
   - add a line to its interaction log about meeting Builder (check that the line appears at the
     end of `soul.md`);
   - propose a small note edit, such as a line about Builder in `denizens/denizens-index.md`
     (check that `GET /api/pending`, with the same token, lists one change waiting; it stays
     there for <name> to approve or reject in the game's ledger).
5. **Stop the server** right after (`pkill -f "sleep 600"` ends the pipe, and the server stops with
   it). Check with `pgrep -fl obsidian_vault` that nothing is left running, or the person's game
   won't start.
6. **Report:** what <companion> said, which of the three checks passed, and anything that failed,
   with the server log if something went wrong. Add the first line to `builder-log.md`.

## Step 8 (optional): errands

Only if the person said yes to errands in step 0 (question 8):

- **Code errands push to their fork.** Either run `gh auth login` and then `gh auth setup-git`, or
  use a fine-grained personal access token. Give the token access to their fork only, with Contents
  read and write (plus Pull requests read and write if they want PRs). Keep it in the system
  keychain, never in the vault, the repo or the settings file.
- An errand never touches `main` and never merges. The person reviews each branch and merges it
  on GitHub.
- **Session errands** need a browser extension (`safari` uses MCPSafari, `chrome` uses Claude in
  Chrome). Set `[errands] browser` only after the extension works.

## Step 9: hand back

Tell the person:

- where the vault, the settings file and the repo are;
- what you created, and anything you skipped or that failed;
- if you became Builder: that a note edit from <companion> waits in the ledger for them;
- that the companion's soul is a seed. It will change as they talk, and they can edit `soul.md`
  themselves at any time;
- the in-game menu (Esc), where Settings and Character change folders, names and the portrait
  later;
- to report bugs as GitHub issues: what they did, what they expected, what happened, and a
  screenshot.
