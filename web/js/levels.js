// Levels: the stair rules, kept free of the page so tests can run them (tests/test_levels.py).
// world.stairs is a list of flights: { at: [x, y], level, to: [x, y], to_level }. Stepping onto `at` on
// `level` lands you on `to` on `to_level`. Every flight has a way back (the map check makes sure).

export const GROUND = 0;

// The flight that starts at (x, y) on `level`, or undefined.
export function stairAt(stairs, x, y, level) {
  return (stairs || []).find((s) => (s.level || 0) === level && s.at[0] === x && s.at[1] === y);
}

// The stairs on level `from` that lead straight to level `to` (one flight; there are two levels so far).
export function stairsToward(stairs, from, to) {
  return (stairs || []).filter((s) => (s.level || 0) === from && s.to_level === to);
}

// Take a flight: the figure is put on the landing, on the other level, standing (a step clears a pose).
// rx/ry (where it is drawn) jump too, so nobody is seen sliding across the map between levels.
export function land(e, flight) {
  e.x = e.rx = flight.to[0];
  e.y = e.ry = flight.to[1];
  e.level = flight.to_level;
  e.pose = null;
  return flight.to_level > (flight.level || 0) ? "up" : "down";
}
