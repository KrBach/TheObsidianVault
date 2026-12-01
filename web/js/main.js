import { GlyphRenderer } from "./renderer.js";
import { IsoRenderer } from "./iso.js";
import { stepZoom } from "./view.js";
import { Portrait } from "./portrait.js";
import { talk, resetConversation } from "./talk.js";
import { renderMarkdown } from "./markdown.js";
import * as ledger from "./ledger.js";
import * as board from "./board.js";
import { login, logout } from "./login.js";
import { names, setNames, fill, fillPage } from "./names.js";
import * as character from "./character.js";
import { createDenizens } from "./denizens.js";
import { createAmbient } from "./ambient.js";
import * as voice from "./voice.js";
import * as settings from "./settings.js";
import { taken, freeSpots, besideFree } from "./seats.js";
import { GROUND, stairAt as stairOn, stairsToward, land } from "./levels.js";
import { initTestRoom } from "./testroom.js";

// The isometric renderer, once the world has loaded (the test room draws with it).
let isoRenderer = null;
const testRoom = initTestRoom(() => isoRenderer);

window.vaultStarted = true; // the scripts loaded; the door may still be closed

const $ = (id) => document.getElementById(id);
const logEl = $("log"), form = $("talk"), input = $("say");

const SHELF_COLOURS = ["#c98a5a", "#7fb07a", "#c0a050", "#6a9ad0", "#b07ac0", "#d07070", "#70c0c0", "#a0a0a0"];

let portraits = null;
const bottom = document.getElementById("bottom");

const state = {
  world: null,
  // level: which floor of the vault (0 the ground floor, -1 the cellar); the stairs change it
  player: { kind: "player", x: 0, y: 0, level: 0, rx: 0, ry: 0 },
  tally: { kind: "tally", x: 0, y: 0, level: 0, rx: 0, ry: 0, alpha: 1, state: "idle", stateSince: 0 },
  path: [], // queued steps from a click
  onArrive: null, // what to do when the path ends
  view: "iso",
  talking: false,
  busy: false,
  shelfAt: new Map(), // "x,y" -> shelf info
  role: "owner", // or "guest": Tally keeps OWNER's things closed
};
const isGuest = () => state.role === "guest";
const who = () => (isGuest() ? "Guest" : names.owner);
const forOwner = (what) => log(`The ${what} is OWNER's. It stays closed for guests.`);

// ---------- log ----------

function log(text, cls = "sys") {
  text = fill(text);
  // Repeats (bumping the same candle five times) fold into one line with a count.
  const last = logEl.lastElementChild;
  if (last && last.className === cls && last.dataset.text === text) {
    last.dataset.count = String(Number(last.dataset.count || 1) + 1);
    last.textContent = `${text} (x${last.dataset.count})`;
    return last;
  }
  const div = document.createElement("div");
  div.dataset.text = text;
  div.className = cls;
  div.textContent = text;
  logEl.appendChild(div);
  logEl.scrollTop = logEl.scrollHeight;
  return div;
}

function logLine(who, cls) {
  const div = document.createElement("div");
  div.className = cls;
  const name = document.createElement("span");
  name.className = "who";
  name.textContent = `${fill(who)}: `;
  const body = document.createElement("span");
  div.append(name, body);
  logEl.appendChild(div);
  logEl.scrollTop = logEl.scrollHeight;
  return body;
}

// ---------- world ----------

// ---------- levels ----------
// Levels are separate maps (world.levels; the top-level map is the ground floor, level 0). Only the
// owner's level is drawn: state.world.map, .rooms and .lighting are that level's (showLevel). tileAt and
// roomAt read the level in ctxLevel unless given one; withLevel(n, fn) runs fn as if on level n, which is
// how Tally's walking and resting work out their own level. Stepping onto stairs (world.stairs) takes
// the owner and Tally to the landing on the other level. Vellum, the imp and Brass stay on the ground
// floor for now: their scripts get a tileAt bound to level 0 and they are drawn only there.
let ctxLevel = GROUND;
const levelOf = (e) => e?.level || GROUND;
function withLevel(n, fn) {
  const was = ctxLevel;
  ctxLevel = n || GROUND;
  try { return fn(); } finally { ctxLevel = was; }
}
const floorOf = (n = ctxLevel) => state.world.floors?.[n] || state.world.floors?.[GROUND] || state.world;
const stairAt = (x, y, level) => stairOn(state.world.stairs, x, y, level);

// Every level's map, rooms and lighting, from the world the server sent (on boot and on a reload).
function setFloors(fresh) {
  const w = state.world;
  w.stairs = fresh.stairs || [];
  w.floors = { [GROUND]: { level: GROUND, name: "the ground floor", map: fresh.map, rooms: fresh.rooms || w.rooms, lighting: fresh.lighting || w.lighting } };
  for (const lv of fresh.levels || []) {
    w.floors[lv.level] = { level: lv.level, name: lv.name || `level ${lv.level}`, map: lv.map, rooms: lv.rooms || [], lighting: lv.lighting || w.floors[GROUND].lighting };
  }
}

// Draw (and walk) level n: swap the shown map, rooms and lighting, and tell the renderers.
function showLevel(n) {
  const w = state.world, f = floorOf(n);
  w.shown = f === w.floors[n] ? n : GROUND;
  ctxLevel = w.shown;
  w.map = f.map; w.rooms = f.rooms; w.lighting = f.lighting;
  w.life = w.shown === GROUND ? state.life : null; // ripples and guttering candles are ground-floor life
  labelShelves();
  for (const r of Object.values(window.vault?.renderers || {})) {
    if (r.findLights) r.lights = r.findLights();
    r.lightGrid = null; r.order = null; r.cam = null; r.hover = null;
  }
}

// Down (or up) the stairs: to the landing on the other level. For the owner the view goes with them.
function takeStairs(e, flight) {
  const up = land(e, flight) === "up";
  if (e === state.player) {
    state.path = []; state.onArrive = null;
    if (state.talking) stopTalking(true);
    showLevel(e.level);
    log(`You go ${up ? "up" : "down"} the stairs.`, "action");
    const room = roomAt(e.x, e.y);
    if (room) {
      const seen = (state.announced ||= {});
      if (!seen[room.name]) { log(room.name, "room-name"); if (room.desc) log(room.desc); }
      seen[room.name] = performance.now();
    }
    if (levelOf(state.tally) === e.level && state.tally.doing?.kind !== "follow") log(`Tally is here, ${tallyNow()}.`, "action");
  } else if (e === state.tally) {
    const p = state.player;
    if (levelOf(p) === flight.level && roomAt(flight.at[0], flight.at[1], flight.level) === roomAt(p.x, p.y)) log(`Tally goes ${up ? "up" : "down"} the stairs.`, "action");
    else if (levelOf(p) === e.level) log(`Tally comes ${up ? "up" : "down"} the stairs.`, "action");
  }
}

const tileAt = (x, y, level = ctxLevel) => {
  const { legend, tiles } = state.world, map = floorOf(level).map;
  const ch = map[y]?.[x];
  return ch === undefined ? null : { ch, id: legend[ch], def: tiles[legend[ch]] };
};

function roomAt(x, y, level = ctxLevel) {
  return (floorOf(level).rooms || []).find(({ rect: [rx, ry, w, h] }) => x >= rx && x < rx + w && y >= ry && y < ry + h);
}

// Group neighbouring shelf cells into shelves and label them with the vault's theme folders.
// For the owner the server has already matched shelves to the real vault (vault_rooms.py):
// Library shelves are theme folders, Archive stretches are the files in archive/.
function labelShelves() {
  const { map, shelves, vault_shelves: real } = state.world;
  state.shelfAt = new Map();
  const seen = new Set();
  if (real) for (const [key, i] of Object.entries(real.at)) { state.shelfAt.set(key, real.shelves[i]); seen.add(key); }
  const themes = shelves.filter((s) => !["archive", "templates"].includes(s.name) && !/output/i.test(s.name));
  const archive = shelves.find((s) => s.name === "archive");
  const outputs = shelves.find((s) => /output/i.test(s.name));
  let n = 0;
  for (let y = 0; y < map.length; y++) {
    for (let x = 0; x < map[y].length; x++) {
      const ch = map[y][x];
      if (ch !== "S" && ch !== "A") continue;
      if (seen.has(`${x},${y}`)) continue;
      // flood along the row: shelves are horizontal runs
      let info;
      if (ch === "S" && roomAt(x, y)?.id === "scriptorium") {
        // the Scriptorium's shelves hold what has been written up
        info = outputs ? { label: outputs.name, notes: outputs.notes, colour: "#8a6a3a" } : { label: "finished pages", notes: 0, colour: "#8a6a3a" };
      } else if (ch === "S") {
        const theme = themes[n];
        info = theme
          ? { label: theme.name, notes: theme.notes, colour: SHELF_COLOURS[n % SHELF_COLOURS.length] }
          : { label: "an empty shelf", notes: 0, colour: "#4a3a3a" };
        n++;
      } else {
        info = archive ? { label: "archive", notes: archive.notes } : { label: "archive", notes: 0 };
      }
      for (let xx = x; map[y][xx] === ch; xx++) {
        seen.add(`${xx},${y}`);
        state.shelfAt.set(`${xx},${y}`, info);
      }
    }
  }
  state.world.shelfColour = (x, y) => state.shelfAt.get(`${x},${y}`)?.colour;
}

function describe(x, y) {
  const t = tileAt(x, y);
  if (!t || !t.def) return null;
  if (t.id === "shelf" || t.id === "archive_shelf") {
    const s = state.shelfAt.get(`${x},${y}`);
    if (!s) return t.def.name;
    const head = s.notes ? `${t.def.name}: ${s.label} (${s.notes} notes)` : s.kb ? `${t.def.name}: ${s.label} (${s.kb} KB)` : `${t.def.name}: ${s.label}`;
    return s.list?.length ? `${head}. On it: ${listText(s.list)}.` : head;
  }
  if (t.id === "graph_node") {
    const n = state.world.graph?.nodes?.[`${x},${y}`];
    if (n) return `A note: ${n.name}.${n.links.length ? ` Linked with ${listText(n.links)}.` : " No links to the other notes here."}`;
  }
  const name = t.def.name[0].toUpperCase() + t.def.name.slice(1);
  return t.def.desc ? `${name}. ${t.def.desc}` : name;
}

const LIST_MAX = 25;
const listText = (xs) => (xs.length > LIST_MAX ? `${xs.slice(0, LIST_MAX).join(", ")} and ${xs.length - LIST_MAX} more` : xs.join(", "));

// The vault changed (a note added, a theme folder made): fetch the rooms again, quietly.
// Checked every minute while the tab is visible; the stamp is a cheap fingerprint (vault_rooms.stamp).
async function refreshVaultRooms() {
  if (isGuest() || !state.world?.vault_stamp || document.hidden) return;
  try {
    const { stamp } = await (await fetch("/api/vault/stamp")).json();
    if (!stamp || stamp === state.world.vault_stamp) return;
    const fresh = await (await fetch("/api/world")).json();
    const w = state.world;
    Object.assign(w, { vault_shelves: fresh.vault_shelves, graph: fresh.graph, vault_stamp: fresh.vault_stamp });
    setFloors(fresh);
    showLevel(w.shown || GROUND);
  } catch (_) { /* the server is down; the next check tries again */ }
}
setInterval(refreshVaultRooms, 60000);

