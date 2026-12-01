// Drop-in sprites from the assets folder (docs/tile-spec.md).
//
// A PNG named after a tile id in world/tiles.json, put in web/assets/ (for example
// web/assets/wall.png or web/assets/shelf.png), replaces how that tile is drawn: the code-drawn
// placeholder, or the sprite named in its `iso` block. The server lists the folder once when it
// sends the world (`world.assets`, obsidian_vault/assets.py), so a missing file is never requested.
// A file that fails to load is dropped with one warning and the tile keeps its current art.
// Kept free of the DOM (the image maker is passed in) so the tests can run it without a browser.
//
// Self-lit mask: an optional <tile id>_glow.png beside the sprite, the same size. Where the mask is
// opaque, that part of the sprite is drawn at full colour, without the room's light (flames, candle
// tips, glowing runes). Only the mask's alpha counts. No mask: the sprite is lit as before. A mask
// that fails to load, or does not match the sprite's size, is dropped with one warning.

export const ASSET_DIR = "assets/";

// The file name for a tile id: the id itself, lower case, ".png".
export function assetName(id) {
  return `${id}.png`;
}

// The self-lit mask's file name for a tile id.
export function glowName(id) {
  return `${id}_glow.png`;
}

// Variety: <tile id>_v1.png up to _v9.png beside <tile id>.png. Each cell picks one by its position,
// so it never changes; the plain file stays BASE_WEIGHT times as common as each variant.
export const MAX_VARIANTS = 9;
export const BASE_WEIGHT = 3;

// The plan key (and file stem) of a tile's n-th variety file.
export function variantName(id, n) {
  return `${id}_v${n}`;
}

// tile id -> path, for every tile that has a file in the listing (and its _v1.._v9 files, when the
// plain file is there).
// Where a drop-in file is: web/assets/, or the chosen art version's folder (world.asset_paths).
export function assetPath(name, paths) {
  return (paths && paths[name]) || ASSET_DIR + name;
}

// The id whose file a tile draws: its own, else its iso.assetFrom's (the fireplace's right cheek
// borrows the left one's), else "".
export function assetFromId(id, tiles, have) {
  if (have.has(assetName(id))) return id;
  const from = tiles && tiles[id] && tiles[id].iso && tiles[id].iso.assetFrom;
  return from && have.has(assetName(from)) ? from : "";
}

export function assetPlan(tiles, files, paths) {
  const have = new Set(files || []);
  const plan = {};
  const ids = Object.keys(tiles || {});
  if (ids.includes("wall")) ids.push(...WALL_VARIANTS); // wall_left.png and so on (see above)
  for (const id of ids) {
    const from = assetFromId(id, tiles, have);
    if (!from) continue;
    plan[id] = assetPath(assetName(from), paths);
    for (let n = 1; n <= MAX_VARIANTS; n++) {
      const v = variantName(id, n);
      if (have.has(assetName(v))) plan[v] = assetPath(assetName(v), paths);
    }
  }
  return plan;
}

// ---------- wall variants ----------
//
// Walls are one tile id ("wall") in the map, but a drop-in file can differ by orientation. Each wall
// cell's variant is worked out from its four neighbours (a rendering choice only: the map format and
// its rules do not change). Grid directions and where they point on screen:
//   N = (x, y-1) up-right    E = (x+1, y) down-right    S = (x, y+1) down-left    W = (x-1, y) up-left
// A neighbour that is a wall or a door joins the wall; a door is a gap in a wall line, not its end.
//   two opposite   E+W: wall_right (a run along x, like a room's back-right wall)
//                  N+S: wall_left  (a run along y, like a room's back-left wall)
//                  either with a door as one of the two: wall_right_door / wall_left_door (the jamb)
//   two at a bend  S+E: wall_corner_inner (top of the screen: a room's back corner, seen from inside)
//                  N+W: wall_corner_outer (bottom of the screen: the corner pointing at the camera)
//                  N+E: wall_corner_left, S+W: wall_corner_right (the side corners)
//   one            wall_end;   none: wall_pillar
//   three          wall_tee_<stem>: the arm opposite the missing one, by screen direction (ne, se, sw, nw)
//   four           wall_cross
export const WALL_VARIANTS = [
  "wall_left", "wall_right", "wall_left_door", "wall_right_door",
  "wall_corner_inner", "wall_corner_outer", "wall_corner_left", "wall_corner_right",
  "wall_end", "wall_pillar", "wall_tee_ne", "wall_tee_se", "wall_tee_sw", "wall_tee_nw", "wall_cross",
];
const JOINS = new Set(["wall", "door"]);
const CORNERS = { ES: "wall_corner_inner", NW: "wall_corner_outer", EN: "wall_corner_left", SW: "wall_corner_right" };
const SCREEN = { N: "ne", E: "se", S: "sw", W: "nw" };
const OPPOSITE = { N: "S", S: "N", E: "W", W: "E" };

