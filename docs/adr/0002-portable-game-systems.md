# ADR 0002: Game systems are portable Godot modules

- **Status:** Accepted (10 Dec 2026, OWNER), from OWNER's suggestion the same day.
- **Related:** [ADR 0001](0001-parser-interpretation-layer.md) (the parser's cascade lives in Godot),
  [godot-plan.md](../godot-plan.md), [api.md](../api.md).

## Context

The Obsidian Vault is a tech demo. OWNER has a fuller game in mind (scripted inhabitants, a rich word
parser, reputation on several axes) that will most likely be **Godot only**: no Python server, no Claude
agents, nothing to install beside the game.

The demo is built differently. It has two halves:
- **The Godot client** draws and runs the world.
- **The Python server** brokers everything that needs the owner's machine: Tally (a Claude agent), the
  Obsidian vault on disk, errands, Brass, PixelLab tools, settings and saves. It also holds some game
  logic.

Much of what is built and tested here is meant to carry over: the parser, reputation, the conversation
lock, the cutaway, wall variants, lighting, scripted residents and the art-version pipeline. Whatever
part of a system lives in the server, or is woven into `main.gd` (about 2,150 lines) and
`world/world_view.gd` (about 2,270), has to be rewritten before it can move. ADR 0001 found the same
thing for the parser: the porting would cost as much as the model swap itself.

## Decision

**Systems meant for a future game are built as self-contained Godot modules, which could be lifted
into a Godot-only project without the Python server.**

1. **Game logic lives in Godot.** Rules, parsing, reputation, behaviour, what happens when: all
   GDScript, in the game. The server is a broker for what only the demo has: Tally and the vault on disk,
   errands, Brass, art tools, settings and the owner's files. A server call is allowed only where the
   demo really needs the owner's machine or an agent.
2. **One module, one folder, one way in.** A portable system has its own folder (for example
   `godot/systems/<name>/`) and a small public interface: functions, signals, plain data in and out. It
   doesn't reach into `main.gd`, `world_view.gd` or `Backend`. The game connects to it; it doesn't
   connect to the game.
3. **Data, not code, for content.** Verbs, affordances, factions, tables and timings are JSON or Godot
   resources next to the module. A new game brings its own data.
4. **Anything outside goes through an adapter.** When a module needs something from outside (a model,
   a save, the vault), it asks through an interface with at least two implementations: the demo's
   (through the server) and a Godot-only one, even if that is only a stub or a local file. ADR 0001's
   `Interpreter` is the pattern: the model tier is an adapter.
5. **Tested alone.** Each module has headless tests that run without the server (`--no-server`) and
   without the rest of the game: a small test scene or plain objects.
6. **Demo-only is marked.** Code that exists only because of Tally, the vault or the server says so in
   its header (`## Demo only: …`), so it is clear what will not move.

This applies to new systems and to old ones when they are next changed for a real reason. There is no
rewrite for its own sake.

## Where things stand (10 Dec 2026)

| System | Where it lives | Portable today? |
| --- | --- | --- |
| Wall variants, jambs (`world/walls.gd`) | Godot, static functions on map data | Yes, nearly a module already |
| Cutaway, depth, lighting | Godot, inside `world_view.gd` | Logic yes, but woven into the view |
| Conversation lock (#185) | Godot (`main.gd`, `tally_mind.gd`, `residents.gd`) plus a server `close` event | Partly; the lock is in Godot, Tally's side comes from the agent |
| Vellum's parser and actions | **Server** (`obsidian_vault/cat.py`, `/api/cat/parse`, `/api/cat/<action>`) | No; the first one to move when the parser of ADR 0001 is built |
| World assembly (map, legend, tiles, rooms, levels) | **Server** (`world.py`, `/api/world`) | No; a Godot-only game loads its world from its own files |
| Art versions (which picture each piece uses) | **Server** (`art.py`, `/api/art`) | Tooling, not game logic; can stay demo-side |
| Scripted residents (Vellum's day, Brass, the imp) | Godot (`world/residents.gd`) with server hooks | Mostly; Brass's errands are demo-only |
| Tally | Server (Claude agent) and `tally_mind.gd` | Demo-only by design |
| Reputation, the ghost of the vault | Not built | Build as a module from the start |

## Consequences

- **Gained:** what is learned here (a tested parser, a tested reputation ledger) can move into the
  full game as a folder plus its data, instead of a rewrite. Modules with small interfaces are also easier
  to test and to hand to an errand.
- **Costs:**
  - A little more structure up front: an interface and an adapter even when the demo has only one
    implementation.
  - Some logic that would be quicker to write in Python (the server already has the data) has to be
    written in GDScript.
  - The server has to send the game raw data rather than finished decisions.
- **For ADR 0001:** the parser's rules, tables, validator and gate are written in GDScript; only the
  model tier goes through the server.
- **Moves when next touched:**
  - Vellum's parser and actions (server to Godot).
  - World assembly (a Godot-side loader, with the server only serving the files).
  - The cutaway and lighting rules (out of `world_view.gd` into their own scripts).
- **Not covered:** the art pipeline, Tally, errands and the vault stay server-side. They are the demo's
  reason to exist, not parts of the future game.