// Close enough to talk: next to Tally, or across the desk.
const TALK_RANGE = 2;
function inTalkRange(a, b) {
  return Math.max(Math.abs(a.x - b.x), Math.abs(a.y - b.y)) <= TALK_RANGE;
}

function talkSpots() {
  const spots = [];
  for (let dy = -TALK_RANGE; dy <= TALK_RANGE; dy++) {
    for (let dx = -TALK_RANGE; dx <= TALK_RANGE; dx++) {
      const x = state.tally.x + dx, y = state.tally.y + dy;
      if (walkable(x, y)) spots.push([x, y]);
    }
  }
  return spots;
}

// What you notice looking around a room: its description, the things in it, and who is there.
const PLAIN = new Set(["floor", "floor_glint", "wall", "door", "doorway"]);
function lookAround(room) {
  if (!room) return log("A passage between rooms. Bare stone, and the hum of the vault.");
  log(room.name, "room-name");
  if (room.desc) log(room.desc);
  const [rx, ry, w, h] = room.rect;
  const things = new Map();
  for (let y = ry; y < ry + h; y++) for (let x = rx; x < rx + w; x++) {
    const t = tileAt(x, y);
    if (!t?.def || PLAIN.has(t.id)) continue;
    const label = t.id.includes("shelf") && state.shelfAt.get(`${x},${y}`)?.label;
    const name = label ? `a shelf of ${label}` : /^(the |tally's )/i.test(t.def.name) ? t.def.name : `${/^[aeiou]/i.test(t.def.name) ? "an" : "a"} ${t.def.name}`;
    things.set(name, (things.get(name) || 0) + 1);
  }
  const list = [...things.keys()].slice(0, 14);
  if (list.length) log(`You see ${list.length > 1 ? `${list.slice(0, -1).join(", ")} and ${list.at(-1)}` : list[0]}.`);
  if (levelOf(state.tally) === levelOf(state.player) && roomAt(state.tally.x, state.tally.y) === room) log(`Tally is here, ${tallyNow()}.`, "action");
}

// What Tally is doing, told to the owner (doingText() is the same, told to Tally).
function tallyNow() {
  const t = state.tally, d = t.doing || {};
  if (d.kind === "follow") return "walking with you";
  if (t.path?.length) return d.kind === "go" && d.name ? `on their way, ${d.name}` : "walking";
  if (t.pose) return withLevel(levelOf(t), () => poseText(t));
  if (levelOf(t) === GROUND && t.x === state.world.tally[0] && t.y === state.world.tally[1]) return "at their desk in the Hearth";
  const r = roomAt(t.x, t.y, levelOf(t));
  return `standing in ${r ? r.name : "the vault"}`;
}

function lookAtTally() {
  const t = state.tally;
  log(`Tally: the vault's archivist, in a plain dark coat, ink on their fingers, the ledger under one arm. ` +
    `Tally is ${tallyNow()}.`);
}

// ---------- walking ----------

// The owner walks on the level shown (theirs); Tally is in the way only on the same level.
const sameLevel = () => levelOf(state.tally) === levelOf(state.player);
const walkable = (x, y) => {
  const t = tileAt(x, y, levelOf(state.player));
  return !!(t && t.def && !t.def.solid) && !(sameLevel() && x === state.tally.x && y === state.tally.y);
};

const STEPS4 = [[1, 0], [-1, 0], [0, 1], [0, -1]];

// Shortest path (straight steps) from the player to any of the goal cells.
function findPath(goals) {
  return bfs([state.player.x, state.player.y], goals, walkable);
}

// Shortest path from `start` to any goal, stepping only on cells where passable(x, y).
function bfs(start, goals, passable) {
  const key = (x, y) => `${x},${y}`;
  const goalSet = new Set(goals.map(([x, y]) => key(x, y)));
  if (goalSet.has(key(...start))) return [];
  const prev = new Map([[key(...start), null]]);
  const queue = [start];
  while (queue.length) {
    const [x, y] = queue.shift();
    for (const [dx, dy] of STEPS4) {
      const nx = x + dx, ny = y + dy, k = key(nx, ny);
      if (prev.has(k) || !passable(nx, ny)) continue;
      prev.set(k, [x, y]);
      if (goalSet.has(k)) {
        const path = [];
        for (let c = [nx, ny]; prev.get(key(...c)); c = prev.get(key(...c))) path.unshift(c);
        return path;
      }
      queue.push([nx, ny]);
    }
  }
  return null;
}

const neighbours = (x, y) => STEPS4.map(([dx, dy]) => [x + dx, y + dy]).filter(([nx, ny]) => walkable(nx, ny));

// ---------- furniture and resting ----------
// A piece of furniture says what you can do on it (tiles.json "use": poses sit, lie or walk, and the
// height of its surface). Plain floor takes sit and lie too. Each figure has a pose (null when
// standing); stopping on furniture takes its first pose, and any step clears it.

const FLOOR_REST = new Set(["floor", "floor_glint", "mat", "compass_rose", "papers"]);
const POSE_WORD = { sit: "sitting", lie: "lying", walk: "walking in place" };

// Vellum where it holds a spot of its own (on a lap it shares the sitter's cell, which is not one).
// Seats hold one at a time (seats.js): nobody settles on the cat, and the cat settles on nobody.
// The cat lives on the ground floor: on any other level it holds no seat.
const catSpot = (level = ctxLevel) => { const c = state.denizens?.cat; return c && !c.lap && level === GROUND ? c : null; };

function useAt(x, y) {
  const t = tileAt(x, y);
  return t?.def?.use ? t : null;
}

function canPose(x, y, how) {
  const t = tileAt(x, y);
  if (!t?.def) return false;
  if (t.def.use) return t.def.use.poses.includes(how);
  return how !== "walk" && FLOOR_REST.has(t.id);
}

function poseOn(x, y, how) {
  const t = tileAt(x, y);
  return { how, h: t?.def?.use ? t.def.use.h || 0 : 0, floor: !t?.def?.use };
}

function restPlace(x, y) {
  const spot = (state.world.spots || []).find((s) => s.at[0] === x && s.at[1] === y && (s.level || 0) === ctxLevel);
  const t = tileAt(x, y);
  const room = roomAt(x, y);
  if (t?.def?.use) return spot ? spot.name : `on a ${t.def.name} in ${room ? room.name : "the vault"}`;
  return `on the floor ${spot ? spot.name.replace(/^(at|in|on|by|among|along|sorting) /, "$1 ") : `in ${room ? room.name : "the vault"}`}`;
}

// A figure's exact tile and level for Tally's game-state line: "at (29,11), level 0 (the ground floor)".
// Tally asked for it (building talk: "put the pillar here" needs the tile, not just the room).
function tileText(e) {
  const n = levelOf(e);
  return `at (${e.x},${e.y}), level ${n} (${floorOf(n).name || `level ${n}`})`;
}

// How far the owner is from Tally, in steps (8-way), or that they are on another level.
function apartText(a, b) {
  if (levelOf(a) !== levelOf(b)) return levelOf(a) > levelOf(b) ? "upstairs from you" : "downstairs from you";
  const d = Math.max(Math.abs(a.x - b.x), Math.abs(a.y - b.y));
  return d <= 1 ? "next to you" : `${d} steps from you`;
}

function poseText(e) {
  return e.pose ? `${POSE_WORD[e.pose.how]} ${restPlace(e.x, e.y)}` : "";
}

// Tiles where a pose fits, optionally of one furniture kind ("floor" for bare floor).
function restTiles(how, item = "") {
  const out = [], map = floorOf().map;
  for (let y = 0; y < map.length; y++) for (let x = 0; x < map[y].length; x++) {
    const t = tileAt(x, y);
    if (!t?.def || !canPose(x, y, how)) continue;
    const match = item === "floor" ? !t.def.use : item ? t.id.startsWith(item) : !!t.def.use;
    if (!match) continue;
    out.push([x, y]);
  }
  return out;
}

function setPose(e, how) {
  const before = e.pose;
  e.pose = how ? poseOn(e.x, e.y, how) : null;
  e.poseAt = `${e.x},${e.y}`;
  if (e === state.player) {
    if (how) log(`You ${how === "walk" ? "step onto the belt and walk, going nowhere" : how === "lie" ? "lie down" : "sit down"} ${restPlace(e.x, e.y)}.`, "action");
    else if (before) log("You get up.", "action");
  }
}

// the owner's keys: x to sit (here, or the nearest seat), z to lie down; again to get up.
function restKey(how) {
  const p = state.player;
  if (state.path.length) return;
  if (p.pose) { p.declined = `${p.x},${p.y}`; return setPose(p, null); }
  const others = [sameLevel() ? state.tally : null, catSpot()];
  const catHere = taken(p.x, p.y, others);
  if (!catHere && canPose(p.x, p.y, how)) return setPose(p, how);
  const tile = tileAt(p.x, p.y);
  if (!catHere && tile?.def?.use && how === "sit" && tile.def.use.poses[0]) return setPose(p, tile.def.use.poses[0]);
  let path = findPath(freeSpots(restTiles(how), others));
  if ((path === null || path.length > 12) && catHere) { // the cat has this one: the floor beside it
    const beside = besideFree([p.x, p.y], (x, y) => canPose(x, y, how) && walkable(x, y), others);
    path = beside ? findPath([beside]) : null;
  }
  if (path === null || path.length > 12) return log(how === "lie" ? "There is nowhere to lie down here." : "There is nowhere to sit here.");
  if (state.talking) stopTalking();
  p.wantPose = how;
  state.path = path;
  state.onArrive = null;
}

function walkTo(x, y) {
  if (state.talking) stopTalking();
  const t = tileAt(x, y);
  if (!t || !t.def) return;
  const isTally = (sameLevel() && x === state.tally.x && y === state.tally.y) || (sameLevel() && t.id?.startsWith("desk"));
  state.goingToTally = isTally; // Tally waits for you instead of wandering off
  let goals, onArrive = null;
  if (isTally) {
    goals = talkSpots();
    onArrive = () => { state.goingToTally = false; startTalking(); };
  } else if (t.def.solid) {
    goals = neighbours(x, y);
    if (t.id === "bell") onArrive = ringBell;
    else if (t.id === "notice_board") onArrive = readBoard;
    else if (t.id !== "wall") onArrive = () => log(describe(x, y));
  } else {
    goals = [[x, y]];
  }
  const path = findPath(goals);
  if (path === null) return log("You can't find a way there.");
  state.path = path;
  state.onArrive = onArrive;
  if (!path.length && onArrive) { state.onArrive = null; onArrive(); }
}

function stepAlongPath() {
  if (!state.path.length) return;
  const [nx, ny] = state.path.shift();
  move(nx - state.player.x, ny - state.player.y);
  if (!state.path.length && state.onArrive) {
    const f = state.onArrive;
    state.onArrive = null;
    f();
  }
}

// ---------- Tally moves ----------
// Tally always has something they are doing, and why (state.tally.doing):
//   round   no choice in force. With ticks on, Tally stays put until the next tick chooses; with
//           ticks off, the game walks Tally between world.tally_posts and says it is not their choice
//   go      walking to a place they chose, then staying there
//   stay    staying where they are
//   follow  walking a step or two behind the owner
// "go", "stay" and "follow" come from Tally: from the game tools in a reply, or from a tick.
// They hold until the next tick asks Tally again (or longer, for a firm promise in minutes);
// meanwhile the round does not move Tally. If ticks are off or paused, they lapse after a while.

const TALLY_STEP_MS = 380;
const NOTICE_RANGE = 3;
const SOFT_HOLD_MS = 20 * 60 * 1000; // a promise lapses after this if no tick comes to renew it

// Tally walks on their own level; the owner is in the way only on the same level.
function tallyFree(x, y) {
  const t = tileAt(x, y, levelOf(state.tally));
  return !!(t && t.def && !t.def.solid) && !(sameLevel() && x === state.player.x && y === state.player.y);
}

// Tally's path to any of `goals` on `level`. On another level it is the path to the stairs that lead
// there (one flight; the cellar is the only other level so far), and t.viaStairs says to take them on
// arrival: stepTally then carries on toward t.goal on the new level. Stairs on the way to a goal on
// the same level are walked over, not taken.
function tallyRoute(goals, level = levelOf(state.tally)) {
  const t = state.tally, here = levelOf(t);
  t.viaStairs = false;
  if (level === here) return bfs([t.x, t.y], goals, tallyFree);
  const ways = stairsToward(state.world.stairs, here, level);
  const path = ways.length ? bfs([t.x, t.y], ways.map((s) => s.at), tallyFree) : null;
  if (path) t.viaStairs = true;
  return path;
}

const DEFAULT_ROUND = "the game's default round (ticks are off, so this route is not your choice)";
const ticksOn = () => (Number(state.world?.status?.tick_minutes) || 0) > 0;

function setDoing(kind, why = "", extra = {}) {
  const now = performance.now();
  state.tally.doing = { kind, why, since: now, softUntil: now + SOFT_HOLD_MS, firmUntil: 0, ...extra };
}

function tallyHeld() {
  const d = state.tally.doing;
  if (!d || d.kind === "round") return false;
  const now = performance.now();
  if (now > Math.max(d.softUntil || 0, d.firmUntil || 0)) {
    if (d.kind === "follow") log("Tally lets you go on alone.", "action");
    setDoing("round", ticksOn() ? "your last choice ran out; staying put until you choose again" : DEFAULT_ROUND);
    return false;
  }
  return true;
}

function tallyShouldStay() {
  const p = state.player, t = state.tally;
  const close = sameLevel() && Math.max(Math.abs(p.x - t.x), Math.abs(p.y - t.y)) <= NOTICE_RANGE;
  // A trip Tally chose goes ahead even with the owner close or still at the desk: Tally said so, and goes.
  if (t.doing?.kind === "go" && t.path?.length && !state.busy) return false;
  return state.busy || state.talking || close || (state.goingToTally && !!state.onArrive);
}

function stepTally(nx, ny) {
  const t = state.tally, lv = levelOf(t);
  const before = roomAt(t.x, t.y, lv);
  t.x = nx; t.y = ny;
  const after = roomAt(nx, ny, lv);
  const mine = sameLevel() ? roomAt(state.player.x, state.player.y) : null;
  if (t.doing?.kind !== "follow" && after !== before && mine && (before === mine || after === mine)) {
    log(after === mine ? `Tally walks in.` : `Tally heads off toward ${roomOf(t.goal)?.name || "another room"}.`, "action");
  }
  const flight = t.viaStairs && stairAt(nx, ny, lv);
  if (flight) {
    t.viaStairs = false;
    takeStairs(t, flight);
    // on to where Tally was going, now on this level (following the owner re-plans on its own)
    if (t.goal?.at && t.doing?.kind !== "follow") t.path = tallyRoute([t.goal.at], t.goal.level ?? levelOf(t)) || [];
  }
}

function tallyTick() {
  const t = state.tally, posts = state.world.tally_posts || [];
  const now = performance.now();
  const held = tallyHeld();
  if (t.doing?.kind === "follow") return followStep();
  if (tallyShouldStay()) {
    // look up and wait a little after the owner leaves, rather than rushing off
    t.waitUntil = Math.max(t.waitUntil || 0, now + 8000);
    return;
  }
  if (t.path?.length) {
    const [nx, ny] = t.path[0];
    if (!tallyFree(nx, ny)) { // someone is in the way: re-plan next step
      t.path = t.doing?.kind === "go" ? tallyRoute([t.goal.at], t.goal.level ?? levelOf(t)) : null;
      return;
    }
    t.path.shift();
    stepTally(nx, ny);
    if (!t.path.length) {
      const [a, b] = t.goal.dwell || [20, 60];
      t.waitUntil = now + (a + Math.random() * (b - a)) * 1000;
      t.post = t.goal;
      t.arrivedAt = now;
    }
    return;
  }
  // A small round Tally planned at the last tick: on to the next place once the dwell is over.
  if (t.plan?.length && now >= (t.waitUntil || 0) && !((t.doing?.firmUntil || 0) > now)) {
    const next = t.plan.shift();
    if (sendTally(next.at, next.name, next.room, next.why || "the next stop on the round you planned", 0, true, next.level ?? GROUND)) {
      if (t.path.length) log(`Tally moves on, ${next.name}.`, "action");
    }
    return;
  }
  // With ticks on, every move is Tally's own choice: no scripted round.
  if (held || ticksOn() || !posts.length || now < (t.waitUntil || 0)) return;
  const choices = posts.filter((p) => p !== t.post);
  // the desk is home: come back to it more often than anywhere else
  const goal = Math.random() < 0.4 && t.post !== posts[0] ? posts[0] : choices[Math.floor(Math.random() * choices.length)];
  const path = tallyRoute([goal.at], GROUND); // the default round's posts are on the ground floor
  if (path === null) { t.waitUntil = now + 5000; return; }
  t.goal = { ...goal, level: GROUND };
  t.path = path;
  t.doing.why = DEFAULT_ROUND;
}

// Walking with the owner: stay a step or two behind them.
function followStep() {
  const t = state.tally, p = state.player;
  if (state.busy) return;
  if (sameLevel() && Math.max(Math.abs(p.x - t.x), Math.abs(p.y - t.y)) <= 2) return;
  if (!sameLevel()) { // the owner took the stairs: after them
    const path = tallyRoute([[p.x, p.y]], levelOf(p));
    if (path?.length) stepTally(...path[0]);
    return;
  }
  const goals = [];
  for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
    if ((dx || dy) && tallyFree(p.x + dx, p.y + dy)) goals.push([p.x + dx, p.y + dy]);
  }
  const path = tallyRoute(goals);
  if (path?.length) stepTally(...path[0]);
}