// The variant name for the wall at (x, y) in a map (rows of legend characters).
export function wallVariant(map, legend, x, y) {
  const at = (cx, cy) => (cy >= 0 && cy < map.length && cx >= 0 && cx < map[cy].length ? legend[map[cy][cx]] : null);
  const near = { N: at(x, y - 1), E: at(x + 1, y), S: at(x, y + 1), W: at(x - 1, y) };
  const arms = Object.keys(near).filter((k) => JOINS.has(near[k])).sort().join(""); // e.g. "ENS"
  switch (arms.length) {
    case 0: return "wall_pillar";
    case 1: return "wall_end";
    case 2:
      if (arms === "EW") return near.E === "door" || near.W === "door" ? "wall_right_door" : "wall_right";
      if (arms === "NS") return near.N === "door" || near.S === "door" ? "wall_left_door" : "wall_left";
      return CORNERS[arms];
    case 3: {
      const missing = "ENSW".split("").find((k) => !arms.includes(k));
      return `wall_tee_${SCREEN[OPPOSITE[missing]]}`;
    }
    default: return "wall_cross";
  }
}

// The names to try for a variant, best first: a jamb falls back to its plain run, then every variant
// to the one wall file. After the list comes the code-drawn wall.
export function wallChain(variant) {
  const chain = [variant];
  if (variant.endsWith("_door")) chain.push(variant.slice(0, -5));
  if (variant !== "wall") chain.push("wall");
  return chain;
}

// Every wall cell's variant in a map, as "x,y" -> name; worked out once per map array.
const variantCache = new WeakMap();
export function wallVariants(map, legend) {
  let out = variantCache.get(map);
  if (out) return out;
  out = new Map();
  for (let y = 0; y < map.length; y++) {
    for (let x = 0; x < map[y].length; x++) {
      if (legend[map[y][x]] === "wall") out.set(`${x},${y}`, wallVariant(map, legend, x, y));
    }
  }
  variantCache.set(map, out);
  return out;
}

// tile id -> mask path, for every tile that has both a sprite and a mask in the listing.
export function glowPlan(tiles, files, paths) {
  const have = new Set(files || []);
  const plan = {};
  const ids = Object.keys(tiles || {});
  if (ids.includes("wall")) ids.push(...WALL_VARIANTS); // wall_left_glow.png and so on
  for (const id of ids) {
    const from = assetFromId(id, tiles, have);
    if (from && have.has(glowName(from))) plan[id] = assetPath(glowName(from), paths);
  }
  return plan;
}

export class AssetSprites {
  // plan: tile id -> path; glows: tile id -> mask path (glowPlan).
  // makeImage: () => an object with onload, onerror, src, naturalWidth.
  constructor(plan, makeImage = () => new Image(), warn = (m) => console.warn(m), glows = {}) {
    this.images = {};
    this.failed = new Set();
    this.glows = {};
    this.glowFailed = new Set();
    this.warn = warn;
    for (const [id, path] of Object.entries(plan || {})) {
      const img = makeImage();
      img.onerror = () => this.fail(id, path, "could not be loaded");
      img.onload = () => { if (!img.naturalWidth) this.fail(id, path, "is empty"); };
      this.images[id] = img; // before src: an error can fire at once
      img.src = path;
    }
    for (const [id, path] of Object.entries(glows || {})) {
      if (!this.images[id]) continue; // no sprite (or it already failed): nothing to light
      const img = makeImage();
      img.onerror = () => this.failGlow(id, path, "could not be loaded");
      img.onload = () => { if (!img.naturalWidth) this.failGlow(id, path, "is empty"); };
      this.glows[id] = img;
      img.src = path;
    }
  }

  fail(id, path, why) {
    if (this.failed.has(id)) return;
    this.failed.add(id);
    delete this.images[id];
    delete this.glows[id];
    this.warn(`Sprite ${path} ${why}; tile "${id}" keeps its current art.`);
  }

  failGlow(id, path, why) {
    if (this.glowFailed.has(id)) return;
    this.glowFailed.add(id);
    delete this.glows[id];
    this.warn(`Glow mask ${path} ${why}; tile "${id}" is lit as usual.`);
  }

  // The loaded image for a tile id, or null (not there, still loading, or bad).
  get(id) {
    const img = id && this.images[id];
    return img && img.complete !== false && img.naturalWidth ? img : null;
  }

  // The loaded mask for a tile id, or null. A mask whose size differs from its loaded sprite is
  // dropped here, once, with a warning.
  glow(id) {
    const m = id && this.glows[id];
    if (!m || m.complete === false || !m.naturalWidth) return null;
    const img = this.get(id);
    if (!img) return null;
    if (m.naturalWidth !== img.naturalWidth || m.naturalHeight !== img.naturalHeight) {
      this.failGlow(id, m.src, `is ${m.naturalWidth}x${m.naturalHeight}, not the sprite's ${img.naturalWidth}x${img.naturalHeight}`);
      return null;
    }
    return m;
  }

  // The mask for a sprite image that get() returned, or null.
  glowOf(img) {
    for (const [id, i] of Object.entries(this.images)) if (i === img) return this.glow(id);
    return null;
  }

  // Ids with a file (loaded or still loading), for the test room's list.
  ids() {
    return Object.keys(this.images);
  }
}
