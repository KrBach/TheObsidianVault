// Small life in the vault: ripples on the still pool, a page the cat knocks loose, and a reading candle
// that now and then gutters out until Tally passes it. Scripted here, drawn in code, no model calls.
//
// Everything is rare and quiet, and none of it changes the map: a ripple is drawn on the pool, a drifted
// page is drawn on the floor beside its pile (pages never block anyone), and an out candle is the same
// candle tile drawn unlit. So nothing here can block a doorway or anyone's way.
//
// The rates are `ambient` in world/vault.json (the numbers below are only fallbacks). The imp's flourish
// at the notice board lives with the imp in denizens.js (`FLOURISH_MS`).

export const AMBIENT_DEFAULTS = {
  // a ripple every 45 s to 3 min on one pool tile, fading over 6 s; never more than two at once
  ripple: { min_s: 45, max_s: 180, life_s: 6, max_at_once: 2 },
  // while the playful cat bats at the pages in the Outbox: one roll per visit, a page drifts one tile,
  // lies there 3 to 8 minutes and drifts back; at most one loose page, and none within 5 min of the last
  page: { room: "outbox", chance: 0.35, cooldown_s: 300, drift_s: 1.8, settle_min_s: 180, settle_max_s: 480 },
  // one roll a minute, only once an hour has passed since the last one (or since the game opened):
  // one reading candle goes out and stays out until Tally walks past it (next to it, or on it)
  candle: { check_s: 60, chance: 0.1, min_gap_s: 3600 },
};

const STEPS4 = [[1, 0], [-1, 0], [0, 1], [0, -1]];
const STEPS8 = [...STEPS4, [1, 1], [1, -1], [-1, 1], [-1, -1]];
const FLOORS = new Set(["floor", "floor_glint"]);