// Send Tally to a place, on any level: from a reply's go_to, a tick, or the bell.
function sendTally(at, name, room, why, firmMs = 0, keepPlan = false, level = levelOf(state.tally)) {
  const t = state.tally;
  if (!keepPlan) t.plan = []; // a new choice replaces the rest of an old round
  const path = tallyRoute([at], level);
  if (path === null) { log(`Tally can't find a way ${name}.`, "action"); return false; }
  setDoing("go", why, { name, firmUntil: firmMs ? performance.now() + firmMs : 0 });
  t.goal = { at, level, room, name, dwell: [60, 120] };
  t.path = path;
  t.arrivedAt = path.length ? 0 : performance.now();
  return true;
}

// Tally sits, lies or walks in place: at a named place, on the nearest piece that suits, or on the floor.
function settleTally(ev, firm = 0) {
  const t = state.tally, how = ev.how || "sit";
  if (ev.at && ev.level != null && ev.level !== levelOf(t)) { // a place on another level: go there, and settle on arrival
    if (sendTally(ev.at, ev.name || "to settle", ev.room || "", ev.why, firm, false, ev.level)) {
      t.wantPose = how;
      log(`Tally heads for the stairs, ${ev.name || "to settle somewhere"}.`, "action");
    }
    return;
  }
  return withLevel(levelOf(t), () => settleHere(ev, firm));
}

// settleTally on Tally's own level (tileAt and roomAt read Tally's level here).
function settleHere(ev, firm) {
  const t = state.tally, how = ev.how || "sit", item = ev.item || "";
  const others = [sameLevel() ? state.player : null, catSpot()]; // a seat the owner or the cat is on is not free
  let goal = null;
  if (ev.at) {
    const [px, py] = ev.at;
    const near = freeSpots(restTiles(how, item), others)
      .filter(([x, y]) => Math.max(Math.abs(x - px), Math.abs(y - py)) <= 2)
      .sort((a, b) => Math.hypot(a[0] - px, a[1] - py) - Math.hypot(b[0] - px, b[1] - py));
    const there = taken(px, py, others)
      ? besideFree([px, py], (x, y) => canPose(x, y, how) && tallyFree(x, y), others) // the floor beside it
      : [px, py];
    goal = near[0] || (there && canPose(...there, how) && item !== "floor" ? there : null) || (how !== "walk" ? there : null);
  } else if (item === "floor" || (!item && !restTiles(how).length)) {
    goal = [t.x, t.y];
  } else {
    let spots = freeSpots(restTiles(how, item), others);
    // already settled here in this pose: asking to settle again means somewhere else (Tally's wishlist,
    // 2026-11-30: "settle without a place while already seated did not move me")
    if (t.pose?.how === how && spots.length > 1) spots = spots.filter(([x, y]) => x !== t.x || y !== t.y);
    const path = tallyRoute(spots);
    goal = path === null ? null : path.length ? path[path.length - 1] : [t.x, t.y];
  }
  if (!goal) { log("Tally looks about for somewhere to settle, and finds nothing free.", "action"); return; }
  const name = restPlace(goal[0], goal[1]);
  t.wantPose = canPose(goal[0], goal[1], how) ? how : (how === "walk" ? null : "sit");
  if (goal[0] === t.x && goal[1] === t.y) {
    t.path = null;
    t.pose = null; // re-take the pose below, on the next frame
    setDoing("go", ev.why, { name, firmUntil: firm ? performance.now() + firm : 0 });
    return;
  }
  if (sendTally(goal, name, roomAt(...goal)?.id || "", ev.why, firm)) {
    t.wantPose = canPose(goal[0], goal[1], how) ? how : "sit";
    if (t.path.length) log(`Tally goes ${how === "lie" ? "to lie down" : how === "walk" ? "to the treadmill" : "to sit"}, ${name}.`, "action");
  }
}

// What Tally said they would do, from the game tools in a reply: go, stay, follow or wander.
function applyIntent(ev) {
  const t = state.tally;
  const firm = (Number(ev.minutes) || 0) * 60000;
  if (ev.kind === "go" && ev.at) {
    if (sendTally(ev.at, ev.name, ev.room, ev.why, firm, false, ev.level ?? GROUND) && t.path.length) log(`Tally sets off, ${ev.name}.`, "action");
  } else if (ev.kind === "settle") {
    settleTally(ev, firm);
  } else if (ev.kind === "stay") {
    t.path = null;
    t.plan = [];
    setDoing("stay", ev.why, { firmUntil: firm ? performance.now() + firm : 0 });
  } else if (ev.kind === "follow") {
    t.path = null;
    t.plan = [];
    setDoing("follow", ev.why, { firmUntil: firm ? performance.now() + firm : 0 });
    log("Tally falls in beside you.", "action");
  } else if (ev.kind === "free") {
    t.plan = [];
    setDoing("round", ticksOn() ? "free to choose again; you will decide where to go in a moment" : DEFAULT_ROUND);
    t.waitUntil = performance.now() + 20000;
    if (ticksOn()) setTimeout(tallyChooses, 20000); // choose soon, rather than at the next regular tick
  }
}

