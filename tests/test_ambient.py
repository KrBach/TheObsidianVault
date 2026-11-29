"""Small life in the vault: pool ripples, a page the cat knocks loose, a candle that gutters, the imp's flourish.

The browser plays these out (web/js/ambient.js, and the imp in web/js/denizens.js). The rates come from
`ambient` in world/vault.json, so they are checked here. Where macOS's JavaScript runner (osascript) is
present, the scripts themselves are run against the served world with a fake clock: how often each event
happens, the limits on them, and that none of them lands in a doorway.
"""

import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.world import World

ROOT = Path(__file__).resolve().parent.parent
JS = ROOT / "web" / "js"


def load_world():
    tmp = tempfile.TemporaryDirectory()
    try:
        return World(Path(tmp.name) / "state").load()
    finally:
        tmp.cleanup()


def cells(world, tid):
    return [(x, y) for y, row in enumerate(world["map"]) for x, ch in enumerate(row) if world["legend"].get(ch) == tid]


def room_of(world, x, y):
    for r in world["rooms"]:
        rx, ry, w, h = r["rect"]
        if rx <= x < rx + w and ry <= y < ry + h:
            return r["id"]
    return None


class RatesTest(unittest.TestCase):
    """The tuning in world/vault.json keeps every event rare and quiet."""

    @classmethod
    def setUpClass(cls):
        cls.world = load_world()
        cls.a = cls.world["ambient"]

    def test_ripples_are_occasional_and_slow(self):
        r = self.a["ripple"]
        self.assertGreaterEqual(r["min_s"], 30)
        self.assertGreater(r["max_s"], r["min_s"])
        self.assertGreaterEqual(r["life_s"], 3)  # slow: a ring takes seconds to spread and fade
        self.assertLessEqual(r["max_at_once"], 3)
        self.assertTrue(cells(self.world, "pool"))

    def test_pages_only_in_their_room_and_not_often(self):
        p = self.a["page"]
        self.assertTrue(0 < p["chance"] < 1)
        self.assertGreaterEqual(p["cooldown_s"], 60)
        self.assertGreaterEqual(p["settle_min_s"], 60)
        self.assertGreater(p["settle_max_s"], p["settle_min_s"])
        rooms = {room_of(self.world, x, y) for x, y in cells(self.world, "papers")}
        self.assertIn(p["room"], rooms)

    def test_a_candle_at_most_once_an_hour(self):
        c = self.a["candle"]
        self.assertGreaterEqual(c["min_gap_s"], 3600)
        self.assertTrue(0 < c["chance"] < 1)
        self.assertGreaterEqual(c["check_s"], 10)
        self.assertTrue(cells(self.world, "candle"))

    def test_the_fallbacks_in_ambient_js_match_the_world(self):
        src = (JS / "ambient.js").read_text(encoding="utf-8")
        for kind, row in self.a.items():
            for key, val in row.items():
                want = f'"{val}"' if isinstance(val, str) else str(val)
                self.assertRegex(src, rf"{kind}: \{{[^}}]*\b{key}: {re.escape(want)}(?![\w.])", f"{kind}.{key}")

    def test_the_browser_wires_it_in(self):
        main = (JS / "main.js").read_text(encoding="utf-8")
        self.assertIn('import { createAmbient } from "./ambient.js";', main)
        self.assertIn("w.life = createAmbient(", main)
        self.assertIn("state.life.tick()", main)  # kept in state.life: w.life is cleared while another level is shown
        iso = (JS / "iso.js").read_text(encoding="utf-8")
        for call in ("life?.candleOut(x, y)", "life?.ripplesAt(x, y", "life?.loosePage()"):
            self.assertIn(call, iso)
        self.assertIn("flourishAt", iso)