export function createAmbient(world, api) {
  const { tileAt, log = () => {}, now = () => performance.now(), random = Math.random,
          people = () => ({}), roomAt = () => null, cat = () => null } = api;
  const cfg = {};
  for (const k of Object.keys(AMBIENT_DEFAULTS)) cfg[k] = { ...AMBIENT_DEFAULTS[k], ...(world.ambient?.[k] || {}) };
  const S = 1000;
  const id = (x, y) => tileAt(x, y)?.id;
  const cellsOf = (tid) => {
    const out = [], m = world.map; // read each time: Tally can rearrange the vault
    for (let y = 0; y < m.length; y++) for (let x = 0; x < m[y].length; x++) if (id(x, y) === tid) out.push([x, y]);
    return out;
  };
  const span = (a, b) => (a + random() * (b - a)) * S;
  const pick = (list) => list[Math.floor(random() * list.length)];
  const isDoor = (x, y) => id(x, y) === "door";
  const nearDoor = (x, y) => isDoor(x, y) || STEPS8.some(([dx, dy]) => isDoor(x + dx, y + dy));
  const fixed = () => [world.spawn, world.exit, world.tally].filter(Boolean).map(([x, y]) => `${x},${y}`);
  // where a loose page may come to rest: plain floor, away from doors, the bell, the mat and the way in
  const restOk = (x, y) => FLOORS.has(id(x, y)) && !nearDoor(x, y) &&
    !STEPS8.some(([dx, dy]) => ["bell", "mat"].includes(id(x + dx, y + dy))) && !fixed().includes(`${x},${y}`);

  const t0 = now();
  const st = {
    ripples: [],                                           // {x, y, born, ox, oy}
    nextRipple: t0 + span(cfg.ripple.min_s / 3, cfg.ripple.max_s / 2), // a first one fairly soon after you come in
    page: null,                                            // {from, to, at, back, done}
    lastPage: -Infinity,
    batVisit: null,                                        // the cat's current batting visit, rolled once
    candle: null,                                          // {x, y, at}: the one that is out
    lastCandle: t0,                                        // an hour into the session before the first
    nextCandleCheck: t0 + cfg.candle.check_s * S,
    counts: { ripple: 0, page: 0, candle: 0, relit: 0 },
  };

  function ripples(t) {
    const life = cfg.ripple.life_s * S;
    st.ripples = st.ripples.filter((r) => t - r.born < life && id(r.x, r.y) === "pool");
    if (t < st.nextRipple) return;
    st.nextRipple = t + span(cfg.ripple.min_s, cfg.ripple.max_s);
    if (st.ripples.length >= cfg.ripple.max_at_once) return;
    const pools = cellsOf("pool");
    if (!pools.length) return;
    const [x, y] = pick(pools);
    st.ripples.push({ x, y, born: t, ox: (random() - 0.5) * 14, oy: (random() - 0.5) * 5 });
    st.counts.ripple++;
  }

  function pages(t) {
    const p = st.page;
    if (p) {
      if (!FLOORS.has(id(...p.to)) || id(...p.from) !== "papers") { st.page = null; return; } // the vault was rearranged
      if (!p.back && t >= p.settle) p.back = t;                     // drifts home
      if (p.back && t - p.back >= cfg.page.drift_s * S) st.page = null;
      return;
    }
    const c = cat();
    const batting = c && c.batting && c.mood === "playful" && !c.path?.length && id(c.x, c.y) === "papers" &&
      (roomAt(c.x, c.y)?.id || "") === cfg.page.room;
    if (!batting) { st.batVisit = null; return; }
    const visit = `${c.x},${c.y},${Math.round(c.restUntil || 0)}`;
    if (st.batVisit === visit) return;                              // one roll per visit
    st.batVisit = visit;
    if (t - st.lastPage < cfg.page.cooldown_s * S || random() >= cfg.page.chance) return;
    const ppl = people();
    const spots = STEPS8.map(([dx, dy]) => [c.x + dx, c.y + dy])
      .filter(([x, y]) => restOk(x, y) && !Object.values(ppl).some((q) => q && q.x === x && q.y === y));
    if (!spots.length) return;
    st.page = { from: [c.x, c.y], to: pick(spots), at: t, settle: t + span(cfg.page.settle_min_s, cfg.page.settle_max_s), back: 0 };
    st.lastPage = t;
    st.counts.page++;
    const me = ppl.player;
    if (me && roomAt(me.x, me.y) === roomAt(c.x, c.y)) log(`${world.creatures?.cat?.call || "The cat"} bats a page off the pile. It drifts to the floor.`, "action");
  }

  const nextTo = (p, x, y) => !!p && Math.max(Math.abs(p.x - x), Math.abs(p.y - y)) <= 1;

  function candles(t) {
    const c = st.candle, ppl = people();
    if (c) {
      if (id(c.x, c.y) !== "candle") { st.candle = null; return; } // cleared or moved: nothing to relight
      if (nextTo(ppl.tally, c.x, c.y)) {
        st.candle = null;
        st.counts.relit++;
        const me = ppl.player;
        if (me && roomAt(me.x, me.y) === roomAt(c.x, c.y)) log("Tally relights the reading candle in passing.", "action");
      }
      return;
    }
    if (t < st.nextCandleCheck) return;
    st.nextCandleCheck = t + cfg.candle.check_s * S;
    if (t - st.lastCandle < cfg.candle.min_gap_s * S || random() >= cfg.candle.chance) return;
    // not one Tally is standing by (it would relight at once)
    const list = cellsOf("candle").filter(([x, y]) => !nextTo(ppl.tally, x, y));
    if (!list.length) return;
    const [x, y] = pick(list);
    st.candle = { x, y, at: t };
    st.lastCandle = t;
    st.counts.candle++;
    const me = ppl.player;
    if (me && roomAt(me.x, me.y) === roomAt(x, y)) log("A reading candle gutters, and goes out.", "action");
  }

  return {
    state: st,
    config: cfg,
    tick() { const t = now(); ripples(t); pages(t); candles(t); },
    // for the renderer, all in the same clock as now()
    ripplesAt(x, y, t = now()) {
      const life = cfg.ripple.life_s * S;
      return st.ripples.filter((r) => r.x === x && r.y === y && t - r.born < life)
        .map((r) => ({ age: (t - r.born) / life, ox: r.ox, oy: r.oy }));
    },
    candleOut: (x, y) => !!st.candle && st.candle.x === x && st.candle.y === y,
    // the loose page, where it is drawn now: {from, x, y} in tiles (between the pile and its spot while drifting)
    loosePage(t = now()) {
      const p = st.page;
      if (!p) return null;
      const d = cfg.page.drift_s * S;
      let k = Math.min(1, (t - p.at) / d);
      if (p.back) k = 1 - Math.min(1, (t - p.back) / d);
      const ease = k * k * (3 - 2 * k);
      return { from: p.from, x: p.from[0] + (p.to[0] - p.from[0]) * ease, y: p.from[1] + (p.to[1] - p.from[1]) * ease,
               lift: Math.sin(Math.PI * k) * 6, spin: ease * 1.4 };
    },
  };
}