// Where Tally is, what they are doing and why: for the talk's game_state line and for ticks.
// Where the cat is, for Tally's <game_state>: it lives in the browser, so the map plan cannot show it.
function catText() {
  const d = state.denizens, c = d?.cat;
  if (!c) return "";
  const r = roomAt(c.x, c.y), where = d.whereWord();
  const steps = Math.max(Math.abs(c.x - state.tally.x), Math.abs(c.y - state.tally.y)); // the same rule as steps() in cat.py
  const fond = !isGuest() && d.fondnessText() ? ` ${d.fondnessText()}` : "";
  if (c.lap) { // asleep on someone's lap: the words are lap_text() in cat.py
    const near = c.lap === "tally" ? " You can tend it with tend_cat." : steps <= 1 ? " It is right next to you." : ` It is ${steps} steps from you.`;
    return ` ${d.lapText()} In ${r ? r.name : "the vault"} at (${c.x},${c.y}).${near}${d.hungry() ? " It has not been fed for over three hours." : ""}${fond}`;
  }
  return ` ${d.name}, the vault cat, is ${d.doingWord()}${where ? `, ${where}` : ""}, in ${r ? r.name : "the vault"} at (${c.x},${c.y}),` +
    (steps <= 1 ? " right next to you (you can tend it with tend_cat)." : ` ${steps} steps from you.`) +
    (d.hungry() ? " It has not been fed for over three hours." : "") +
    (!isGuest() && d.fondnessText() ? ` ${d.fondnessText()}` : ""); // in words; the numbers stay in cat.py
}

// Brass, for Tally's <game_state>: one short phrase while he is in the vault.
function brassText() {
  const t = state.denizens?.brassText?.();
  return t ? ` ${t}` : "";
}

// Where Brass should be comes from the server (brass.py): which code errands wait, run or ended.
async function pollBrass() {
  if (document.hidden || !state.denizens) return;
  try {
    const r = await fetch("/api/brass");
    if (r.ok) state.denizens.brassSet(await r.json());
  } catch (_) { /* the server is away: he stays where he is */ }
}

// He has played out his walk to the notice board: that errand is finished with.
async function brassSeen(errand) { return brassTell("/api/brass/seen", errand); }
// The imp has reached him with a code errand: he is on his way to the Outbox table.
async function brassFetched(errand) { return brassTell("/api/brass/fetched", errand); }
async function brassTell(path, errand) {
  try {
    const r = await fetch(path, { method: "POST", headers: { "Content-Type": "application/json" },
                                  body: JSON.stringify({ errand }) });
    if (r.ok) state.denizens.brassSet(await r.json());
  } catch (_) { /* the next poll catches up */ }
}

// ---------- tending the cat ----------
// Pet, feed, play and call go to the server, which has the rules (the same for Tally); the
// answer is a one-line emote and an effect the cat plays out. All but calling need you next to it.

// Being with the cat is a dialogue of its own: its portrait takes Tally's place in the talk box,
// and what you can do with it is a row of buttons (it never speaks). Esc, or walking off, ends it.
const catActions = $("cat-actions");
function openCat() {
  if (state.talking) stopTalking();
  if (state.withCat) return;
  state.withCat = true;
  bottom.classList.add("talking", "with-cat");
  catActions.hidden = false;
  for (const b of catActions.querySelectorAll(".owner-only")) b.hidden = isGuest();
  // the talk line is open too, for the text parser: "> pet vellum" (vellum.py, no model)
  state.tallyPlaceholder ||= input.placeholder;
  input.placeholder = "> look, > pet, > feed… (a line starting with > is for the cat; Esc to leave)";
  form.hidden = false;
  input.focus();
  portraits?.player.setSpeaking(false);
  portraits?.cat?.setSpeaking(true);
}
function closeCat(quiet = false) {
  if (!state.withCat) return;
  state.withCat = false;
  bottom.classList.remove("with-cat");
  if (!state.talking) { bottom.classList.remove("talking"); form.hidden = true; input.blur(); }
  if (state.tallyPlaceholder && state.talkTo !== "brass") input.placeholder = state.tallyPlaceholder;
  catActions.hidden = true;
  portraits?.cat?.setSpeaking(false);
  if (!quiet) log(`You leave ${state.denizens.name} to it.`, "action");
}
// From the right-click menu: go over to the cat (calling works from where you are), then open the dialogue.
function withCat(action) {
  const d = state.denizens, p = state.player;
  if (action === "call" || d.next(p.x, p.y)) { openCat(); return catAct(action); }
  const path = findPath(d.around());
  if (path === null) return log("You can't find a way over to the cat.");
  if (state.talking) stopTalking();
  state.path = path;
  state.onArrive = () => { if (!d.next(state.player.x, state.player.y)) return log(`${d.name} has moved off.`); openCat(); catAct(action); };
  if (!path.length) { const go = state.onArrive; state.onArrive = null; go(); }
}
function catAct(action) {
  if (action === "leave") return closeCat();
  if (action === "look") return state.denizens.lookAtCat();
  return tendCat(action);
}
catActions.addEventListener("click", (ev) => { const a = ev.target.closest("button")?.dataset.cat; if (a) catAct(a); });

async function tendCat(action, walked = false) {
  const d = state.denizens, c = d.cat, p = state.player;
  if (action !== "call" && !d.next(p.x, p.y)) {
    if (walked) return log(`${d.name} has moved off.`);
    const path = findPath(d.around());
    if (path === null) return log("You can't find a way over to the cat.");
    if (state.talking) stopTalking();
    state.path = path;
    state.onArrive = () => tendCat(action, true);
    if (!path.length) { state.onArrive = null; tendCat(action, true); }
    return;
  }
  if (action === "call") log("You crouch down and call: pspsps.", "action");
  if (action === "play") log("You trail the quill on its string across the floor.", "action");
  let res;
  try {
    const r = await fetch(`/api/cat/${action}`, {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ at: [p.x, p.y], cat: d.snapshot() }),
    });
    res = await r.json();
    if (!r.ok) return log(res.error || "The cat is not to be tended just now.", "err");
  } catch (e) {
    return log(`Lost the connection to the vault: ${e.message}`, "err");
  }
  log(res.text, "action");
  d.apply(res, "player");
  saveCat();
}

// The text parser: a talk-box line starting with ">" goes here, never to Tally, Brass or any model.
// The server (vellum.py) has the words and the rules: in range (two tiles), verb + object, the answer
// by mood and how much the cat likes you, and the same effects as the buttons.
async function catLine(text) {
  const d = state.denizens, p = state.player;
  logLine(who(), "you").textContent = text;
  if (!d?.cat) return log("There is no cat here.");
  let res;
  try {
    const r = await fetch("/api/cat/parse", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ text, at: [p.x, p.y], cat: d.snapshot() }),
    });
    res = await r.json();
    if (!r.ok) return log(res.error || "The cat is not listening just now.", "err");
  } catch (e) {
    return log(`Lost the connection to the vault: ${e.message}`, "err");
  }
  log(res.text, "action");
  d.apply(res, "player");
  saveCat();
}

// Tally tended the cat, in a reply or a check-in: the server already decided what happened.
function catFromTally(events) {
  for (const ev of events || []) {
    if (!ev?.text) continue;
    log(ev.text.replace(/^You need/, "Tally needs"), "action");
    state.denizens.apply(ev, "tally");
  }
  saveCat();
}

// Where the cat is and its mood, kept across sessions (OWNER's game only).
let lastCat = "";
function saveCat(beacon = false) {
  if (!state.denizens || isGuest()) return;
  const body = JSON.stringify(state.denizens.snapshot());
  if (body === lastCat) return;
  lastCat = body;
  if (beacon && navigator.sendBeacon) navigator.sendBeacon("/api/cat", new Blob([body], { type: "application/json" }));
  else fetch("/api/cat", { method: "POST", headers: { "Content-Type": "application/json" }, body }).catch(() => { lastCat = ""; });
}

function doingText() {
  const t = state.tally, d = t.doing || { kind: "round" };
  if (d.kind === "follow") return "walking with OWNER";
  if (d.kind === "go") return t.path?.length ? `on your way ${d.name}` : (t.pose ? poseText(t) : `staying ${d.name}`);
  if (d.kind === "stay") return t.pose ? `${poseText(t)}, as you chose` : "staying here, as you chose";
  if (ticksOn()) return "staying put; you have not chosen anywhere new yet";
  return t.path?.length ? "walked by the game's default round" : "paused on the game's default round";
}

function promiseText() {
  const d = state.tally.doing;
  return ` You are ${doingText()}${d?.why ? ` (why: ${d.why})` : ""}.`;
}

// Tally moved furniture: load the map again and keep everyone on their feet.
async function reloadWorld() {
  const fresh = await (await fetch("/api/world")).json();
  const w = state.world;
  w.spots = fresh.spots; w.tally_posts = fresh.tally_posts;
  w.vault_shelves = fresh.vault_shelves; w.graph = fresh.graph; w.vault_stamp = fresh.vault_stamp;
  setFloors(fresh);
  showLevel(w.shown || GROUND);
  for (const e of [state.player, state.tally]) {
    withLevel(levelOf(e), () => {
      if (tileAt(e.x, e.y)?.def?.solid) {
        const spot = nearestFloor(e.x, e.y);
        if (spot) [e.x, e.y] = spot;
      }
    });
  }
  log("Tally rearranges the vault a little.", "action");
}

function nearestFloor(x, y) {
  for (let r = 1; r < 6; r++) {
    for (let dy = -r; dy <= r; dy++) for (let dx = -r; dx <= r; dx++) {
      const t = tileAt(x + dx, y + dy);
      if (t?.def && !t.def.solid) return [x + dx, y + dy];
    }
  }
  return null;
}

// ---------- Tally's tick ----------
// Every few minutes (status.tick_minutes) the server asks Tally, in one small model call,
// whether to go somewhere or say something, telling them where they are and why. The answer
// names a spot (world.spots), or "stay" to keep doing what they are doing.
// No ticks while the tab is hidden, while talking, or after 30 minutes without input.

const IDLE_STOP_MS = 30 * 60 * 1000;
let lastInput = performance.now();
// The server keeps its own idle timer for the conversation (rotation.py: after [tally] idle_minutes
// without input it closes it, with a handoff). Any input tells it so, at most once a minute.
let lastPing = -Infinity;
const touched = () => {
  lastInput = performance.now();
  if (lastInput - lastPing < 60000 || !state.world || state.closed || isGuest()) return;
  lastPing = lastInput;
  fetch("/api/activity", { method: "POST", headers: { "Content-Type": "application/json" }, body: "{}" }).catch(() => {});
};