SIM = r"""
const W = __WORLD__;
const tileAt = (x, y) => { const ch = W.map[y]?.[x]; return ch === undefined ? null : { ch, id: W.legend[ch], def: W.tiles[W.legend[ch]] }; };
const roomAt = (x, y) => W.rooms.find(({ rect: [rx, ry, w, h] }) => x >= rx && x < rx + w && y >= ry && y < ry + h);
let seed = 7;
const random = () => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; };
let T = 0; const now = () => T;
const logs = [];
const log = (s) => logs.push([T, s]);
const cellsOf = (tid) => { const o = []; W.map.forEach((row, y) => [...row].forEach((ch, x) => { if (W.legend[ch] === tid) o.push([x, y]); })); return o; };
const res = {};

// ---- ripples and candles, six hours with Tally far from every candle
{
  const ppl = { player: { x: 26, y: 13 }, tally: { x: 2, y: 9 } };
  const a = createAmbient(W, { tileAt, log, now, random, roomAt, people: () => ppl, cat: () => null });
  const rippleAt = [], outAt = [];
  let n = 0, c = 0, maxAt = 0;
  for (T = 0; T <= 6 * 3600 * 1000; T += 500) {
    a.tick();
    if (a.state.counts.ripple > n) { n = a.state.counts.ripple; rippleAt.push(T); }
    maxAt = Math.max(maxAt, a.state.ripples.length);
    if (a.state.counts.candle > c) { c = a.state.counts.candle; outAt.push([T, a.state.candle.x, a.state.candle.y]); }
    // two hours in, Tally walks past the candle that is out
    if (T === 2 * 3600 * 1000 && a.state.candle) { ppl.tally = { x: a.state.candle.x + 1, y: a.state.candle.y }; }
    if (T === 2 * 3600 * 1000 + 1000) ppl.tally = { x: 2, y: 9 };
  }
  res.ripples = { at: rippleAt, maxAt, onPool: a.ripplesAt(-1, -1).length === 0 };
  res.candle = { outAt, relit: a.state.counts.relit, logs: logs.map((l) => l[1]) };
}

// ---- the cat and the loose pages
{
  const pile = cellsOf("papers").find(([x, y]) => roomAt(x, y)?.id === "outbox");
  const cat = { x: pile[0], y: pile[1], mood: "playful", batting: true, path: [], restUntil: 1 };
  const ppl = { player: { x: 40, y: 12 }, tally: { x: 26, y: 3 } };
  let r = 0; // forced rolls: 0 always succeeds
  const a = createAmbient(W, { tileAt, log, now, random: () => r, roomAt, people: () => ppl, cat: () => cat });
  T = 0; a.tick();
  res.page = { first: a.state.page && { from: a.state.page.from, to: a.state.page.to, tile: tileAt(...a.state.page.to).id } };
  const to = a.state.page.to;
  res.page.nearDoor = [[0,0],[1,0],[-1,0],[0,1],[0,-1],[1,1],[1,-1],[-1,1],[-1,-1]].some(([dx, dy]) => tileAt(to[0] + dx, to[1] + dy).id === "door");
  // still there a while later, then back on the pile after it settles and drifts home
  T = 60 * 1000; a.tick(); res.page.stillOut = !!a.state.page;
  T = (W.ambient.page.settle_min_s + 1) * 1000; a.tick();
  T += (W.ambient.page.drift_s + 0.5) * 1000; a.tick();
  res.page.back = !a.state.page;
  // a new visit inside the cooldown: no page
  cat.restUntil = 2; a.tick(); res.page.inCooldown = !!a.state.page;
  // after the cooldown, a new visit
  T += W.ambient.page.cooldown_s * 1000; cat.restUntil = 3; a.tick(); res.page.afterCooldown = !!a.state.page;
  // the same visit again never rolls twice
  const before = a.state.counts.page; a.state.page = null; T += W.ambient.page.cooldown_s * 1000; a.tick();
  res.page.sameVisit = a.state.counts.page - before;
  // not playful, or not batting: nothing
  T += W.ambient.page.cooldown_s * 1000; cat.mood = "curious"; cat.restUntil = 4; a.tick(); res.page.curious = !!a.state.page;
  cat.mood = "playful"; cat.batting = false; cat.restUntil = 5; a.tick(); res.page.notBatting = !!a.state.page;
  res.page.count = a.state.counts.page;
}

// ---- the imp's flourish at the notice board
{
  T = 0;
  const ppl = { player: { x: 26, y: 13 }, tally: { x: 26, y: 3 } };
  const d = createDenizens(W, { tileAt, log, now: () => T, clock: () => T, roomAt, people: () => ppl });
  d.errandBack({ errand: "e1", title: "A report" });
  let start = null, left = null, flourishes = 0, wasF = false;
  for (; T < 120 * 1000; T += 150) {
    d.tick(false);
    const f = d.imp.job?.kind === "flourish";
    if (f && !wasF) { flourishes++; start = T; res.impBoard = Math.max(...[[1,0],[-1,0],[0,1],[0,-1]].map(([dx, dy]) => tileAt(d.imp.x + dx, d.imp.y + dy).id === "notice_board" ? 1 : 0)); }
    if (!f && wasF) left = T;
    wasF = f;
  }
  res.imp = { flourishes, held: left - start, hidden: d.imp.hidden, ms: FLOURISH_MS };
}
return JSON.stringify(res);
"""


