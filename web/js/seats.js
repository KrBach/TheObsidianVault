// Sitting and lying spots hold one at a time. Tally, the owner and Vellum never share a cushion,
// chair or patch of floor; the one exception is the cat asleep on a sitter's lap (denizens.js).
// main.js uses these to settle Tally and the owner; the cat keeps the same rule in denizens.js.

const STEPS8 = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]];

// Is (x, y) taken by any of `others` ({x, y} or null)?
export function taken(x, y, others) {
  return others.some((o) => o && o.x === x && o.y === y);
}

// The spots from `cells` that nobody in `others` is on.
export function freeSpots(cells, others) {
  return cells.filter(([x, y]) => !taken(x, y, others));
}

// The nearest free cell right beside `at` where ok(x, y): straight steps first, then diagonals.
export function besideFree(at, ok, others) {
  for (const [dx, dy] of STEPS8) {
    const x = at[0] + dx, y = at[1] + dy;
    if (ok(x, y) && !taken(x, y, others)) return [x, y];
  }
  return null;
}