async function tallyChooses() {
  const t = state.tally, now = performance.now();
  if (document.hidden || state.busy || state.talking || state.ticking) return;
  if (t.doing?.kind !== "follow" && t.path?.length) return;
  if ((t.doing?.firmUntil || 0) > now) return; // a firm promise holds
  if (now - lastInput > IDLE_STOP_MS) return;
  state.ticking = true;
  let res;
  try {
    const r = await fetch("/api/tick", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        tally: { x: t.x, y: t.y, level: levelOf(t) }, player: { x: state.player.x, y: state.player.y, level: levelOf(state.player) },
        here_minutes: (now - (t.arrivedAt || state.bootedAt || now)) / 60000,
        doing: doingText(), why: t.doing?.why || "",
        recent: state.lastSaid || "", recent_reply: state.lastReply || "",
        cat: state.denizens?.snapshot(),
      }),
    });
    res = await r.json();
  } catch (_) {
    res = null;
  } finally {
    state.ticking = false;
  }
  if (!res || state.busy || state.talking) return;
  const mine = roomAt(state.player.x, state.player.y), theirs = roomAt(t.x, t.y, levelOf(t));
  const resLevel = res.level ?? GROUND;
  if (res.cat) catFromTally([res.cat]);
  if (res.thinking) window.dispatchEvent(new CustomEvent("vault:errands"));
  if (res.thinking) log(`Tally goes quiet for a moment, turning something over: ${res.thinking}. A runner sets off with the question; you will hear what came of it.`, "action");
  if (res.say) {
    const line = logLine(mine === theirs ? "Tally" : `Tally (in ${theirs ? theirs.name : "the vault"})`, "tally");
    line.textContent = res.say;
  }
  const plan = Array.isArray(res.plan) ? res.plan : [];
  if (res.rest && (res.go === "stay" || !res.at)) {
    settleTally({ how: res.rest, why: res.why || "settling in" });
    t.plan = plan;
    return;
  }
  if (res.go === "stay" || !res.at) {
    // keep doing what Tally was doing, renewed until the next tick
    const d = t.doing;
    if (!d || d.kind === "round") setDoing("stay", res.why || "chose to stay a while");
    else { d.softUntil = performance.now() + SOFT_HOLD_MS; if (res.why) d.why = res.why; }
    t.plan = plan;
    if (plan.length) t.waitUntil = performance.now() + (60 + Math.random() * 60) * 1000;
    return;
  }
  if (res.at[0] === t.x && res.at[1] === t.y && resLevel === levelOf(t)) { setDoing("go", res.why, { name: res.name }); t.plan = plan; return; }
  if (res.rest) {
    settleTally({ how: res.rest, why: res.why || "", at: res.at, level: resLevel, name: res.name, room: res.room });
    t.plan = plan;
    return;
  }
  if (sendTally(res.at, res.name, res.room, res.why || "", 0, false, resLevel) && !res.say) log(`Tally sets off, ${res.name}.`, "action");
  t.plan = plan;
}

// ---------- Tally, kept across sessions ----------
// The game saves where Tally is (cell, what they are doing and why, pose, the rest of a plan) to the
// server every few seconds when it changes, and once more when the page closes. The next time the
// game opens, Tally is where they were, still doing what they chose.

function tallySnapshot() {
  const t = state.tally, d = t.doing || {};
  const firmLeft = (d.firmUntil || 0) - performance.now();
  return {
    x: t.x, y: t.y, level: t.level || 0, pose: t.pose?.how || null,
    doing: { kind: d.kind || "round", why: d.why || "", name: d.name || "",
      firm_until: firmLeft > 0 ? Date.now() / 1000 + firmLeft / 1000 : 0 },
    goal: d.kind === "go" && t.goal ? { at: t.goal.at, level: t.goal.level ?? levelOf(t), name: t.goal.name, room: t.goal.room } : null,
    plan: (t.plan || []).map((p) => ({ at: p.at, level: p.level ?? GROUND, name: p.name, room: p.room, why: p.why })),
  };
}

let lastSaved = "";
function saveTally(beacon = false) {
  if (!state.world || !state.restored || isGuest()) return; // a guest's visit does not move Tally for OWNER
  const snap = tallySnapshot();
  const key = JSON.stringify({ ...snap, doing: { ...snap.doing, firm_until: Math.round(snap.doing.firm_until / 60) } });
  if (key === lastSaved) return;
  lastSaved = key;
  const body = JSON.stringify(snap);
  if (beacon && navigator.sendBeacon) navigator.sendBeacon("/api/tally", new Blob([body], { type: "application/json" }));
  else fetch("/api/tally", { method: "POST", headers: { "Content-Type": "application/json" }, body }).catch(() => { lastSaved = ""; });
}

// Put Tally back where the last session left them. Returns true if there was somewhere to go back to.
function restoreTally(saved) {
  const t = state.tally;
  if (!saved) return false;
  const was = t.level;
  t.level = saved.level || 0; // saves from before levels have none: level 0
  if (!state.world.floors[t.level] || !tallyFree(saved.x, saved.y)) { t.level = was; return false; }
  t.x = t.rx = saved.x; t.y = t.ry = saved.y;
  const d = saved.doing || {};
  const firmLeft = d.firm_until ? d.firm_until * 1000 - Date.now() : 0;
  if (d.kind && d.kind !== "round" && d.kind !== "follow") { // walking with the owner ends when they leave
    setDoing(d.kind, d.why, { name: d.name, firmUntil: firmLeft > 0 ? performance.now() + firmLeft : 0 });
  } else {
    setDoing("round", ticksOn() ? "you stayed where you were when the game last closed; you have not chosen anywhere new yet" : DEFAULT_ROUND);
  }
  const goalLevel = saved.goal?.level ?? GROUND;
  if (d.kind === "go" && saved.goal?.at && (saved.goal.at[0] !== t.x || saved.goal.at[1] !== t.y || goalLevel !== t.level)) {
    const path = tallyRoute([saved.goal.at], goalLevel);
    if (path) { t.goal = { ...saved.goal, level: goalLevel, dwell: [60, 120] }; t.path = path; }
  } else if (saved.goal?.at) {
    t.goal = { ...saved.goal, level: goalLevel, dwell: [60, 120] };
  }
  t.plan = saved.plan || [];
  if (saved.pose && withLevel(t.level, () => canPose(t.x, t.y, saved.pose))) { withLevel(t.level, () => setPose(t, saved.pose)); t.lastAuto = `${t.x},${t.y}`; }
  else if (!saved.pose) t.declined = `${t.x},${t.y}`; // standing where a chair is, as they were
  return true;
}

// The bell at the front of the Entrance Hall: Tally comes to you, wherever they are.
function ringBell() {
  const p = state.player, t = state.tally;
  log("You ring the little bell. Its note runs off down the corridors.", "action");
  const goals = [];
  for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
    const free = withLevel(levelOf(p), () => tileAt(p.x + dx, p.y + dy)?.def && !tileAt(p.x + dx, p.y + dy).def.solid);
    if ((dx || dy) && free && !(sameLevel() && t.x === p.x + dx && t.y === p.y + dy)) goals.push([p.x + dx, p.y + dy]);
  }
  const path = tallyRoute(goals, levelOf(p)); // from the cellar too: up the stairs first
  if (path === null) return log("Nothing answers. Tally can't find a way to you.", "action");
  setDoing("go", `${isGuest() ? "a guest" : "OWNER"} rang the bell for you`, { name: `near ${isGuest() ? "the guest" : "OWNER"}, who rang the bell` });
  const near = sameLevel() ? (path.length ? path[path.length - 1] : [t.x, t.y]) : goals[0];
  t.goal = { at: near, level: levelOf(p), room: roomAt(p.x, p.y)?.id, name: "to the bell", dwell: [60, 120] };
  t.path = path;
  if (!sameLevel() || roomAt(t.x, t.y) !== roomAt(p.x, p.y)) log("Somewhere in the vault, Tally looks up and starts walking.", "action");
}

const roomOf = (post) => post && Object.values(state.world.floors || {}).flatMap((f) => f.rooms || []).find((r) => r.id === post.room);

// ---------- actions ----------

function move(dx, dy) {
  const nx = state.player.x + dx, ny = state.player.y + dy;
  if (sameLevel() && nx === state.tally.x && ny === state.tally.y) return startTalking();
  const t = tileAt(nx, ny);
  if (!t || !t.def) return;
  if (t.def.solid) {
    if (t.id === "bell") return ringBell();
    if (t.id === "notice_board") return readBoard();
    if (t.id !== "wall") log(describe(nx, ny));
    return;
  }
  const before = roomAt(state.player.x, state.player.y);
  state.player.x = nx;
  state.player.y = ny;
  const flight = stairAt(nx, ny, levelOf(state.player));
  if (flight) return takeStairs(state.player, flight);
  const after = roomAt(nx, ny);
  if (after && after !== before) {
    // Say it once per visit, not every time you step back and forth across a doorway.
    const now = performance.now();
    const seen = (state.announced ||= {});
    if (!seen[after.name]) { log(`You enter ${after.name}.`, "room-name"); if (after.desc) log(after.desc); }
    else if (now - seen[after.name] > 30000) log(`You enter ${after.name}.`);
    seen[after.name] = now;
  }
  if (t.id === "papers" || t.id === "mat") log(describe(nx, ny));
  const [ex, ey] = state.world.exit || [];
  if (levelOf(state.player) === GROUND && nx === ex && ny === ey) atTheDoor(nx - dx, ny - dy); // the front door is in the outer wall: any step onto it is from inside
}

// Stepping onto the front door from inside: leave (quit, as the menu's button does) or step back onto the mat.
async function atTheDoor(fromX, fromY) {
  state.path = [];
  state.onArrive = null;
  const leave = await ask(isGuest() ? "Leave the vault?" : "Leave the vault? Tally writes a handoff for next time, and the game closes.");
  if (leave) return leaveVault("door");
  const [mx, my] = state.world.spawn; // the welcome mat, just inside
  const back = tileAt(mx, my)?.def && !tileAt(mx, my).def.solid ? [mx, my] : [fromX, fromY];
  [state.player.x, state.player.y] = back;
  log("You step back onto the mat.", "action");
}

// ---------- a yes/no question, and leaving ----------

const askEl = $("ask");
let askAnswer = null;
function ask(text) {
  if (askAnswer) askAnswer(false);
  hideCtx();
  closeMenu();
  if (state.talking) stopTalking(true);
  $("ask-text").textContent = fill(text);
  askEl.hidden = false;
  $("ask-yes").focus({ preventScroll: true });
  return new Promise((resolve) => {
    askAnswer = (yes) => { askAnswer = null; askEl.hidden = true; resolve(yes); };
  });
}
const askOpen = () => !askEl.hidden;
$("ask-yes").addEventListener("click", () => askAnswer?.(true));
$("ask-no").addEventListener("click", () => askAnswer?.(false));