def run_sim(world):
    def strip(src):
        src = re.sub(r"^import .*$", "", src, flags=re.M)
        return re.sub(r"^export ", "", src, flags=re.M)

    src = strip((JS / "ambient.js").read_text(encoding="utf-8"))
    # denizens.js declares STEPS4/STEPS8 too: give it its own scope
    den = strip((JS / "denizens.js").read_text(encoding="utf-8"))
    den = "const { createDenizens, FLOURISH_MS } = (() => {\n" + den + "\nreturn { createDenizens, FLOURISH_MS };\n})();\n"
    script = "(() => {\n" + src + "\n" + den + SIM.replace("__WORLD__", json.dumps(world)) + "\n})()"
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
        f.write(script)
    try:
        done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=120)
    finally:
        Path(f.name).unlink()
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


@unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
class ScriptsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.world = load_world()
        cls.res = run_sim(cls.world)
    def test_ripple_timing(self):
        r, cfg = self.res["ripples"], self.world["ambient"]["ripple"]
        at = r["at"]
        hours = 6
        self.assertGreaterEqual(len(at), hours * 3600 // cfg["max_s"] - 2)
        self.assertLessEqual(len(at), hours * 3600 // cfg["min_s"] + 1)
        gaps = [b - a for a, b in zip(at, at[1:])]
        self.assertGreaterEqual(min(gaps), cfg["min_s"] * 1000 - 500)
        self.assertLessEqual(r["maxAt"], cfg["max_at_once"])

    def test_candle_once_an_hour_and_relit_by_tally(self):
        c, gap = self.res["candle"], self.world["ambient"]["candle"]["min_gap_s"] * 1000
        times = [t for t, _, _ in c["outAt"]]
        self.assertTrue(times, "a candle should gutter at some point in six hours")
        self.assertGreaterEqual(times[0], gap)  # not in the first hour of a session
        self.assertTrue(all(b - a >= gap for a, b in zip(times, times[1:])))
        # it stayed out until Tally passed at two hours, then a later one stays out to the end: at most 2 in 6 h
        self.assertEqual(c["relit"], 1)
        self.assertLessEqual(len(times), 2)
        for _, x, y in c["outAt"]:
            self.assertEqual(self.world["legend"][self.world["map"][y][x]], "candle")

    def test_loose_page(self):
        p = self.res["page"]
        self.assertIsNotNone(p["first"])
        self.assertIn(p["first"]["tile"], ("floor", "floor_glint"))  # plain floor: it blocks nothing
        fx, fy = p["first"]["from"]
        tx, ty = p["first"]["to"]
        self.assertEqual(max(abs(fx - tx), abs(fy - ty)), 1)  # one tile
        self.assertFalse(p["nearDoor"])
        self.assertTrue(p["stillOut"])
        self.assertTrue(p["back"])
        self.assertFalse(p["inCooldown"])
        self.assertTrue(p["afterCooldown"])
        self.assertEqual(p["sameVisit"], 0)
        self.assertFalse(p["curious"])
        self.assertFalse(p["notBatting"])

    def test_the_drawing_code_parses(self):
        """iso.js, renderer.js and main.js draw these events but need a browser to run: check they parse."""
        for name in ("iso.js", "palette.js", "renderer.js", "main.js"):
            src = re.sub(r"^import .*$", "", (JS / name).read_text(encoding="utf-8"), flags=re.M)
            src = re.sub(r"^export ", "", src, flags=re.M)
            script = f"try {{ new Function({json.dumps(src)}); 'ok' }} catch (e) {{ String(e) }}"
            with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
                f.write(script)
            try:
                done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=60)
            finally:
                Path(f.name).unlink()
            self.assertEqual(done.stdout.strip(), "ok", f"{name}: {done.stdout}{done.stderr}")

    def test_imp_flourish(self):
        i = self.res["imp"]
        self.assertEqual(i["flourishes"], 1)  # once per report
        self.assertEqual(self.res["impBoard"], 1)  # at the notice board
        self.assertGreaterEqual(i["held"], i["ms"])
        self.assertLess(i["held"], i["ms"] + 1000)
        self.assertTrue(i["hidden"])  # and then it left


if __name__ == "__main__":
    unittest.main()
