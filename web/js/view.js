// The isometric view's geometry, kept free of the DOM so the tests can run it without a browser:
// integer zoom, screen <-> grid mapping, and depth sorting by footprint.
//
// Zoom: whole steps only (ZOOMS), drawn nearest-neighbour, so a pixel of art is always a whole
// square of screen pixels. The default suits the window; the choice is remembered (main.js).
//
// Footprints: a piece of furniture that spans several cells (the map table, a run of shelves, the
// desk and its two ends, the fireplace and its cheeks) sorts as one box covering all its cells, not
// cell by cell. A tile joins one when its `iso.footprint` names a group: touching cells whose tiles
// name the same group are one object. No footprint means 1x1, as before.

export const TW = 64; // tile width on screen (diamond)
export const TH = 32; // tile height on screen

export const ZOOMS = [1, 2, 3, 4];

// Whole-step zoom for a canvas of w x h CSS pixels: about 960x540 of view per step.
export function defaultZoom(w, h) {
  return clampZoom(Math.floor(Math.min(w / 960, h / 540)));
}

export function clampZoom(z) {
  const n = Math.round(Number(z));
  if (!Number.isFinite(n)) return ZOOMS[0];
  return Math.min(ZOOMS[ZOOMS.length - 1], Math.max(ZOOMS[0], n));
}

export function stepZoom(z, dir) {
  return clampZoom(clampZoom(z) + (dir > 0 ? 1 : dir < 0 ? -1 : 0));
}

// grid -> world pixels (centre of the tile's diamond), at zoom 1
export function toScreen(x, y) {
  return [(x - y) * (TW / 2), (x + y) * (TH / 2)];
}

// The canvas origin for a camera at world pixel cam: snapped to whole device pixels, so the
// nearest-neighbour art never lands between pixels and shimmers while the camera eases.
export function originFor(w, h, cam, zoom, dpr = 1) {
  const snap = (v) => Math.round(v * dpr) / dpr;
  return [snap(w / 2 - cam[0] * zoom), snap(h / 2 - cam[1] * zoom + 20)];
}

// canvas (CSS) pixel -> world pixel at zoom 1
export function toWorld(mx, my, origin, zoom) {
  return [(mx - origin[0]) / zoom, (my - origin[1]) / zoom];
}

// canvas (CSS) pixel -> the grid cell whose diamond holds it
export function pickCell(mx, my, origin, zoom) {
  const [wx, wy] = toWorld(mx, my, origin, zoom);
  return { x: Math.round((wx / (TW / 2) + wy / (TH / 2)) / 2), y: Math.round((wy / (TH / 2) - wx / (TW / 2)) / 2) };
}

// ---------- footprints ----------

// Groups of touching cells whose tiles share a footprint name. Returns a Map "x,y" -> box, where
// box = { x0, y0, x1, y1, cells } covers cells x0..x1-1, y0..y1-1. Cells with no footprint are left out.
export function footprints(map, legend, footprintOf) {
  const out = new Map();
  for (let y = 0; y < map.length; y++) {
    for (let x = 0; x < map[y].length; x++) {
      const key = `${x},${y}`;
      const name = footprintOf(legend[map[y][x]]);
      if (!name || out.has(key)) continue;
      const box = { x0: x, y0: y, x1: x + 1, y1: y + 1, cells: [] };
      const todo = [[x, y]];
      out.set(key, box);
      while (todo.length) {
        const [cx, cy] = todo.pop();
        box.cells.push([cx, cy]);
        box.x0 = Math.min(box.x0, cx); box.y0 = Math.min(box.y0, cy);
        box.x1 = Math.max(box.x1, cx + 1); box.y1 = Math.max(box.y1, cy + 1);
        for (const [nx, ny] of [[cx + 1, cy], [cx - 1, cy], [cx, cy + 1], [cx, cy - 1]]) {
          const k = `${nx},${ny}`;
          if (out.has(k) || ny < 0 || ny >= map.length || nx < 0 || nx >= map[ny].length) continue;
          if (footprintOf(legend[map[ny][nx]]) !== name) continue;
          out.set(k, box);
          todo.push([nx, ny]);
        }
      }
      box.cells.sort((a, b) => a[0] + a[1] - (b[0] + b[1]) || a[0] - b[0]);
    }
  }
  return out;
}