// Quit: Tally gets one last turn (an interaction-log line and a handoff), then the server stops.
// A guest only steps out (logs out): quitting the game is OWNER's.
async function leaveVault(cue) {
  if (isGuest()) return logout();
  if (state.closed) return;
  state.closed = true;
  saveTally(true);
  input.disabled = true;
  log(cue === "door" ? "You open the front door. Behind you, Tally finishes the page in the ledger…"
    : "You put the vault away for now. Tally finishes the page in the ledger…", "action");
  let res = {};
  try {
    const r = await fetch("/api/quit", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ cue }) });
    res = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(res.error || `status ${r.status}`);
  } catch (e) {
    state.closed = false;
    input.disabled = false;
    return log(`The vault would not close: ${e.message}`, "err");
  }
  const said = res.said ? `${names.companion}: “${res.said}”\n\n` : "";
  const note = !res.closed ? "There was no conversation to close."
    : res.handoff ? `${names.companion} left a handoff for next time.`
    : `${names.companion} could not finish a new handoff${res.error ? ` (${res.error})` : ""}; the last one is kept.`;
  $("closed-text").textContent = `${said}${note}\n\nThe game has stopped. You can close this tab; start it again with python3 -m obsidian_vault.`;
  $("closed-text").style.whiteSpace = "pre-wrap";
  $("closed").hidden = false;
}

function startTalking(to = "tally") {
  state.tallyPlaceholder ||= input.placeholder;
  if (to === "brass") {
    if (!state.denizens?.brassNear(state.player.x, state.player.y)) return log("Walk up to Brass first.");
    closeCat(true);
    if (state.talking && state.talkTo !== "brass") stopTalking(true);
    if (!state.talking) log("Brass looks up and pushes his goggles back.", "action");
    state.talkTo = "brass";
    state.talking = true;
    form.hidden = false;
    bottom.classList.add("talking", "with-brass");
    input.placeholder = "Say something to Brass (Esc to step away)";
    portraits?.player.setSpeaking(!state.busy);
    input.focus();
    return;
  }
  if (state.talking && state.talkTo === "brass") stopTalking(true);
  state.talkTo = "tally";
  input.placeholder = state.tallyPlaceholder;
  if (!inTalkRange(state.player, state.tally)) {
    const r = roomAt(state.tally.x, state.tally.y);
    log(`Tally is in ${r ? r.name : "the vault"}. Walk up to Tally first.`);
    return;
  }
  closeCat(true);
  if (!state.talking) log("Tally looks up from the ledger.", "action");
  state.talking = true;
  form.hidden = false;
  bottom.classList.add("talking");
  portraits?.player.setSpeaking(!state.busy);
  input.focus();
}

function stopTalking(quiet = false) {
  if (!state.talking) return;
  state.talking = false;
  form.hidden = true;
  bottom.classList.remove("talking", "with-brass");
  input.blur();
  if (!quiet) log(state.talkTo === "brass" ? "You leave Brass to his tools." : "You step back from the desk.", "action");
  state.talkTo = "tally";
}

// Talking to Brass: each line goes to the server, where a cheap model answers as him (brass.py).
// He can explain his work, not start any: that stays with errands approved in the ledger.
async function sayBrass(text) {
  if (state.busy) return;
  state.busy = true;
  input.disabled = true;
  logLine(who(), "you").textContent = text;
  const body = logLine("Brass", "brass");
  body.classList.add("thinking");
  portraits?.player.setSpeaking(false);
  portraits?.brass?.setSpeaking(true);
  try {
    const r = await fetch("/api/brass/talk", { method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ text }) });
    const res = await r.json();
    body.classList.remove("thinking");
    if (r.ok && res.reply) body.innerHTML = renderMarkdown(res.reply);
    else { body.parentElement.remove(); log(res.error || "Brass did not answer.", "err"); }
  } catch (e) {
    body.parentElement.remove();
    log(`Lost the connection to the vault: ${e.message}`, "err");
  }
  logEl.scrollTop = logEl.scrollHeight;
  state.busy = false;
  input.disabled = false;
  portraits?.brass?.setSpeaking(false);
  portraits?.player.setSpeaking(state.talking);
  if (state.talking) input.focus();
}

function talkToBrass() {
  const d = state.denizens;
  if (d.brassNear(state.player.x, state.player.y)) return startTalking("brass");
  const path = findPath(d.brassAround());
  if (path === null) return log("You can't find a way over to Brass.");
  if (state.talking) stopTalking();
  state.path = path;
  state.onArrive = () => startTalking("brass");
  if (!path.length) { state.onArrive = null; startTalking("brass"); }
}

// Tally's animation state: "idle", "thinking" (working on a reply, or reading notes) or "speaking".
function setTallyState(st) {
  const t = performance.now() / 1000;
  if (state.tally.state !== st) {
    state.tally.state = st;
    state.tally.stateSince = t;
  }
  portraits?.tally.setState(st, t);
}

async function say(text) {
  if (state.busy) return;
  state.busy = true;
  input.disabled = true;
  portraits?.player.setSpeaking(false);
  portraits?.tally.setSpeaking(true);
  setTallyState("thinking");
  logLine(who(), "you").textContent = text;
  let body = logLine("Tally", "tally");
  body.classList.add("thinking");
  // Tool use shows as an action line. Keep the order true: action first if Tally has not
  // spoken yet, otherwise start a fresh Tally line after it.
  const onAction = (t) => {
    setTallyState("thinking");
    const line = log(`${t}.`, "action");
    if (!body.textContent) {
      body.parentElement.before(line);
    } else {
      body.classList.remove("thinking");
      body = logLine("Tally", "tally");
      body.classList.add("thinking");
    }
  };
  const room = roomAt(state.player.x, state.player.y);
  const tallyRoom = roomAt(state.tally.x, state.tally.y);
  const atDesk = state.tally.x === state.world.tally[0] && state.tally.y === state.world.tally[1];
  const youAre = `You are ${atDesk ? "at your desk in the Hearth" : `in ${tallyRoom ? tallyRoom.name : "the vault"}`}`;
  const where = isGuest()
    // a guest's Tally hears nothing of why Tally is where they are: those reasons can be the owner's business
    ? `A guest (not OWNER) is ${state.player.pose ? poseText(state.player) : `standing in ${room ? room.name : "the vault"}`}, next to you. ${youAre}.`
    : `OWNER is ${state.player.pose ? poseText(state.player) : `standing in ${room ? room.name : "the vault"}`}` +
      ` ${tileText(state.player)}, ${apartText(state.player, state.tally)}. ` +
      `${youAre}, ${tileText(state.tally)}.` + promiseText() + catText() + brassText();
  state.lastSaid = text;
  saveCat(); saveTally(); // so Tally's tools (tend_cat) see where everyone is now
  try {
    await talk(text, fill(where), {
      delta: (t) => {
        setTallyState("speaking");
        body.dataset.raw = (body.dataset.raw || "") + t;
        body.innerHTML = renderMarkdown(body.dataset.raw);
        logEl.scrollTop = logEl.scrollHeight;
      },
      action: onAction,
      error: (t) => log(t, "err"),
      intent: applyIntent,
      cat: (ev) => catFromTally(ev.events),
      world: () => reloadWorld().catch((e) => log(`Could not reload the map: ${e.message}`, "err")),
    }, isGuest() ? {} : { cat: state.denizens?.snapshot(), tally: { x: state.tally.x, y: state.tally.y } }); // where game_state puts them
  } catch (e) {
    log(`Lost the connection to the vault: ${e.message}`, "err");
  }
  body.classList.remove("thinking");
  if (body.textContent) { state.lastReply = body.dataset.raw || body.textContent; voice.say(state.lastReply); }
  if (!body.textContent) body.parentElement.remove();
  setTallyState("idle");
  if (state.writes !== "off") {
    const before = state.waiting || 0;
    state.waiting = await ledger.refresh();
    if (state.waiting > before) log(`Tally sets ${state.waiting - before === 1 ? "a page" : "some pages"} on the desk for you to look at (see the ledger).`, "action");
  }
  state.busy = false;
  input.disabled = false;
  portraits?.tally.setSpeaking(false);
  portraits?.player.setSpeaking(state.talking);
  if (state.talking) input.focus();
}

// ---------- right-click menu and the game menu ----------
// Right-click on the map: what you can do with that spot. Whatever you learn goes to the text box below.

