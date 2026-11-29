"""Seats hold one at a time: Tally, OWNER and Vellum never share a cushion, chair or patch of floor (the one
exception is the cat asleep on a sitter's lap).

The rules live in the browser: web/js/seats.js (used by main.js to settle Tally and OWNER) and the cat in
web/js/denizens.js. Where macOS's JavaScript runner (osascript) is present they are run against the
served world, on the Hearth cushion where the bug was seen.

Run: python3 -m unittest discover -s tests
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

SIM = r"""
const W = __WORLD__;
const CUSHION = __CUSHION__;
const tileAt = (x, y) => { const ch = W.map[y]?.[x]; return ch === undefined ? null : { ch, id: W.legend[ch], def: W.tiles[W.legend[ch]] }; };
const roomAt = (x, y) => W.rooms.find(({ rect: [rx, ry, w, h] }) => x >= rx && x < rx + w && y >= ry && y < ry + h);
let seed = 11;
Math.random = () => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; };
let T = 0; const now = () => T;
const res = {};
const [cx, cy] = CUSHION;
const open = (x, y) => { const t = tileAt(x, y); return !!(t && t.def && !t.def.solid); };
const nb = [[1, 0], [-1, 0], [0, 1], [0, -1]].map(([dx, dy]) => [cx + dx, cy + dy]).find(([x, y]) => open(x, y));

// ---- seats.js
res.taken = [taken(1, 2, [null, { x: 1, y: 2 }]), taken(1, 2, [{ x: 2, y: 2 }])];
res.free = freeSpots([[1, 1], [2, 2]], [{ x: 2, y: 2 }, null]);
res.beside = besideFree([5, 5], (x, y) => x >= 5, [{ x: 6, y: 5 }]);

// ---- the cat, with Tally sitting on its cushion for three hours: it never settles on them
{
  const ppl = { player: { x: 26, y: 13 }, tally: { x: cx, y: cy, pose: { how: "sit" } } };
  const d = createDenizens(W, { tileAt, log: () => {}, now, clock: () => 1e12 + T, people: () => ppl, roomAt });
  let shared = 0, steps = 0;
  for (T = 0; T < 3 * 3600 * 1000; T += 250) {
    d.tick(false);
    steps++;
    if (!d.cat.lap && d.cat.x === cx && d.cat.y === cy && !d.cat.path.length) shared++;
  }
  res.withTally = { shared, steps };
}

// ---- the same three hours with nobody there: it does use the cushion (so the test above means something)
{
  T = 0; // the cat's first rest is counted from when it is made
  const ppl = { player: { x: 26, y: 13 }, tally: { x: 2, y: 9 } };
  const d = createDenizens(W, { tileAt, log: () => {}, now, clock: () => 1e12 + T, people: () => ppl, roomAt });
  let on = 0;
  for (T = 0; T < 3 * 3600 * 1000; T += 250) { d.tick(false); if (d.cat.x === cx && d.cat.y === cy && !d.cat.path.length) on++; }
  res.alone = on;
}

// ---- the cat walking onto its cushion when the owner sits down there just before it arrives
{
  T = 0;
  const ppl = { player: { x: cx, y: cy, pose: { how: "sit" } }, tally: { x: 2, y: 9 } };
  const d = createDenizens(W, { tileAt, log: () => {}, now, clock: () => 1e12 + T, people: () => ppl, roomAt });
  Object.assign(d.cat, { x: nb[0], y: nb[1], mood: "sleepy", path: [[cx, cy]], goal: { at: [cx, cy], sleep: true },
                         nextStep: 0, follow: null, come: null, lap: null, lapOdds: { player: 0, tally: 0 } });
  let shared = 0;
  for (T = 0; T < 120 * 1000; T += 100) { d.tick(false); if (!d.cat.lap && d.cat.x === cx && d.cat.y === cy && !d.cat.path.length) shared++; }
  res.arrive = { shared, at: [d.cat.x, d.cat.y] };
}
return JSON.stringify(res);
"""


def strip(src):
    src = re.sub(r"^import .*$", "", src, flags=re.M)
    return re.sub(r"^export ", "", src, flags=re.M)


def run_sim(world, cushion):
    seats = strip((JS / "seats.js").read_text(encoding="utf-8"))
    seats = "const { taken, freeSpots, besideFree } = (() => {\n" + seats + "\nreturn { taken, freeSpots, besideFree };\n})();\n"
    den = strip((JS / "denizens.js").read_text(encoding="utf-8"))
    den = "const { createDenizens } = (() => {\n" + den + "\nreturn { createDenizens };\n})();\n"
    body = SIM.replace("__WORLD__", json.dumps(world)).replace("__CUSHION__", json.dumps(list(cushion)))
    script = "(() => {\n" + seats + den + body + "\n})()"
    with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as f:
        f.write(script)
    try:
        done = subprocess.run(["osascript", "-l", "JavaScript", f.name], capture_output=True, text=True, timeout=180)
    finally:
        Path(f.name).unlink()
    if done.returncode:
        raise AssertionError(done.stderr)
    return json.loads(done.stdout)


class WiringTest(unittest.TestCase):
    """main.js settles Tally and OWNER through seats.js, counting the cat (when not on a lap) as taking a seat."""

    def test_main_uses_the_seat_rules(self):
        main = (JS / "main.js").read_text(encoding="utf-8")
        self.assertIn('from "./seats.js"', main)
        self.assertIn("const catSpot = (level = ctxLevel) =>", main)  # the cat holds a seat on the ground floor only
        settle = main[main.index("function settleTally("):main.index("function applyIntent(")]
        self.assertIn("catSpot()", settle)
        self.assertIn("freeSpots(restTiles(how, item), others)", settle)
        self.assertIn("besideFree(", settle)
        rest = main[main.index("function restKey("):main.index("function walkTo(")]
        self.assertIn("catSpot()", rest)


@unittest.skipUnless(shutil.which("osascript"), "needs macOS's JavaScript runner")
class SeatsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.world = load_world()
        hearth = [c for c in cells(cls.world, "cushion")]
        cls.cushion = hearth[0]
        cls.res = run_sim(cls.world, cls.cushion)

    def test_seat_helpers(self):
        self.assertEqual(self.res["taken"], [True, False])
        self.assertEqual(self.res["free"], [[1, 1]])
        self.assertEqual(self.res["beside"], [5, 6])  # (6,5) is taken: the next straight step that fits

    def test_cat_never_settles_on_someone_sitting_on_its_cushion(self):
        self.assertEqual(self.res["withTally"]["shared"], 0)

    def test_the_cat_uses_the_cushion_when_it_is_free(self):
        self.assertGreater(self.res["alone"], 0)

    def test_someone_sits_down_first_and_the_cat_goes_elsewhere(self):
        self.assertEqual(self.res["arrive"]["shared"], 0)
        self.assertNotEqual(tuple(self.res["arrive"]["at"]), tuple(self.cushion))