// A box for something on one cell, or a figure at a fractional position.
export function cellBox(x, y) {
  return { x0: x, y0: y, x1: x + 1, y1: y + 1 };
}

// Their columns on screen overlap (otherwise the order between them does not show).
function sideBySide(a, b) {
  return (a.x1 - a.y0) <= (b.x0 - b.y1) || (b.x1 - b.y0) <= (a.x0 - a.y1);
}

// a has to be drawn before b. Boxes are half-open; a figure (item.figure) inside a piece of
// furniture's footprint is sitting or lying on it, so the furniture goes first.
export function drawsBefore(a, b) {
  const A = a.box, B = b.box;
  const inside = (p, q) => p.x0 >= q.x0 && p.x1 <= q.x1 + 1e-9 && p.y0 >= q.y0 && p.y1 <= q.y1 + 1e-9;
  if (b.figure && !a.figure && a.group && inside(B, A)) return true;
  if (a.figure && !b.figure && b.group && inside(A, B)) return false;
  if (sideBySide(A, B)) return false;
  const aBehind = A.x1 <= B.x0 + 1e-9 || A.y1 <= B.y0 + 1e-9;
  const bBehind = B.x1 <= A.x0 + 1e-9 || B.y1 <= A.y0 + 1e-9;
  return aBehind && !bBehind;
}

// Back-to-front order. Items: { depth, x, box, group?, figure? }. Everything starts in depth order
// (x + y, as before); then each piece of furniture with a footprint, and after them each figure,
// is moved to the nearest place that puts it after everything it stands in front of and before
// everything it stands behind. Single tiles keep their order among themselves. If no place fits
// (a figure wedged between two objects that overlap oddly) the item keeps its depth-order place.
// Back to front: a topological sort. Each thing comes after everything it stands in front of
// (drawsBefore), otherwise in depth order (x + y, then x, then as given), so single tiles keep their
// order. A long piece (a run of shelves) can need to come after something at its far end and before
// something at its near end; inserting it into a depth-sorted list could not always do both, and it
// was then drawn under things standing in front of it. Pairs are compared only when their depth spans
// come within NEAR of each other. Same as depth_order in godot/world/view.gd.
export const NEAR = 8;

export function depthOrder(items) {
  const list = items.map((it, i) => [it, i]).sort((a, b) => a[0].depth - b[0].depth || a[0].x - b[0].x || a[1] - b[1]).map((e) => e[0]);
  const n = list.length;
  const lo = list.map((it) => it.box.x0 + it.box.y0), hi = list.map((it) => it.box.x1 + it.box.y1);
  const after = list.map(() => []), need = list.map(() => 0);
  for (let i = 0; i < n; i++) {
    for (let j = i + 1; j < n; j++) {
      if (lo[j] - hi[i] > NEAR) break; // sorted by depth: everything after j is further still
      if (drawsBefore(list[i], list[j])) { after[i].push(j); need[j]++; }
      else if (drawsBefore(list[j], list[i])) { after[j].push(i); need[i]++; }
    }
  }
  // Kahn's algorithm, always taking the earliest ready item in depth order
  const ready = [];
  for (let i = 0; i < n; i++) if (need[i] === 0) ready.push(i);
  const done = new Array(n).fill(false), out = [];
  while (out.length < n) {
    const i = ready.length ? ready.shift() : done.indexOf(false); // contradictions: the earliest left
    if (done[i]) continue;
    done[i] = true;
    out.push(list[i]);
    for (const k of after[i]) {
      if (--need[k] === 0 && !done[k]) {
        let at = 0;
        while (at < ready.length && ready[at] < k) at++;
        ready.splice(at, 0, k);
      }
    }
  }
  return out;
}

// Move s within list (already holding it) to satisfy its before/after constraints.
export function placeAmong(list, s) {
  const at = list.indexOf(s);
  list.splice(at, 1);
  let lo = -1, hi = list.length;
  for (let i = 0; i < list.length; i++) {
    const o = list[i];
    if (drawsBefore(o, s)) lo = Math.max(lo, i);
    else if (drawsBefore(s, o)) hi = Math.min(hi, i);
  }
  const pos = lo < hi ? Math.min(Math.max(at, lo + 1), hi) : at;
  list.splice(pos, 0, s);
  return pos;
}