const theName = (t) => (/^(the |tally's )/i.test(t.def.name) ? t.def.name : `the ${t.def.name}`);
const POSE_VERB = { sit: "Sit", lie: "Lie down", walk: "Walk" };

function restAt(x, y, how) {
  const p = state.player;
  if (state.talking) stopTalking();
  if (p.x === x && p.y === y) { p.declined = null; return setPose(p, how); }
  if (x === state.tally.x && y === state.tally.y) return log("Tally is there.");
  const path = findPath([[x, y]]);
  if (path === null) return log("You can't find a way there.");
  p.wantPose = how;
  state.path = path;
  state.onArrive = null;
}

function ctxOptions(x, y) {
  const t = tileAt(x, y);
  if (!t?.def) return null;
  const p = state.player, room = roomAt(x, y), opts = [];
  const here = p.x === x && p.y === y;
  let head;
  const resident = levelOf(p) === GROUND ? state.denizens?.at(x, y) : null; // the residents are on the ground floor
  if (resident === "cat") {
    const n = state.denizens.name;
    const catOpts = [[`Look at ${n}`, () => withCat("look")], [`Pet ${n}`, () => withCat("pet")]];
    if (!isGuest()) catOpts.push([`Feed ${n}`, () => withCat("feed")]);
    catOpts.push([`Play with ${n} (the quill on a string)`, () => withCat("play")], [`Call ${n} ("pspsps")`, () => withCat("call")]);
    return { head: n, opts: catOpts };
  }
  if (resident === "imp") return { head: "an imp", opts: [["Look at the imp", () => state.denizens.lookAtImp()]] };
  if (resident === "brass") return { head: "Brass", opts: [["Talk to Brass", talkToBrass], ["Look at Brass", () => state.denizens.lookAtBrass()]] };
  if (sameLevel() && x === state.tally.x && y === state.tally.y) {
    head = "Tally";
    opts.push(["Talk to Tally", () => walkTo(x, y)], ["Look at Tally", lookAtTally]);
  } else if (here) {
    head = p.pose ? `You, ${POSE_WORD[p.pose.how]}` : "You";
    if (p.pose) opts.push(["Get up", () => { p.declined = `${p.x},${p.y}`; setPose(p, null); }]);
  } else {
    head = t.id.includes("shelf") ? describe(x, y) : t.def.name;
  }
  const occupied = sameLevel() && x === state.tally.x && y === state.tally.y;
  if (!occupied && (t.def.desc || t.id.includes("shelf"))) opts.push([`Inspect ${theName(t)}`, () => log(describe(x, y))]);
  if (t.id === "bell") opts.push(["Ring the bell", () => walkTo(x, y)]);
  if (t.id === "notice_board") opts.push(["Read the notice board", () => walkTo(x, y)]);
  if (t.id.startsWith("desk") && state.tally.x === state.world.tally[0] && state.tally.y === state.world.tally[1]) {
    opts.push(["Talk to Tally across the desk", () => walkTo(x, y)]);
  }
  if (t.def.use && !occupied) {
    for (const how of t.def.use.poses) {
      if (here && p.pose?.how === how) continue;
      const on = t.id === "hammock" ? "in" : "on";
      opts.push([`${POSE_VERB[how]} ${on} ${theName(t)}`, () => restAt(x, y, how)]);
    }
  } else if (!occupied && canPose(x, y, "sit")) {
    if (!(here && p.pose?.how === "sit")) opts.push([here ? "Sit down here" : "Sit on the floor there", () => restAt(x, y, "sit")]);
    if (!(here && p.pose?.how === "lie")) opts.push([here ? "Lie down here" : "Lie down there", () => restAt(x, y, "lie")]);
  }
  if (!here && !occupied && !t.def.solid) opts.push(["Walk here", () => walkTo(x, y)]);
  opts.push([room ? (room === roomAt(p.x, p.y) ? "Look around the room" : `Look around ${room.name}`) : "Look around", () => lookAround(room)]);
  return { head, opts };
}

const ctxEl = $("ctx");
function hideCtx() { ctxEl.hidden = true; ctxEl.replaceChildren(); }

function showCtx(clientX, clientY, x, y) {
  const menu = ctxOptions(x, y);
  if (!menu) return hideCtx();
  ctxEl.replaceChildren();
  const head = document.createElement("div");
  head.className = "ctx-head";
  head.textContent = fill(menu.head);
  ctxEl.append(head);
  for (const [label, act] of menu.opts) {
    const b = document.createElement("button");
    b.type = "button";
    b.textContent = fill(label);
    b.addEventListener("click", () => { hideCtx(); act(); });
    ctxEl.append(b);
  }
  ctxEl.hidden = false;
  const box = $("view").getBoundingClientRect();
  const left = Math.min(clientX - box.left, box.width - ctxEl.offsetWidth - 4);
  const top = Math.min(clientY - box.top, box.height - ctxEl.offsetHeight - 4);
  ctxEl.style.left = `${Math.max(4, left)}px`;
  ctxEl.style.top = `${Math.max(4, top)}px`;
  ctxEl.querySelector("button")?.focus({ preventScroll: true });
}

const menuEl = $("menu");
const menuOpen = () => !menuEl.hidden;
function openMenu() {
  hideCtx();
  if (state.talking) stopTalking();
  menuEl.hidden = false;
}
function closeMenu() { menuEl.hidden = true; }
$("menu-open").addEventListener("click", () => (menuOpen() ? closeMenu() : openMenu()));
$("menu-close").addEventListener("click", closeMenu);
$("m-view").addEventListener("click", () => setView(state.view === "iso" ? "ascii" : "iso"));
$("m-tall").addEventListener("click", () => { closeMenu(); toggleTall(); });
$("m-new").addEventListener("click", () => { closeMenu(); newConversation(); });
$("m-board").addEventListener("click", () => { closeMenu(); openBoard(); });
$("m-ledger").addEventListener("click", () => { closeMenu(); openLedger(); });
$("m-logout").addEventListener("click", () => logout());
$("m-quit").addEventListener("click", async () => {
  closeMenu();
  if (await ask("Quit the game? Tally writes a handoff for next time, then the vault closes.")) leaveVault("quit");
});
$("m-character").addEventListener("click", () => { closeMenu(); character.open(); });
$("m-testroom").addEventListener("click", () => { closeMenu(); testRoom.open(); });
character.initCharacter();
$("m-settings").addEventListener("click", () => { closeMenu(); if (!isGuest()) settings.open(); });
settings.initSettings(() => character.open());

function openBoard() { return isGuest() ? forOwner("notice board") : board.open(); }
// Walking up to the board in the Entrance Hall
function readBoard() {
  if (isGuest()) return log("A cork board by the way in. The papers pinned to it face the wall while a guest is here.");
  log("You look over the notice board.", "action");
  openBoard();
}
function openLedger() {
  if (isGuest()) return forOwner("ledger");
  if (!ledger.openList()) log("Writing is off in config.toml, so the ledger stays shut.");
}

function newConversation() {
  if (!isGuest()) log("Tally finishes the page in the ledger before turning it…", "action");
  resetConversation().then((res) => {
    if (res?.said) logLine("Tally", "tally").textContent = res.said;
    log("You turn to a fresh page in the ledger. Tally starts a new conversation.", "action");
  });
}

// ---------- input ----------

const KEYS = {
  ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0],
  w: [0, -1], s: [0, 1], a: [-1, 0], d: [1, 0],
  k: [0, -1], j: [0, 1], h: [-1, 0], l: [1, 0],
  y: [-1, -1], u: [1, -1], b: [-1, 1], n_: [1, 1],
  Home: [-1, -1], PageUp: [1, -1], End: [-1, 1], PageDown: [1, 1],
};

window.addEventListener("keydown", (e) => {
  if (!state.world) return; // the door is still closed: typing goes to the login form
  const t = e.target;
  if (t !== input && t?.matches?.("input, textarea, select, [contenteditable]")) return; // typing in a field is not a hotkey
  touched();
  if (state.closed) return;
  if (askOpen()) {
    if (e.key === "Escape") { e.preventDefault(); askAnswer?.(false); }
    return; // Enter and Tab work the question's buttons
  }
  if (!ctxEl.hidden) {
    if (e.key === "Escape") { e.preventDefault(); hideCtx(); }
    return; // arrows and Enter work the menu's buttons
  }
  if (menuOpen()) {
    if (e.key === "Escape" || e.key === "m") { e.preventDefault(); closeMenu(); }
    return;
  }
  if (testRoom.isOpen()) {
    if (e.key === "Escape" || e.key === "F9") { e.preventDefault(); testRoom.close(); }
    return;
  }
  if (e.key === "F9") { e.preventDefault(); return testRoom.open(); } // dev key: the test room
  if (character.isOpen()) {
    if (e.key === "Escape") { e.preventDefault(); character.close(); }
    return; // typing goes to the form
  }
  if (settings.isOpen()) {
    if (e.key === "Escape") { e.preventDefault(); settings.close(); }
    return;
  }
  if (ledger.isOpen()) {
    if (e.key === "Escape") { e.preventDefault(); ledger.close(); }
    return;
  }
  if (board.isOpen()) {
    if (e.key === "Escape" || (e.key === "b" && !state.talking)) { e.preventDefault(); board.close(); }
    return;
  }
  if (state.talking) {
    if (e.key === "Escape") { e.preventDefault(); stopTalking(); }
    return; // typing goes to the input
  }
  if (state.withCat && document.activeElement === input) {
    if (e.key === "Escape") { e.preventDefault(); closeCat(); }
    return; // typing a "> ..." line for the cat
  }
  if (state.withCat && e.key === "Escape") { e.preventDefault(); return closeCat(); }
  if (e.key === "t" || e.key === "Enter") { e.preventDefault(); return startTalking(); }
  if (e.key === "Escape" || e.key === "m") { e.preventDefault(); return openMenu(); }
  if (e.key === "n") return newConversation();
  if (e.key === "p") return openLedger();
  if (e.key === "e") return toggleTall();
  if (e.key === "x") return restKey("sit");
  if (e.key === "z") return restKey("lie");
  if (e.key === "b") return openBoard();
  if (e.key === "v") return setView(state.view === "iso" ? "ascii" : "iso");
  if (e.key === "+" || e.key === "=") { e.preventDefault(); return zoomBy(1); }
  if (e.key === "-" || e.key === "_") { e.preventDefault(); return zoomBy(-1); }
  const d = KEYS[e.key];
  if (d) {
    e.preventDefault();
    state.path = [];
    state.onArrive = null;
    move(...d);
  }
});

function toggleTall() {
  $("bottom").classList.toggle("tall");
  logEl.scrollTop = logEl.scrollHeight;
  if (state.talking) input.focus();
}
$("enlarge").addEventListener("click", toggleTall);

form.addEventListener("submit", (e) => {
  e.preventDefault();
  const text = input.value.trim();
  if (!text) return;
  input.value = "";
  voice.hush();
  if (text.startsWith(">")) catLine(text); // the cat's parser, whoever the talk box was open to
  else if (state.withCat && !state.talking) log(`${state.denizens.name} does not do conversation. Start the line with >, as in > pet ${state.denizens.name.toLowerCase()}.`);
  else if (state.talkTo === "brass") sayBrass(text);
  else say(text);
});

// Voice: the mic next to the talk line, and Tally reading replies aloud (switched in the menu).
if (voice.canListen()) $("mic").hidden = false;
$("mic").addEventListener("click", () => voice.listen(input, () => form.requestSubmit(), log));
if (voice.canSpeak()) $("m-voice").hidden = false;
const showVoice = () => { $("voice-state").textContent = voice.speaking() ? "on" : "off"; };
showVoice();
$("m-voice").addEventListener("click", () => { voice.setSpeaking(!voice.speaking()); showVoice(); });

// ---------- boot ----------

let setView = () => {};
let zoomBy = () => {};

async function boot() {
  const res = await fetch("/api/world");
  if (res.status === 401) return location.reload(); // logged out meanwhile
  state.world = await res.json();
  const w = state.world;
  state.role = w.role || "owner";
  setNames(w.names);
  fillPage();
  if (isGuest()) {
    w.creatures.player = { ...w.creatures.player, name: "Guest", fg: "#b8c0cc",
      iso: { ...w.creatures.player.iso, color: "#5a6878" }, portrait: { frame: "#8a94a4" } };
    $("talk-prompt").textContent = "Guest>";
    for (const id of ["board-open", "m-board", "m-ledger", "m-character", "m-settings"]) $(id).hidden = true;
  } else {
    $("talk-prompt").textContent = `${names.owner}>`;
  }
  [state.player.x, state.player.y] = w.spawn;
  [state.tally.x, state.tally.y] = w.tally;
  setFloors(w);
  w.shown = GROUND;
  labelShelves();
  // The cat, the imp and Brass live on the ground floor: their scripts see only that level's map.
  const groundTile = (x, y) => tileAt(x, y, GROUND), groundRoom = (x, y) => roomAt(x, y, GROUND);
  // and their world.map / world.rooms are the ground floor's, whichever level is shown (read live)
  const groundWorld = Object.create(w, {
    map: { get: () => w.floors[GROUND].map },
    rooms: { get: () => w.floors[GROUND].rooms },
  });
  // the cat and the errand imp: scripted here, no model calls
  state.denizens = createDenizens(groundWorld, { tileAt: groundTile, log, roomAt: groundRoom,
    people: () => ({ player: state.player, tally: state.tally }), brassSeen, brassFetched });
  state.denizens.restore(w.cat_saved);
  if (!isGuest()) { // Brass follows the owner's code errands; a guest never sees him
    state.denizens.brassRestore(w.brass_saved);
    setInterval(pollBrass, 4000);
    window.addEventListener("vault:errands", () => setTimeout(pollBrass, 800));
  }
  w.catBowlFull = () => Date.now() - state.denizens.cat.fedAt < 20 * 60 * 1000; // food in the bowl a while after a meal
  setInterval(() => state.denizens.tick(!isGuest() && ledger.pendingCount() >= 4), 150);
  setInterval(() => saveCat(), 5000);
  // small life: pool ripples, a page the cat knocks loose, a candle that gutters (ambient.js; rates in world.ambient)
  state.life = w.life = createAmbient(groundWorld, { tileAt: groundTile, log, roomAt: groundRoom, cat: () => state.denizens.cat,
    people: () => ({ player: state.player, tally: state.tally }) });
  setInterval(() => state.life.tick(), 500);
  setInterval(() => { // walking away from the cat, or the cat walking off, ends the dialogue
    const c = state.denizens.cat, p = state.player, below = levelOf(p) !== GROUND; // ...and so do the stairs
    if (state.withCat && !state.path.length && (below || Math.max(Math.abs(c.x - p.x), Math.abs(c.y - p.y)) > 3)) closeCat();
    const b = state.denizens.brass; // and walking away from Brass ends that talk
    if (state.talking && state.talkTo === "brass" && !state.busy && !state.path.length &&
        (below || b.hidden || Math.max(Math.abs(b.x - p.x), Math.abs(b.y - p.y)) > 3)) stopTalking();
  }, 500);
  window.addEventListener("vault:errand-out", (ev) => state.denizens.errandOut(ev.detail));
  window.addEventListener("vault:errand-back", (ev) => state.denizens.errandBack(ev.detail));

  state.player.rx = state.player.x; state.player.ry = state.player.y;
  state.tally.rx = state.tally.x; state.tally.ry = state.tally.y;

  const canvas = $("map");
  const renderers = { iso: new IsoRenderer(canvas, w), ascii: new GlyphRenderer(canvas, w) };
  isoRenderer = renderers.iso;
  const fit = () => renderers[state.view].resize($("view").getBoundingClientRect());
  setView = (v) => {
    state.view = v;
    try { localStorage.setItem("vault-view", v); } catch (_) { /* private mode */ }
    fit();
    $("view-name").textContent = v === "iso" ? "isometric" : "ASCII";
  };
  let saved = null;
  try { saved = localStorage.getItem("vault-view"); } catch (_) { /* private mode */ }
  setView(saved === "ascii" ? "ascii" : "iso");
  window.addEventListener("resize", fit);
  // The talk box grows and shrinks (talking, enlarged): keep the map sized to what is left.
  bottom.addEventListener("transitionend", (e) => { if (e.propertyName === "flex-basis") fit(); });

  const cellAt = (ev) => {
    const r = canvas.getBoundingClientRect(), rd = renderers[state.view];
    const mx = ev.clientX - r.left, my = ev.clientY - r.top;
    return rd.pickFigure?.(mx, my, sameLevel() ? [state.tally] : []) || rd.pickTall?.(mx, my) || rd.pick(mx, my);
  };
  canvas.addEventListener("mousemove", (ev) => {
    const c = cellAt(ev);
    renderers[state.view].hover = c;
    const isTally = c && sameLevel() && c.x === state.tally.x && c.y === state.tally.y;
    $("hover").textContent = fill(isTally ? "Tally" : (c && describe(c.x, c.y)) || "");
  });
  canvas.addEventListener("mouseleave", () => { renderers[state.view].hover = null; $("hover").textContent = ""; });
  let swallow = false; // the click that closes the right-click menu does not also walk
  document.addEventListener("pointerdown", (ev) => {
    if (!ctxEl.hidden && !ctxEl.contains(ev.target)) { hideCtx(); swallow = ev.target === canvas && ev.button === 0; }
  }, true);
  canvas.addEventListener("contextmenu", (ev) => {
    ev.preventDefault();
    swallow = false;
    const c = cellAt(ev);
    if (c) showCtx(ev.clientX, ev.clientY, c.x, c.y);
  });
  canvas.addEventListener("wheel", hideCtx, { passive: true });
  canvas.addEventListener("click", (ev) => {
    if (swallow) { swallow = false; return; }
    const c = cellAt(ev);
    if (c) walkTo(c.x, c.y);
  });
  // Zoom in whole steps (view.js): the wheel and +/-, remembered in this browser between sessions.
  zoomBy = (dir) => {
    if (state.view !== "iso") return;
    const r = renderers.iso, z = r.setZoom(stepZoom(r.zoom, dir));
    try { localStorage.setItem("vault-zoom", String(z)); } catch (_) { /* private mode */ }
  };
  let savedZoom = null;
  try { savedZoom = localStorage.getItem("vault-zoom"); } catch (_) { /* private mode */ }
  if (savedZoom) renderers.iso.setZoom(Number(savedZoom));
  let wheelAt = 0; // a trackpad sends many small wheel events: one step per gesture tick
  canvas.addEventListener("wheel", (ev) => {
    if (state.view !== "iso") return;
    ev.preventDefault();
    const now = performance.now();
    if (now - wheelAt < 120 || !ev.deltaY) return;
    wheelAt = now;
    zoomBy(ev.deltaY < 0 ? 1 : -1);
  }, { passive: false });
  portraits = {
    tally: new Portrait($("portrait-tally"), w.creatures.tally),
    player: new Portrait($("portrait-player"), w.creatures.player),
    cat: w.creatures.cat ? new Portrait($("portrait-cat"), w.creatures.cat) : null,
    brass: w.creatures.brass ? new Portrait($("portrait-brass"), w.creatures.brass) : null,
  };
  setInterval(stepAlongPath, 120);
  state.tally.post = (w.tally_posts || [])[0];
  state.tally.waitUntil = performance.now() + 30000; // at the desk when you arrive
  setDoing("round", "the game opened with you at your desk; you have not chosen anywhere yet");
  const back = restoreTally(w.tally_saved);
  state.restored = true;
  setInterval(saveTally, 5000);
  window.addEventListener("pagehide", () => { saveTally(true); saveCat(true); });
  document.addEventListener("visibilitychange", () => { if (document.hidden) saveTally(true); });
  setInterval(tallyTick, TALLY_STEP_MS);
  state.bootedAt = performance.now();
  canvas.addEventListener("pointerdown", touched);
  const tickMin = Number(w.status.tick_minutes) || 0;
  if (tickMin > 0) {
    setInterval(tallyChooses, tickMin * 60000);
    setTimeout(tallyChooses, 60000); // a first choice of their own soon after you arrive
  }
  window.vault = { state, renderers, portraits, tallyChooses, applyIntent, ringBell, reloadWorld, tendCat, withCat, talkToBrass }; // handy from the browser console

  const st = w.status;
  const statusEl = $("status");
  if (st.core_missing.length) {
    statusEl.innerHTML = `<span class="warn">Tally's core not loaded (${st.core_missing.join(", ")} missing)</span>`;
    log("Warning: Tally's core files were not found. Set the vault folder in the menu (Esc → Settings). Tally will say so if you talk.", "err");
  } else {
    $("menu-status").textContent = `brain: ${st.brain} · core: ${st.core_loaded.join(", ")}`;
  }

  state.writes = st.writes || "off";
  ledger.initLedger(state.writes, log);
  if (!isGuest()) { board.initBoard(log); w.boardPapers = board.papers; }
  $("menu-status").append(` · writing: ${state.writes}` + (Number(st.tick_minutes) > 0 ? ` · Tally chooses every ${st.tick_minutes} min` : ""));

  log("You push open the heavy glass door and step into the vault.");
  const tallyRoom = roomAt(state.tally.x, state.tally.y);
  if (!back || (state.tally.x === w.tally[0] && state.tally.y === w.tally[1])) log("Somewhere north, a pen scratches in a ledger.", "action");
  else log(`Tally is where you left them: ${tallyNow()}${tallyRoom && !tallyNow().includes(tallyRoom.name) ? `, in ${tallyRoom.name}` : ""}.`, "action");
  const startRoom = roomAt(state.player.x, state.player.y);
  if (startRoom) {
    (state.announced ||= {})[startRoom.name] = performance.now();
    log(startRoom.name, "room-name");
    if (startRoom.desc) log(startRoom.desc);
  }
  log("Right-click anything to look closer. Esc opens the menu.", "sys");

  const frame = (ms) => {
    const t = ms / 1000;
    for (const e of [state.player, state.tally]) {
      e.rx += (e.x - e.rx) * 0.35;
      e.ry += (e.y - e.ry) * 0.35;
      e.moving = Math.abs(e.x - e.rx) + Math.abs(e.y - e.ry) > 0.05;
      // a step clears a pose; stopping on furniture (or where a pose was asked for) takes one
      if (e.pose && e.poseAt !== `${e.x},${e.y}`) e.pose = null;
      const still = !e.moving && (e === state.player ? !state.path.length : !state.tally.path?.length && state.tally.doing?.kind !== "follow");
      if (still && !e.pose) withLevel(levelOf(e), () => { // each on their own level's furniture
        const here = `${e.x},${e.y}`;
        const others = [sameLevel() ? (e === state.player ? state.tally : state.player) : null, catSpot()];
        if (taken(e.x, e.y, others)) {
          // the cat got to this seat first: settle on the floor beside it instead of on top of it
          const how = e.wantPose || tileAt(e.x, e.y)?.def?.use?.poses?.[0];
          const ok = e === state.player ? walkable : tallyFree;
          const beside = how && how !== "walk" && e.declined !== here && besideFree([e.x, e.y], (x, y) => canPose(x, y, how) && ok(x, y), others);
          if (beside) { e.wantPose = how; if (e === state.player) state.path = [beside]; else { stepTally(...beside); setPose(e, how); e.wantPose = null; } }
        } else if (e.wantPose && canPose(e.x, e.y, e.wantPose)) { setPose(e, e.wantPose); e.wantPose = null; }
        else if (e.declined !== here) {
          const use = tileAt(e.x, e.y)?.def?.use;
          if (use && e.lastAuto !== here) { e.lastAuto = here; setPose(e, use.poses[0]); }
        }
        if (e.wantPose && !(e === state.player ? state.path : e.path)?.length) e.wantPose = null;
      });
      if (e.moving) { e.declined = null; e.lastAuto = null; }
    }
    const residents = state.denizens.entities();
    for (const e of residents) {
      e.rx += (e.x - e.rx) * 0.25;
      e.ry += (e.y - e.ry) * 0.25;
      e.moving = Math.abs(e.x - e.rx) + Math.abs(e.y - e.ry) > 0.05;
    }
    requestAnimationFrame(frame); // first, so one bad frame cannot stop the loop
    try {
      // only who is on the level shown: the residents live on the ground floor, Tally wherever they are
      const shown = [...(levelOf(state.player) === GROUND ? residents : []), ...(sameLevel() ? [state.tally] : []), state.player];
      renderers[state.view].draw(w, shown, t, state.player);
      if (state.talking) { (state.talkTo === "brass" ? portraits.brass : portraits.tally)?.draw(t); portraits.player.draw(t); }
      if (state.withCat) { portraits.cat?.draw(t); portraits.player.draw(t); }
    } catch (e) {
      if (!state.drawError) {
        state.drawError = true;
        console.error(e);
        log(`Drawing failed: ${e.message}. Press v for the ASCII view, and send this line over.`, "err");
      }
    }
  };
  requestAnimationFrame(frame);
}

async function start() {
  let who = { role: null, has_password: true };
  try { who = await (await fetch("/api/login")).json(); } catch (_) { /* the server is down: boot says so */ }
  setNames(who.names);
  fillPage($("login"));
  if (!who.role) await login(who.has_password, who.names?.owner_portrait || "");
  await boot();
}

start().catch((e) => {
  log(`The vault would not open: ${e.message}`, "err");
  window.vaultFatal?.(e.message);
});
