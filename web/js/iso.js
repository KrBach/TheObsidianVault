// Isometric view of the vault.
//
// Every tile is still drawn by name. A tile's `iso` block in world/tiles.json says how:
//   shape   which placeholder to draw (block, floor, box, pool, orb, flame, papers, mat, door, edge, chair)
//   h       height in pixels at zoom 1 (walls are 56)
//   f       footprint, 0..1 of a tile
//   color   base colour; faces are shaded from it
//   sprite  optional image path; when it loads it replaces the placeholder
//   anchor  optional [x, y]: the pixel in the sprite that sits on the tile's centre
//           (default: bottom centre, i.e. the feet). Sprites can be any size.
//   scale   optional sprite scale (default 1)
//   painted true for things a painted backdrop already shows (floors, walls)
// Creatures work the same way through `creatures.<name>.iso`, and can add animations for
// states such as "thinking" under `iso.states` (see anim.js).
//
// Painted backdrops: world.backdrops in world/vault.json is a list of
//   { "image": "backdrops/hearth.png", "cells": [x, y, w, h], "at": [px, py] }
// Inside `cells`, tiles marked `painted` are not drawn; the image is drawn instead, with its
// top-left corner at `at` (pixels, relative to the centre of tile 0,0 at zoom 1). Props and
// creatures are still separate sprites on top, depth-sorted by their tile. The tile grid stays
// underneath, invisible, for walking, clicking and the map check.
//
// Furniture that spans several cells names a group in `iso.footprint` (for example "desk" on the
// desk and both its ends): touching cells of the same group sort as one box (view.js), so
// characters walk behind and in front of the whole piece correctly. No footprint means 1x1.
// Zoom is whole steps only (view.js ZOOMS), nearest-neighbour, so the art stays crisp.

import { frameOf, preload } from "./anim.js";
import { TW, TH, toScreen, originFor, pickCell, toWorld, footprints, cellBox, depthOrder, placeAmong, defaultZoom, clampZoom } from "./view.js";

// Colours and the base light (AMBIENT, AMBIENT_WARM, CREATURE_MIN) live in palette.js. A room's
// level and warmth (world.lighting in world/vault.json) scale and tint the base light.
import { PALETTE, AMBIENT, CREATURE_MIN, toRgb, roomLight, baseLight, lightNow } from "./palette.js";
// Drop-in sprites from web/assets/ (docs/tile-spec.md): a PNG named after a tile id wins over the
// tile's iso.sprite and its placeholder, and is lit like every other sprite (shade()).
// An optional <tile id>_glow.png marks the parts drawn without the room's light (selfLit()).
import { AssetSprites, assetPlan, glowPlan, wallVariants, wallChain, WALL_VARIANTS, MAX_VARIANTS, BASE_WEIGHT, variantName } from "./sprites.js";
// Asset sprites follow the spec only: default anchor, scale 1, whatever the tile's iso block says
// about the sprite it had before.
const ASSET_ISO = {};
// Sprites are painted with their own shading, so they take the scene's light a little brighter.
export const SPRITE_GAIN = 1.6;
// The most a sprite is lit, per channel, as a fraction of its drawn colour. Room presets keep their
// base light at or below 1 after the gain (tests/test_lighting.py), so only flames lift a sprite
// past its own colour, and only this far: the warm pool by a fire still reads in a bright room.
export const SPRITE_CAP = 1.15;
// Light is quantised to 1/16 steps so shaded copies can be cached.
const STEPS = 16;

// A light [r, g, b] as the factor a sprite's colour is multiplied by, quantised: what shade() uses.
export function spriteFactor(light) {
  return light.map((v) => Math.round(Math.min(SPRITE_CAP, Math.max(0, v * SPRITE_GAIN)) * STEPS) / STEPS);
}
// Flat things are drawn with the floor; only things that stand up are depth-sorted.
const FLAT = new Set(["floor", "glint", "inlay", "door", "edge", "mat", "papers", "pool", "stairs"]);

// ---------- colour helpers ----------

// A hex value or a palette name (see palette.js) to [r, g, b].
const hexToRgb = toRgb;

function rgb(c, light = [1, 1, 1], k = 1) {
  const r = Math.min(255, c[0] * light[0] * k);
  const g = Math.min(255, c[1] * light[1] * k);
  const b = Math.min(255, c[2] * light[2] * k);
  return `rgb(${r | 0},${g | 0},${b | 0})`;
}

// Stable per-tile noise, so floors are not flat colour.
function hash(x, y) {
  let h = (x * 374761393 + y * 668265263) | 0;
  h = (h ^ (h >>> 13)) * 1274126177;
  return ((h ^ (h >>> 16)) >>> 0) / 4294967295;
}

function addLight(out, l, strength, x, y) {
  const dx = l.x - x, dy = l.y - y, r = l.radius;
  const d2 = dx * dx + dy * dy;
  if (d2 > r * r) return;
  const k = strength * (1 - Math.sqrt(d2) / r) ** 1.6;
  const c = l.rgbNow || l.rgb; // its colour now (a shifting light), else its own
  out[0] += (c[0] / 255) * k;
  out[1] += (c[1] / 255) * k;
  out[2] += (c[2] / 255) * k;
}

// ---------- renderer ----------

export class IsoRenderer {
  constructor(canvas, world) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.world = world;
    this.tiles = world.tiles;
    this.creatures = world.creatures;
    this.cam = null; // camera centre in world pixels
    this.zoom = 1;
    this.zoomChosen = false; // until the owner zooms (or a saved zoom is set), it follows the window size
    this.hover = null;
    this.images = {};
    this.colourCache = new Map();
    this.shadeCache = new Map();
    this.loadSprites();
    this.tileIds = new Map(Object.entries(this.tiles).map(([id, d]) => [d, id]));
    this.assets = new AssetSprites(assetPlan(this.tiles, world.assets, world.asset_paths), undefined, undefined, glowPlan(this.tiles, world.assets, world.asset_paths));
    this.noAssets = false; // the test room turns this on to draw the current art for comparison
    this.noGlow = false; // and this, to show a sprite without its self-lit mask
    this.backdrops = (world.backdrops || []).map((b) => {
      const img = new Image();
      img.src = b.image;
      return { ...b, img };
    });
    this.lights = this.findLights();
    this.lightGrid = null; // reused every frame: one [r, g, b] per tile
    this.creatureLight = [0, 0, 0];
  }

  // Base light per tile, from the room it is in. Rooms are fixed, so this is built once per map size.
  ambientGrid(world = this.world) {
    const { map } = world;
    const lighting = world.lighting || {};
    const levels = lighting.rooms || {};
    const def = lighting.default || { level: 1, warm: 0 };
    const presets = lighting.presets || {}; // e.g. a cellar: {"preset": "gloom"} on its room
    const rooms = world.rooms || [];
    const grid = [];
    for (let y = 0; y < map.length; y++) {
      const row = [];
      for (let x = 0; x < map[y].length; x++) {
        // the first room whose rect holds the tile, as the server's room_at does
        const r = rooms.find((q) => x >= q.rect[0] && x < q.rect[0] + q.rect[2] && y >= q.rect[1] && y < q.rect[1] + q.rect[3]);
        row.push(baseLight(roomLight((r && levels[r.id]) || def, presets)));
      }
      grid.push(row);
    }
    return grid;
  }

  loadSprites() {
    const defs = [...Object.values(this.tiles), ...Object.values(this.creatures)];
    for (const d of defs) {
      for (const src of [d.iso?.sprite, ...(d.iso?.variants || [])]) {
        if (src && !this.images[src]) {
          const img = new Image();
          img.src = src;
          this.images[src] = img;
        }
      }
    }
    for (const d of Object.values(this.creatures)) preload(d.iso?.states);
  }

  // One of the tile's `iso.variants` (or its sprite), picked by position so it never changes.
  // Repeat a path in the list to make it more common.
  variantFor(def, x, y) {
    const asset = this.assetFor(def);
    if (asset) return this.assetVariantAt(this.tileIds.get(def), asset, x, y);
    const list = def.iso?.variants;
    if (!list?.length) return this.spriteFor(def);
    const img = this.images[list[Math.floor(hash(x, y) * list.length) % list.length]];
    return img && img.complete && img.naturalWidth ? img : this.spriteFor(def);
  }

  // A drop-in tile's variety at (x, y): its plain file (BASE_WEIGHT times as common) or one of its
  // loaded <id>_vN.png files (sprites.js), picked by position so it never changes.
  assetVariantAt(id, base, x, y) {
    const list = Array(BASE_WEIGHT).fill(base);
    for (let n = 1; n <= MAX_VARIANTS; n++) {
      const img = this.assets.get(variantName(id, n));
      if (img) list.push(img);
    }
    return list.length === BASE_WEIGHT ? base : list[Math.floor(hash(x, y) * list.length) % list.length];
  }

  // A loaded drop-in sprite from web/assets/ for this tile definition, or null.
  assetFor(def) {
    return this.noAssets ? null : this.assets.get(this.tileIds.get(def));
  }

  // The wall variant at (x, y) in the shown map (sprites.js), or the one the test room forces.
  wallVariantAt(x, y) {
    if (this.forceWall) return this.forceWall;
    const { map, legend } = this.world;
    return (map && legend && wallVariants(map, legend).get(`${x},${y}`)) || "wall";
  }

  // The drop-in file for a wall cell: its variant, then the plain run for a jamb, then wall.png;
  // null means the code-drawn wall (or the wall's iso.sprite, if it has one).
  wallAssetAt(x, y) {
    if (this.noAssets) return null;
    for (const name of wallChain(this.wallVariantAt(x, y))) {
      const img = this.assets.get(name);
      if (img) return img;
    }
    return null;
  }

  spriteFor(def) {
    const asset = this.assetFor(def);
    if (asset) return asset;
    const img = def.iso?.sprite && this.images[def.iso.sprite];
    return img && img.complete && img.naturalWidth ? img : null;
  }

  // Draw a sprite of any size with its anchor (default: bottom centre) on the given point.
  // With `light`, the sprite is shaded by the light on its tile, like the placeholders.
  drawSprite(img, iso, sx, sy, defaultAnchor, alpha = 1, light = null, src = null) {
    const k = iso.scale || 1;
    const [ax, ay] = iso.anchor || defaultAnchor;
    const [x0, y0, w, h] = src || [0, 0, img.naturalWidth, img.naturalHeight];
    const shaded = light && iso.lit !== false ? this.shade(img, light, src) : null;
    this.ctx.globalAlpha = alpha;
    if (shaded) this.ctx.drawImage(shaded, sx - ax * k, sy - ay * k, w * k, h * k);
    else this.ctx.drawImage(img, x0, y0, w, h, sx - ax * k, sy - ay * k, w * k, h * k);
    // self-lit parts of a drop-in sprite (its _glow.png): drawn again, unlit, over the lit copy
    const glow = shaded && !this.noGlow ? this.assets.glowOf(img) : null;
    if (glow) this.ctx.drawImage(this.selfLit(img, glow, src), sx - ax * k, sy - ay * k, w * k, h * k);
    this.ctx.globalAlpha = 1;
  }

  // The sprite cut to its mask's alpha: the part that ignores the room's light. Cached per sprite.
  selfLit(img, mask, src) {
    const key = `glow|${img.src}|${src || ""}`;
    let out = this.shadeCache.get(key);
    if (out) return out;
    const [x0, y0, w, h] = src || [0, 0, img.naturalWidth, img.naturalHeight];
    out = document.createElement("canvas");
    out.width = w;
    out.height = h;
    const o = out.getContext("2d");
    o.imageSmoothingEnabled = false;
    o.drawImage(img, x0, y0, w, h, 0, 0, w, h);
    o.globalCompositeOperation = "destination-in";
    o.drawImage(mask, x0, y0, w, h, 0, 0, w, h);
    this.shadeCache.set(key, out);
    return out;
  }

  // A copy of the sprite multiplied by the tile's light, cached by (sprite, light level). Up to 1
  // per channel this is a multiply; past 1 (near a flame, up to SPRITE_CAP) the extra is added on
  // top as a second, darker copy, since a canvas multiply cannot brighten.
  shade(img, light, src) {
    const q = spriteFactor(light).map((v) => Math.round(v * STEPS));
    const key = `${img.src}|${src || ""}|${q.join(",")}`;
    let out = this.shadeCache.get(key);
    if (out) return out;
    if (this.shadeCache.size > 4000) this.shadeCache.clear();
    const [x0, y0, w, h] = src || [0, 0, img.naturalWidth, img.naturalHeight];
    const tinted = (steps) => {
      const c = document.createElement("canvas");
      c.width = w;
      c.height = h;
      const o = c.getContext("2d");
      o.imageSmoothingEnabled = false;
      o.drawImage(img, x0, y0, w, h, 0, 0, w, h);
      o.globalCompositeOperation = "multiply";
      o.fillStyle = `rgb(${steps.map((v) => Math.min(255, v * STEPS)).join(",")})`;
      o.fillRect(0, 0, w, h);
      o.globalCompositeOperation = "destination-in"; // keep the sprite's own transparency
      o.drawImage(img, x0, y0, w, h, 0, 0, w, h);
      return [c, o];
    };
    const [base, o] = tinted(q.map((v) => Math.min(STEPS, v)));
    const extra = q.map((v) => Math.max(0, v - STEPS));
    if (extra.some((v) => v > 0)) {
      o.globalCompositeOperation = "lighter"; // adds: colour x 1 + colour x extra
      o.drawImage(tinted(extra)[0], 0, 0);
    }
    out = base;
    this.shadeCache.set(key, out);
    return out;
  }

  // ---------- test room (main.js) ----------

  // The lights the test room compares: the world's gloom and bright presets, and each with the
  // first fire in the map one tile away.
  sampleLights(world = this.world) {
    const presets = { gloom: { level: 0.3 }, bright: { level: 2.05, warm: 0.1, white: 1 }, ...(world.lighting?.presets || {}) };
    const dark = baseLight(roomLight({ preset: "gloom" }, presets));
    const bright = baseLight(roomLight({ preset: "bright" }, presets));
    const src = this.lights.find((l) => l.flicker) || this.lights[0];
    const byFire = (base) => {
      const out = [...base];
      if (src) addLight(out, { ...src, x: 1, y: 0 }, src.strength, 0, 0);
      return out;
    };
    return [["dark", dark], ["bright", bright], ["dark, by a fire", byFire(dark)], ["bright, by a fire", byFire(bright)]];
  }

  // Draw one tile on its own into ctx, its tile centre at (cx, cy) in canvas pixels, at a whole
  // zoom, under the given light: with drop-in sprites (asset true) or as the game draws it without,
  // and with or without the sprite's self-lit mask (glow).
  // A wall variant name (wall_left, ...) draws the wall as that variant, with its fallback chain.
  drawSample(ctx, id, light, zoom, cx, cy, asset, t = 0, glow = true) {
    const keep = this.ctx, keepNo = this.noAssets, keepGlow = this.noGlow;
    this.ctx = ctx;
    this.noAssets = !asset;
    this.noGlow = !glow;
    if (WALL_VARIANTS.includes(id)) [this.forceWall, id] = [id, "wall"];
    ctx.save();
    ctx.setTransform(zoom, 0, 0, zoom, cx, cy);
    ctx.imageSmoothingEnabled = false;
    try {
      const iso = this.isoOf(id);
      if (iso.shape !== "block") this.drawFloor(0, 0, 0, 0, iso, light, id);
      if (iso.shape !== "floor" && iso.shape !== "inlay") this.drawTile(0, 0, "", id, t, light, false);
    } finally {
      ctx.restore();
      this.ctx = keep;
      this.noAssets = keepNo;
      this.forceWall = null;
      this.noGlow = keepGlow;
    }
  }

  // True when a loaded painted backdrop covers this tile.
  paintedOver(x, y) {
    return this.backdrops.some((b) => {
      const [bx, by, bw, bh] = b.cells;
      return b.img.complete && b.img.naturalWidth && x >= bx && x < bx + bw && y >= by && y < by + bh;
    });
  }

  // A colour field from tiles.json as a CSS colour: palette names resolve, hex passes through.
  isoColour(c) {
    return c && c[0] !== "#" ? PALETTE[c] || c : c;
  }

  col(hex) {
    if (!this.colourCache.has(hex)) this.colourCache.set(hex, hexToRgb(hex));
    return this.colourCache.get(hex);
  }

  isoOf(id) {
    return this.tiles[id]?.iso || { shape: "floor", color: PALETTE.glass };
  }

  // Light sources come from the map: anything whose iso block has a `light`.
  findLights() {
    const { map, legend } = this.world;
    const lights = [];
    for (let y = 0; y < map.length; y++) {
      for (let x = 0; x < map[y].length; x++) {
        const iso = this.isoOf(legend[map[y][x]]);
        if (iso.light) lights.push({ x, y, ...iso.light, rgb: hexToRgb(iso.light.color), rgb2: hexToRgb(iso.light.color2 || iso.light.color) });
      }
    }
    return lights;
  }

  // Flicker for every fixed light, worked out once per frame (not once per tile it reaches).
  // Two slow sines per light, offset by its position so neighbouring flames do not pulse together.
  // Their product swells about once a second: the sum of the rates, 7.35 rad/s, is ~1.2 Hz and
  // the difference ~0.26 Hz, so the flicker stays irregular rather than a steady pulse.
  flickerLights(t) {
    // Each light's kind (lightNow in palette.js): flicker as above, or pulse, strobe, shift.
    for (const l of this.lights) {
      const [k, c] = lightNow(l, t);
      l.k = l.strength * k;
      l.rgbNow = c;
    }
  }

  // Light on tile (x, y): the room's base light plus each source in reach, brighter near it and
  // fading with distance. Writes into `out` (an [r, g, b] array) so a frame allocates nothing.
  lightAt(x, y, t, extra, out = [0, 0, 0], base = AMBIENT) {
    out[0] = base[0]; out[1] = base[1]; out[2] = base[2];
    for (const l of this.lights) addLight(out, l, l.k ?? l.strength, x, y);
    for (const l of extra) addLight(out, l, l.strength, x, y);
    return out;
  }

  // Light for a character: the tile's light, but never below CREATURE_MIN.
  creatureLightFrom(light) {
    const out = this.creatureLight;
    for (let i = 0; i < 3; i++) out[i] = Math.max(light[i], CREATURE_MIN[i]);
    return out;
  }

  resize(box) {
    const dpr = window.devicePixelRatio || 1;
    this.w = Math.floor(box.width);
    this.h = Math.floor(box.height);
    this.canvas.style.width = `${this.w}px`;
    this.canvas.style.height = `${this.h}px`;
    this.canvas.width = this.w * dpr;
    this.canvas.height = this.h * dpr;
    this.dpr = dpr;
    if (!this.zoomChosen) this.zoom = defaultZoom(this.w, this.h);
  }

  // Whole-step zoom (1x, 2x, ...); a chosen zoom stays when the window is resized.
  setZoom(z) {
    this.zoom = clampZoom(z);
    this.zoomChosen = true;
    return this.zoom;
  }

  // grid -> world pixels (centre of the tile's diamond)
  static toScreen(x, y) {
    return toScreen(x, y);
  }

  // canvas pixel -> grid cell (correct at every zoom: the same origin and zoom the frame drew with)
  pick(mx, my) {
    if (!this.origin) return null;
    return pickCell(mx, my, this.origin, this.zoom);
  }

  // A figure stands taller than its tile: a point on its body picks the figure's cell.
  pickFigure(mx, my, figures) {
    if (!this.origin) return null;
    const [wx, wy] = toWorld(mx, my, this.origin, this.zoom);
    for (const e of figures) {
      const [sx, sy] = IsoRenderer.toScreen(e.rx, e.ry);
      if (Math.abs(wx - sx) <= 9 && wy >= sy - 40 && wy <= sy + 4) return { x: e.x, y: e.y };
    }
    return null;
  }

  // The notice board stands up against the wall behind its tile: a point on the board picks its cell.
  pickTall(mx, my) {
    if (!this.origin) return null;
    const [wx, wy] = toWorld(mx, my, this.origin, this.zoom);
    const { map, legend } = this.world;
    this.tall ||= map.flatMap((row, y) => [...row].flatMap((ch, x) =>
      this.isoOf(legend[ch]).shape === "noticeboard" ? [{ x, y, h: this.isoOf(legend[ch]).h || 44 }] : []));
    for (const b of this.tall) {
      const [sx, sy] = IsoRenderer.toScreen(b.x, b.y);
      if (wx >= sx - TW / 2 && wx <= sx + 2 && wy >= sy - TH / 2 - b.h - 4 && wy <= sy + 2) return { x: b.x, y: b.y };
    }
    return null;
  }

  // ---------- primitives ----------

  diamond(cx, cy, w, h) {
    const c = this.ctx;
    c.beginPath();
    c.moveTo(cx, cy - h / 2);
    c.lineTo(cx + w / 2, cy);
    c.lineTo(cx, cy + h / 2);
    c.lineTo(cx - w / 2, cy);
    c.closePath();
  }

  // An upright box on the tile: top, south-west face and south-east face.
  box(cx, cy, f, height, base, light, alpha = 1) {
    const c = this.ctx;
    const w = TW * f, h = TH * f;
    const L = [cx - w / 2, cy], R = [cx + w / 2, cy], B = [cx, cy + h / 2];
    c.globalAlpha = alpha;
    // left face
    c.fillStyle = rgb(base, light, 0.8);
    c.beginPath();
    c.moveTo(...L); c.lineTo(...B); c.lineTo(B[0], B[1] - height); c.lineTo(L[0], L[1] - height);
    c.closePath(); c.fill();
    // right face
    c.fillStyle = rgb(base, light, 0.55);
    c.beginPath();
    c.moveTo(...B); c.lineTo(...R); c.lineTo(R[0], R[1] - height); c.lineTo(B[0], B[1] - height);
    c.closePath(); c.fill();
    // top
    c.fillStyle = rgb(base, light, 1.25);
    this.diamond(cx, cy - height, w, h);
    c.fill();
    c.globalAlpha = 1;
  }

  // A lit piece's halo (iso.light.halo: true, or {radius, alpha, at}) in its light's colour now,
  // swelling with its strength now, so an orb's halo breathes with it. As halo_of in world_view.gd.
  halo(x, y, iso, sx, sy) {
    if (!iso.light || !iso.light.halo) return;
    if (this._lightIdx !== this.lights) {
      this._lightIdx = this.lights;
      this._lightAt = new Map(this.lights.map((l) => [`${l.x},${l.y}`, l]));
    }
    const l = this._lightAt.get(`${x},${y}`);
    if (!l) return;
    const o = typeof iso.light.halo === "object" ? iso.light.halo : {};
    const k = (l.k ?? l.strength) / Math.max(l.strength, 0.001);
    const up = o.at ?? iso.light.glowAt ?? (iso.h || 14) + 6;
    const c = (l.rgbNow || l.rgb).map(Math.round);
    this.glow(sx, sy - up, (o.radius ?? 24) * Math.min(1.6, Math.max(0.5, 0.75 + 0.25 * k)), c, (o.alpha ?? 0.45) * Math.min(2, Math.max(0, k)));
  }

  glow(cx, cy, r, colour, a) {
    const c = this.ctx;
    const g = c.createRadialGradient(cx, cy, 0, cx, cy, r);
    g.addColorStop(0, `rgba(${colour[0]},${colour[1]},${colour[2]},${a})`);
    g.addColorStop(1, `rgba(${colour[0]},${colour[1]},${colour[2]},0)`);
    c.fillStyle = g;
    // added to what is underneath, so a light source reads brighter than its surroundings
    const op = c.globalCompositeOperation;
    c.globalCompositeOperation = "lighter";
    c.beginPath();
    c.arc(cx, cy, r, 0, Math.PI * 2);
    c.fill();
    c.globalCompositeOperation = op;
  }

  // ---------- tiles ----------

  drawFloor(x, y, sx, sy, iso, light, id = "") {
    const c = this.ctx;
    // a floor sprite (a 64x32 diamond, or 64x64 with it centred) replaces the drawn floor everywhere, glints included;
    // an inlay (shape "inlay") is a whole floor tile of its own, like the Map Room's compass rose
    const glint = this.spriteFor(this.tiles.floor_glint || {});
    const inlay = iso.shape === "inlay" && this.spriteFor(this.tiles[id] || {});
    const floor = inlay || (iso.shape === "glint" && glint) || this.variantFor(this.tiles.floor || {}, x, y);
    if (floor) {
      // a slight per-tile difference in brightness, so the floor never looks stamped
      const k = 0.93 + 0.14 * hash(x * 3 + 1, y * 7 + 2);
      this.drawSprite(floor, {}, sx, sy, [floor.naturalWidth / 2, floor.naturalHeight / 2], 1, light.map((v) => v * k));
      return;
    }
    const n = hash(x, y);
    const base = this.col(iso.floor || PALETTE.glass);
    c.fillStyle = rgb(base, light, 0.85 + n * 0.3);
    this.diamond(sx, sy, TW + 1, TH + 1);
    c.fill();
    c.strokeStyle = rgb(base, light, 0.6);
    c.lineWidth = 1;
    this.diamond(sx, sy, TW, TH);
    c.stroke();
  }

  drawTile(x, y, ch, id, t, light, cut) {
    const c = this.ctx;
    const iso = this.isoOf(id);
    const [sx, sy] = IsoRenderer.toScreen(x, y);
    const base = this.col(iso.color || PALETTE.iron);
    // part of a bigger object whose sprite is drawn on another tile (the ends of the desk)
    if (iso.hideWhenSprite && this.spriteFor(this.tiles[iso.hideWhenSprite] || {})) return;
    const asset = id === "wall" ? this.wallAssetAt(x, y) : this.assetFor(this.tiles[id]);
    const sprite = asset || this.spriteFor(this.tiles[id] || {});
    if (sprite) {
      this.drawSprite(sprite, asset ? ASSET_ISO : iso, sx, sy, [sprite.naturalWidth / 2, sprite.naturalHeight - TH / 2], cut ? 0.3 : 1, light);
      if (iso.shape === "flame") {
        const flick = 0.8 + 0.2 * Math.sin(t * 13 + x) * Math.sin(t * 9 + y);
        this.glow(sx, sy - (iso.glowAt ?? (iso.h || 14) + 6), 30 * flick, this.col("emberGlow"), 0.5);
      }
      this.halo(x, y, iso, sx, sy);
      return;
    }
    this.halo(x, y, iso, sx, sy);

    const h = iso.h || 0;
    const alpha = cut ? 0.28 : 1;
    const height = cut ? Math.min(h, 10) : h;

    switch (iso.shape) {
      case "block":
        this.box(sx, sy, 1, height, base, light, cut ? 0.55 : 1);
        if (!cut) {
          // a faint glassy streak on the obsidian
          c.strokeStyle = rgb(base, light, 2.2);
          c.globalAlpha = 0.15 + 0.1 * hash(x, y);
          c.beginPath();
          c.moveTo(sx - TW / 4, sy - height * 0.8);
          c.lineTo(sx - TW / 6, sy - height * 0.2);
          c.stroke();
          c.globalAlpha = 1;
        }
        break;

      case "column": {
        // A free-standing stone column about a wall's height: a squared base, a narrower shaft and a
        // capital. Cut down like a wall, only the base is drawn.
        const f = iso.f || 0.45, wide = Math.min(1, f + 0.2), foot = 6, cap = 8;
        this.box(sx, sy, wide, Math.min(height, foot), base, light, alpha);
        if (cut || height <= foot + cap) break;
        const shaft = height - foot - cap;
        this.box(sx, sy - foot, f, shaft, base, light, alpha);
        // the front edge caught by the light, so the shaft reads as round-ish stone in the gloom
        c.strokeStyle = rgb(base, light, 1.6);
        c.globalAlpha = 0.5;
        c.beginPath();
        c.moveTo(sx, sy - foot + (TH * f) / 2);
        c.lineTo(sx, sy - foot - shaft + (TH * f) / 2);
        c.stroke();
        c.globalAlpha = 1;
        this.box(sx, sy - foot - shaft, wide, cap, base, light, alpha);
        break;
      }

      case "box": {
        this.box(sx, sy, iso.f || 0.8, height, base, light, alpha);
        const stripe = this.world.shelfColour?.(x, y) || iso.stripe;
        if (stripe && !cut) {
          // rows of book spines on the visible faces
          const s = this.col(stripe);
          const w = TW * (iso.f || 0.8), hh = TH * (iso.f || 0.8);
          for (let i = 1; i <= 3; i++) {
            const yy = sy - (height * i) / 4;
            c.strokeStyle = rgb(s, light, 0.9);
            c.lineWidth = 3;
            c.beginPath();
            c.moveTo(sx - w / 2 + 3, yy - 1);
            c.lineTo(sx - 2, yy + hh / 2 - 3);
            c.stroke();
            c.strokeStyle = rgb(s, light, 0.6);
            c.beginPath();
            c.moveTo(sx + 2, yy + hh / 2 - 3);
            c.lineTo(sx + w / 2 - 3, yy - 1);
            c.stroke();
          }
          c.lineWidth = 1;
        }
        if (iso.ledger && !cut) {
          c.fillStyle = rgb([230, 215, 180], light, 1);
          this.diamond(sx, sy - height - 1, TW * 0.35, TH * 0.35);
          c.fill();
        }
        break;
      }

      case "chair": {
        // A seat on four legs, with a back along one far edge ("nw" or "ne"); a bench has no back.
        const f = iso.f || 0.5, hw = (TW * f) / 2, hh = (TH * f) / 2, seat = iso.h || 9;
        const corners = [[sx - hw, sy], [sx, sy - hh], [sx + hw, sy], [sx, sy + hh]]; // left, top, right, bottom
        c.globalAlpha = alpha;
        c.strokeStyle = rgb(base, light, 0.45);
        c.lineWidth = 2;
        for (const [lx, ly] of corners) {
          const ix = lx + (sx - lx) * 0.15, iy = ly + (sy - ly) * 0.15;
          c.beginPath(); c.moveTo(ix, iy); c.lineTo(ix, iy - seat + 2); c.stroke();
        }
        c.lineWidth = 1;
        c.globalAlpha = 1;
        this.box(sx, sy - seat + 3, f, 3, base, light, alpha);
        const back = cut ? 0 : iso.back || 0;
        if (back) {
          const [a, b] = iso.backEdge === "ne" ? [corners[1], corners[2]] : [corners[0], corners[1]];
          const top = sy - seat;
          c.globalAlpha = alpha;
          c.fillStyle = rgb(base, light, iso.backEdge === "ne" ? 0.62 : 0.85);
          c.beginPath();
          c.moveTo(a[0], a[1] + top - sy); c.lineTo(b[0], b[1] + top - sy);
          c.lineTo(b[0], b[1] + top - sy - back); c.lineTo(a[0], a[1] + top - sy - back);
          c.closePath(); c.fill();
          c.strokeStyle = rgb(base, light, 1.3);
          c.beginPath(); c.moveTo(a[0], a[1] + top - sy - back); c.lineTo(b[0], b[1] + top - sy - back); c.stroke();
          c.globalAlpha = 1;
        }
        break;
      }

      case "hammock": {
        // two posts at the left and right corners, a canvas sling sagging between them
        const f = iso.f || 0.9, hw = (TW * f) / 2, top = h + 16;
        c.globalAlpha = alpha;
        c.strokeStyle = rgb([70, 50, 34], light, 1);
        c.lineWidth = 3;
        for (const px of [sx - hw, sx + hw]) { c.beginPath(); c.moveTo(px, sy); c.lineTo(px, sy - top); c.stroke(); }
        c.lineWidth = 1;
        c.strokeStyle = rgb(base, light, 0.8);
        c.beginPath(); c.moveTo(sx - hw, sy - top + 2); c.lineTo(sx - hw * 0.6, sy - h - 2); c.stroke();
        c.beginPath(); c.moveTo(sx + hw, sy - top + 2); c.lineTo(sx + hw * 0.6, sy - h - 2); c.stroke();
        c.fillStyle = rgb(base, light, 0.95);
        c.beginPath();
        c.moveTo(sx - hw * 0.6, sy - h - 3);
        c.quadraticCurveTo(sx, sy - h + 9, sx + hw * 0.6, sy - h - 3);
        c.quadraticCurveTo(sx, sy - h + 3, sx - hw * 0.6, sy - h - 3);
        c.fill();
        c.globalAlpha = 1;
        break;
      }

      case "bed": {
        this.box(sx, sy, iso.f || 0.85, h, base, light, alpha);
        const f = iso.f || 0.85, hw = (TW * f) / 2, hh = (TH * f) / 2;
        // a pillow at the far (top) corner
        c.globalAlpha = alpha;
        c.fillStyle = rgb(this.col(iso.pillow || "#c8c0b0"), light, 1);
        this.diamond(sx, sy - h - hh * 0.55, hw * 0.75, hh * 0.6);
        c.fill();
        c.globalAlpha = 1;
        break;
      }

      case "treadmill": {
        const f = iso.f || 0.8, hw = (TW * f) / 2, hh = (TH * f) / 2;
        this.box(sx, sy, f, h, base, light, alpha);
        // belt slats, moving slowly
        c.globalAlpha = alpha * 0.6;
        c.strokeStyle = rgb(base, light, 1.8);
        for (let i = 0; i < 4; i++) {
          const k = ((i / 4 + t * 0.4) % 1) - 0.5;
          c.beginPath();
          c.moveTo(sx - hw * 0.5 + k * hw, sy - h - hh * 0.5 + k * hh);
          c.lineTo(sx + hw * 0.5 + k * hw, sy - h + hh * 0.5 + k * hh - hh);
          c.stroke();
        }
        // a rail at the far end
        c.globalAlpha = alpha;
        c.strokeStyle = rgb(this.col(iso.rail || "#6a6a78"), light, 1.2);
        c.lineWidth = 2;
        const ax = sx - hw * 0.5, ay = sy - hh * 0.5, bx = sx + hw * 0.5, by = sy - hh * 0.5;
        c.beginPath();
        c.moveTo(ax, ay - h); c.lineTo(ax, ay - h - 22); c.lineTo(bx, by - h - 22); c.lineTo(bx, by - h);
        c.stroke();
        c.lineWidth = 1;
        c.globalAlpha = 1;
        break;
      }

      case "cushion": {
        const f = iso.f || 0.45, rw = (TW * f) / 2, rh = (TH * f) / 2;
        c.globalAlpha = alpha;
        c.fillStyle = rgb(base, light, 0.6);
        c.beginPath(); c.ellipse(sx, sy, rw, rh, 0, 0, Math.PI * 2); c.fill();
        c.fillStyle = rgb(base, light, 1.15);
        c.beginPath(); c.ellipse(sx, sy - h, rw * 0.95, rh * 0.95, 0, 0, Math.PI * 2); c.fill();
        c.globalAlpha = 1;
        break;
      }

      case "flame": {
        this.box(sx, sy, iso.f || 0.35, height, base, light);
        if (this.world.life?.candleOut(x, y)) { // guttered (ambient.js): a dark wick and a thin wisp of smoke
          c.fillStyle = PALETTE.soot;
          c.fillRect(sx - 1, sy - height - 4, 2, 4);
          c.strokeStyle = `rgba(150,140,140,${0.12 + 0.06 * Math.sin(t * 1.7 + x)})`;
          c.beginPath();
          c.moveTo(sx, sy - height - 4);
          c.bezierCurveTo(sx + 3 * Math.sin(t * 0.9), sy - height - 10, sx - 3, sy - height - 14, sx + 2 * Math.sin(t * 0.7 + y), sy - height - 20);
          c.stroke();
          break;
        }
        const flick = 0.8 + 0.2 * Math.sin(t * 13 + x) * Math.sin(t * 9 + y);
        this.glow(sx, sy - height - 6, 30 * flick, this.col("emberGlow"), 0.6);
        c.fillStyle = PALETTE.emberHot; // the flame is not shaded by the room: it is the light
        c.beginPath();
        c.ellipse(sx, sy - height - 6, 4, 8 * flick, 0, 0, Math.PI * 2);
        c.fill();
        c.fillStyle = PALETTE.emberCore;
        c.beginPath();
        c.ellipse(sx, sy - height - 4, 2, 4 * flick, 0, 0, Math.PI * 2);
        c.fill();
        break;
      }

      case "pool": {
        this.drawFloor(x, y, sx, sy, iso, light);
        c.fillStyle = rgb(base, light, 0.9);
        this.diamond(sx, sy + 2, TW * 0.92, TH * 0.92);
        c.fill();
        const shine = 0.5 + 0.5 * Math.sin(t * 1.3 + x * 1.7 + y * 2.1);
        c.strokeStyle = `rgba(108,180,255,${0.2 + 0.3 * shine})`; // inkBright
        c.beginPath();
        c.moveTo(sx - 14, sy + 2);
        c.quadraticCurveTo(sx, sy - 3 + shine * 4, sx + 14, sy + 2);
        c.stroke();
        // now and then a slow ring spreads and fades (ambient.js)
        for (const r of this.world.life?.ripplesAt(x, y, t * 1000) || []) {
          const k = Math.sin(r.age * Math.PI) * (1 - r.age);
          c.strokeStyle = `rgba(108,180,255,${(0.55 * k).toFixed(3)})`; // inkBright
          for (const s of [1, 0.55]) {
            const rad = (3 + r.age * 16) * s;
            c.beginPath(); c.ellipse(sx + r.ox, sy + 2 + r.oy, rad, rad / 2, 0, 0, Math.PI * 2); c.stroke();
          }
        }
        break;
      }

      case "orb": {
        const float = 22 + 3 * Math.sin(t * 1.4 + x + y);
        const pulse = 0.7 + 0.3 * Math.sin(t * 1.5 + x * 1.7 + y * 2.3);
        c.fillStyle = "rgba(0,0,0,0.35)";
        c.beginPath();
        c.ellipse(sx, sy, 9, 4.5, 0, 0, Math.PI * 2);
        c.fill();
        this.glow(sx, sy - float, 22, base, 0.45 * pulse);
        c.fillStyle = rgb(base, [1, 1, 1], 1.1 + 0.3 * pulse);
        c.beginPath();
        c.arc(sx, sy - float, 5, 0, Math.PI * 2);
        c.fill();
        break;
      }

      case "edge": {
        // thin light along the link direction, drawn on the floor
        const dir = { "-": [1, 0], "|": [0, 1], "\\": [1, 1], "/": [1, -1] }[ch] || [1, 0];
        const [ex, ey] = IsoRenderer.toScreen(dir[0] / 2, dir[1] / 2);
        c.strokeStyle = rgb(base, [1, 1, 1], 1);
        c.globalAlpha = 0.6;
        c.lineWidth = 2;
        c.beginPath();
        c.moveTo(sx - ex, sy - ey);
        c.lineTo(sx + ex, sy + ey);
        c.stroke();
        c.globalAlpha = 1;
        c.lineWidth = 1;
        break;
      }

      case "fireplace": {
        // Dark stone against the north wall, a mantel across the top, and on the middle tile
        // ("fire": true) an opening on the face toward the room with the fire in it.
        const H = cut ? Math.min(h, 12) : h;
        this.box(sx, sy, 1, H, base, light, alpha);
        if (!cut) this.box(sx, sy - H + 1, 1.08, 4, this.col(iso.mantel || PALETTE.wood), light, alpha);
        if (iso.fire && !cut) {
          // the face toward the room runs from the left corner L to the bottom corner B
          const L = [sx - TW / 2, sy], B = [sx, sy + TH / 2];
          const at = (u, v) => [L[0] + (B[0] - L[0]) * u, L[1] + (B[1] - L[1]) * u - v];
          c.fillStyle = PALETTE.soot;
          c.beginPath();
          c.moveTo(...at(0.2, 0)); c.lineTo(...at(0.8, 0)); c.lineTo(...at(0.8, 15));
          for (let i = 1; i < 8; i++) { const u = 0.8 - (0.6 * i) / 8; c.lineTo(...at(u, 15 + 5 * Math.sin((Math.PI * i) / 8))); }
          c.lineTo(...at(0.2, 15));
          c.closePath();
          c.fill();
          // the fire: a few flickering tongues and a glow spilling out
          for (let i = 0; i < 4; i++) {
            const u = 0.3 + i * 0.13, fl = 0.6 + 0.4 * Math.abs(Math.sin(t * (3.5 + i / 2) + i * 1.7));
            const [fx, fy] = at(u, 1);
            c.fillStyle = i % 2 ? PALETTE.emberHot : PALETTE.ember;
            c.beginPath();
            c.moveTo(fx - 3, fy); c.quadraticCurveTo(fx - 1, fy - 8 * fl, fx + 0.5, fy - 13 * fl);
            c.quadraticCurveTo(fx + 2, fy - 6 * fl, fx + 3, fy);
            c.closePath();
            c.fill();
          }
          const [gx, gy] = at(0.5, 6);
          this.glow(gx, gy, 34 * (0.85 + 0.15 * Math.sin(t * 4.5)), this.col("emberGlow"), 0.55);
        }
        break;
      }

      case "noticeboard": {
        // A cork board on two posts along the cell's north-west edge, facing the room. Papers are
        // pinned to it, one per thing on the notice board (up to six); a red pin marks something new.
        const f = 0.92, L = [sx - (TW * f) / 2, sy], T = [sx, sy - (TH * f) / 2];
        const at = (u, h) => [L[0] + (T[0] - L[0]) * u, L[1] + (T[1] - L[1]) * u - h];
        const quad = (u0, u1, h0, h1) => {
          c.beginPath();
          c.moveTo(...at(u0, h0)); c.lineTo(...at(u1, h0)); c.lineTo(...at(u1, h1)); c.lineTo(...at(u0, h1));
          c.closePath();
        };
        const top = cut ? 12 : h, low = Math.min(12, top - 4);
        c.globalAlpha = alpha;
        c.strokeStyle = rgb(base, light, 0.6);
        c.lineWidth = 3;
        for (const u of [0.08, 0.92]) {
          const [a, b] = [at(u, 0), at(u, top + 2)];
          c.beginPath(); c.moveTo(...a); c.lineTo(...b); c.stroke();
        }
        c.lineWidth = 1;
        c.fillStyle = rgb(base, light, 0.9); // the frame
        quad(0, 1, low, top);
        c.fill();
        c.fillStyle = rgb(this.col(iso.cork || PALETTE.brassDark), light, 0.85); // the cork
        quad(0.06, 0.94, low + 2, top - 2);
        c.fill();
        const pins = cut ? { count: 0 } : this.world.boardPapers?.() || { count: 0 };
        const n = Math.min(6, pins.count || 0);
        for (let i = 0; i < n; i++) {
          const col = i % 3, row = Math.floor(i / 3);
          const u0 = 0.12 + col * 0.27 + (hash(x + i, y) - 0.5) * 0.04;
          const h1 = top - 5 - row * 14 - hash(x, y + i) * 2;
          c.fillStyle = rgb([226, 216, 192], light, 0.95 - 0.06 * (i % 2));
          quad(u0, u0 + 0.2, h1 - 11, h1);
          c.fill();
          c.strokeStyle = rgb([120, 110, 96], light, 0.8); // a line or two of writing
          c.beginPath();
          for (const k of [3.5, 6.5]) { c.moveTo(...at(u0 + 0.03, h1 - k)); c.lineTo(...at(u0 + 0.16, h1 - k)); }
          c.stroke();
          const newest = i === n - 1 && pins.fresh;
          const [px, py] = at(u0 + 0.1, h1 - 1);
          c.fillStyle = newest ? PALETTE.pin : rgb([180, 160, 120], light, 1);
          c.beginPath(); c.arc(px, py, newest ? 1.8 : 1.2, 0, Math.PI * 2); c.fill();
          if (newest) this.glow(px, py, 7 + 2 * Math.sin(t * 3), [230, 80, 60], 0.35);
        }
        c.globalAlpha = 1;
        break;
      }

      case "papers": {
        const loose = this.world.life?.loosePage();
        const n = loose && loose.from[0] === x && loose.from[1] === y ? 2 : 3; // one is out on the floor
        for (let i = 0; i < n; i++) {
          const ox = (hash(x + i, y) - 0.5) * 30, oy = (hash(x, y + i) - 0.5) * 12;
          c.save();
          c.translate(sx + ox, sy + oy);
          c.rotate((hash(x * i, y) - 0.5) * 1.5);
          c.scale(1, 0.5);
          c.fillStyle = rgb(base, light, 1);
          c.fillRect(-6, -8, 12, 16);
          c.restore();
        }
        break;
      }

      case "bowl": { // the cat's bowl: shallow clay, with food in it for a while after a meal
        const f = iso.f || 0.3, rw = (TW * f) / 2, rh = (TH * f) / 2;
        c.fillStyle = rgb(base, light, 0.7);
        c.beginPath(); c.ellipse(sx, sy, rw, rh, 0, 0, Math.PI * 2); c.fill();
        c.fillStyle = rgb(base, light, 1.2);
        c.beginPath(); c.ellipse(sx, sy - 3, rw, rh, 0, 0, Math.PI * 2); c.fill();
        const full = this.world.catBowlFull?.();
        c.fillStyle = full ? rgb([150, 96, 60], light, 1) : rgb([40, 30, 34], light, 1);
        c.beginPath(); c.ellipse(sx, sy - 3, rw * 0.7, rh * 0.6, 0, 0, Math.PI * 2); c.fill();
        break;
      }

      case "quilltoy": { // a quill tied to a string, lying on the floor
        c.strokeStyle = rgb([150, 140, 120], light, 1); c.lineWidth = 1;
        c.beginPath(); c.moveTo(sx - 14, sy + 4); c.quadraticCurveTo(sx - 6, sy - 4, sx + 2, sy + 1); c.stroke();
        c.save(); c.translate(sx + 6, sy); c.rotate(-0.5);
        c.fillStyle = rgb(base, light, 1.1);
        c.beginPath(); c.ellipse(0, 0, 7, 2.2, 0, 0, Math.PI * 2); c.fill();
        c.strokeStyle = rgb([90, 80, 70], light, 1);
        c.beginPath(); c.moveTo(-8, 0); c.lineTo(7, 0); c.stroke();
        c.restore();
        break;
      }

      case "mat":
        c.fillStyle = rgb(base, light, 1);
        this.diamond(sx, sy, TW * 0.7, TH * 0.7);
        c.fill();
        break;

      case "door": {
        c.fillStyle = rgb(base, light, 0.9);
        this.diamond(sx, sy, TW * 0.8, TH * 0.8);
        c.fill();
        break;
      }

      case "stairs": { // a flight in the floor: steps that darken going down, or lighten going up
        const down = iso.dir !== "up";
        for (let i = 0; i < 4; i++) {
          const k = 0.9 - i * 0.18;
          c.fillStyle = rgb(base, light, down ? 1 - i * 0.22 : 0.45 + i * 0.18);
          this.diamond(sx, sy + (down ? i * 1.5 : -i * 1.5), TW * k, TH * k);
          c.fill();
        }
        break;
      }

      case "glint": {
        const tw = 0.5 + 0.5 * Math.sin(t * 2 + hash(x, y) * 20);
        this.glow(sx + (hash(x, y) - 0.5) * 20, sy, 6, base, 0.5 * tw);
        break;
      }

      default:
        break;
    }
  }

  // ---------- creatures ----------

  // The cat, drawn in code until it has a sprite: a slate-grey shorthair with amber eyes, one white
  // forepaw and a black tail tip. Sitting like a loaf, walking, curled up asleep, or batting at things.
  drawCat(e, sx, sy, t, light, iso) {
    const c = this.ctx, body = rgb(this.col(iso.color || "#4a525c"), light, 1.5);
    const paw = rgb(this.col(iso.paw || "#e8e2d6"), light, 1), tip = rgb(this.col(iso.tip || "#141218"), light, 1);
    const lift = e.moving ? 0 : (e.lift ?? (e.onDesk ? 17 : 0)), y0 = sy - lift;
    c.save();
    c.fillStyle = "rgba(0,0,0,0.35)";
    c.beginPath(); c.ellipse(sx, y0, 8, 3.5, 0, 0, Math.PI * 2); c.fill();
    c.fillStyle = body;
    if (e.sleeping && !e.moving) {
      // a curled loaf, breathing, tail around the front with its black tip
      const br = 1 + 0.04 * Math.sin(t * 2);
      c.beginPath(); c.ellipse(sx, y0 - 4, 7.5 * br, 4.5 * br, 0, 0, Math.PI * 2); c.fill();
      c.beginPath(); c.arc(sx - 5, y0 - 5, 3.2, 0, Math.PI * 2); c.fill();
      c.beginPath(); c.moveTo(sx - 7, y0 - 7.5); c.lineTo(sx - 6.5, y0 - 10.5); c.lineTo(sx - 4.5, y0 - 8); c.fill();
      c.strokeStyle = body; c.lineWidth = 2;
      c.beginPath(); c.moveTo(sx + 6, y0 - 2); c.quadraticCurveTo(sx + 2, y0 + 1, sx - 2, y0 - 0.5); c.stroke();
      c.strokeStyle = tip;
      c.beginPath(); c.moveTo(sx - 2, y0 - 0.5); c.lineTo(sx - 4, y0 - 1); c.stroke();
      c.fillStyle = paw; // the white forepaw, tucked in
      c.beginPath(); c.arc(sx - 2.5, y0 - 1.5, 1.3, 0, Math.PI * 2); c.fill();
    } else {
      const step = e.moving ? Math.sin(t * 18) * 1.2 : 0;
      const face = (e.x - e.rx) + (e.y - e.ry) >= 0 ? 1 : -1; // looks the way it walks
      const pounce = (e.pounceUntil || 0) > performance.now();
      const crouch = pounce ? 2 * Math.abs(Math.sin(t * 9)) : 0;
      // body and chest
      c.beginPath(); c.ellipse(sx, y0 - 6 - Math.abs(step) * 0.3 + crouch * 0.5, 6, 4.5, 0, 0, Math.PI * 2); c.fill();
      // head with ears
      const hx = sx + 4 * face, hy = y0 - 12 + crouch;
      c.beginPath(); c.arc(hx, hy, 3.4, 0, Math.PI * 2); c.fill();
      c.beginPath(); c.moveTo(hx - 3, hy - 1.5); c.lineTo(hx - 2.4, hy - 6); c.lineTo(hx - 0.5, hy - 3); c.fill();
      c.beginPath(); c.moveTo(hx + 3, hy - 1.5); c.lineTo(hx + 2.4, hy - 6); c.lineTo(hx + 0.5, hy - 3); c.fill();
      // tail, swaying, dipped in the inkwell at the end
      c.lineWidth = 2;
      const sway = Math.sin(t * (e.batting ? 5 : 2.2) + e.rx) * 3;
      const tx0 = sx - 5 * face, ty0 = y0 - 6, tcx = sx - 10 * face, tcy = y0 - 9, tx1 = sx - 9 * face + sway, ty1 = y0 - 16;
      c.strokeStyle = body;
      c.beginPath(); c.moveTo(tx0, ty0); c.quadraticCurveTo(tcx, tcy, tx1, ty1); c.stroke();
      c.strokeStyle = tip;
      c.beginPath(); c.moveTo(tx1, ty1); c.lineTo(tx1 + (tx1 - tcx) * 0.25, ty1 + (ty1 - tcy) * 0.25); c.stroke();
      // legs: walking, batting with the white forepaw, or sitting with it in front
      c.lineWidth = 1.6;
      if (e.moving) {
        c.strokeStyle = body;
        c.beginPath(); c.moveTo(sx - 3, y0 - 3); c.lineTo(sx - 3 + step, y0); c.stroke();
        c.strokeStyle = paw;
        c.beginPath(); c.moveTo(sx + 3, y0 - 3); c.lineTo(sx + 3 - step, y0); c.stroke();
      } else if (e.batting || pounce) {
        const bat = Math.sin(t * 7) > 0.3 ? 1 : 0;
        c.strokeStyle = paw;
        c.beginPath(); c.moveTo(sx + 3 * face, y0 - 5); c.lineTo(sx + (5 + 3 * bat) * face, y0 - 2 - 5 * bat); c.stroke();
      } else {
        c.fillStyle = paw;
        c.beginPath(); c.arc(sx + 2.5 * face, y0 - 1.2, 1.4, 0, Math.PI * 2); c.fill();
      }
      // amber eyes
      c.fillStyle = this.isoColour(iso.eyes || "emberHot");
      const blink = Math.sin(t * 0.7 + e.rx * 3) > 0.97;
      if (!blink) { c.fillRect(hx - 1.8, hy - 0.8, 1.2, 1.2); c.fillRect(hx + 0.8, hy - 0.8, 1.2, 1.2); }
    }
    // purring: a faint warm shimmer
    if ((e.purrUntil || 0) > performance.now()) this.glow(sx, y0 - 6, 12, [230, 170, 90], 0.12 + 0.06 * Math.sin(t * 30));
    c.restore();
  }

  // The errand imp: small, soot-coloured, horned, in a hurry; a rolled report when it brings one back.
  drawImp(e, sx, sy, t, light, iso) {
    const c = this.ctx, col = this.col(iso.color || "#6a2a20");
    // its flourish at the notice board (denizens.js): two quick hops while the report flutters up to the cork
    const fl = e.flourishAt != null ? (t * 1000 - e.flourishAt) / (e.flourishMs || 1400) : -1;
    const flourish = fl >= 0 && fl < 1;
    const hop = flourish ? Math.abs(Math.sin(fl * Math.PI * 2)) * 6
      : e.moving ? Math.abs(Math.sin(t * 20)) * 3 : Math.sin(t * 3) * 0.5;
    c.save();
    c.globalAlpha = Math.max(0, Math.min(1, e.alpha ?? 1));
    c.fillStyle = "rgba(0,0,0,0.35)";
    c.beginPath(); c.ellipse(sx, sy, 6, 3, 0, 0, Math.PI * 2); c.fill();
    const y0 = sy - hop;
    c.fillStyle = rgb(col, light, 1.3);
    c.beginPath(); c.ellipse(sx, y0 - 7, 4.5, 6, 0, 0, Math.PI * 2); c.fill(); // body
    c.beginPath(); c.arc(sx, y0 - 15, 3.6, 0, Math.PI * 2); c.fill(); // head
    c.fillStyle = rgb([200, 180, 150], light, 1);
    c.beginPath(); c.moveTo(sx - 3, y0 - 17); c.lineTo(sx - 4.5, y0 - 22); c.lineTo(sx - 1.5, y0 - 18); c.fill(); // horns
    c.beginPath(); c.moveTo(sx + 3, y0 - 17); c.lineTo(sx + 4.5, y0 - 22); c.lineTo(sx + 1.5, y0 - 18); c.fill();
    c.fillStyle = PALETTE.emberCore;
    c.fillRect(sx - 2, y0 - 16, 1.3, 1.3); c.fillRect(sx + 0.8, y0 - 16, 1.3, 1.3); // eyes
    if (e.carrying) {
      c.fillStyle = rgb([226, 216, 192], light, 1);
      c.save(); c.translate(sx + 5, y0 - 9); c.rotate(-0.6); c.fillRect(-1.5, -5, 3, 10); c.restore();
    }
    if (flourish) { // the report, unrolled, fluttering up and away from its paws
      c.fillStyle = rgb([226, 216, 192], light, 1);
      c.globalAlpha *= 1 - fl * 0.6;
      c.save();
      c.translate(sx + 4 + fl * 6, sy - 14 - fl * 14);
      c.rotate(Math.sin(fl * 18) * 0.5);
      c.scale(1, 0.6 + 0.4 * Math.abs(Math.cos(fl * 14)));
      c.fillRect(-3, -4, 6, 8);
      c.restore();
    }
    c.restore();
  }

  // Brass, the Artificer, until he has a sprite: a stocky clockmaker in a leather apron, brass goggles
  // pushed up on his forehead, a toolbox at his side. Tinkering, he bobs over his work and his hands move.
  drawBrass(e, sx, sy, t, light, iso) {
    const c = this.ctx, body = this.col(iso.color || "#6a4a2a"), apron = this.col(iso.apron || "#3a2616");
    const metal = this.col(iso.metal || PALETTE.brass), skin = [196, 150, 112];
    const bob = e.moving ? Math.abs(Math.sin(t * 12)) * 2 : e.tinker ? Math.abs(Math.sin(t * 5)) * 1.6 : Math.sin(t * 2) * 0.5;
    c.save();
    c.globalAlpha = Math.max(0, Math.min(1, e.alpha ?? 1));
    c.fillStyle = "rgba(0,0,0,0.4)";
    c.beginPath(); c.ellipse(sx, sy, 11, 5.5, 0, 0, Math.PI * 2); c.fill();
    const y0 = sy - bob, lean = e.tinker ? 2 : 0;
    // legs, then a broad body
    c.fillStyle = rgb(body, light, 0.55);
    c.fillRect(sx - 6, y0 - 8, 4, 8); c.fillRect(sx + 2, y0 - 8, 4, 8);
    c.fillStyle = rgb(body, light, 0.85);
    c.beginPath(); c.ellipse(sx + lean * 0.5, y0 - 16, 10, 10, 0, 0, Math.PI * 2); c.fill();
    // the leather apron, with a pocket
    c.fillStyle = rgb(apron, light, 1);
    c.beginPath(); c.moveTo(sx - 6, y0 - 21); c.lineTo(sx + 6, y0 - 21); c.lineTo(sx + 7, y0 - 6); c.lineTo(sx - 7, y0 - 6); c.closePath(); c.fill();
    c.fillStyle = rgb(apron, light, 1.5);
    c.fillRect(sx - 3, y0 - 13, 6, 3);
    // arms: working at the table, they move in turn
    const work = e.tinker ? Math.sin(t * 9) * 1.5 : 0;
    c.fillStyle = rgb(body, light, 0.7);
    c.fillRect(sx - 12, y0 - 20 + work, 3, 9); c.fillRect(sx + 9, y0 - 20 - work, 3, 9);
    // head, beard, goggles pushed up
    const hx = sx + lean, hy = y0 - 30;
    c.fillStyle = rgb(skin, light, 1);
    c.beginPath(); c.arc(hx, hy, 5.5, 0, Math.PI * 2); c.fill();
    c.fillStyle = rgb([90, 70, 56], light, 1);
    c.beginPath(); c.ellipse(hx, hy + 4, 5, 3, 0, 0, Math.PI); c.fill();
    c.fillStyle = rgb(metal, light, 1.3);
    c.fillRect(hx - 6, hy - 5, 12, 1.6);
    c.beginPath(); c.arc(hx - 2.6, hy - 5.5, 2.2, 0, Math.PI * 2); c.arc(hx + 2.6, hy - 5.5, 2.2, 0, Math.PI * 2); c.fill();
    c.fillStyle = rgb([255, 230, 170], light, 1);
    c.fillRect(hx - 3.2, hy - 6.2, 1.2, 1.2); c.fillRect(hx + 2, hy - 6.2, 1.2, 1.2);
    // the toolbox, set down when he stands, carried when he walks
    const bx = sx + 12, by0 = e.moving ? y0 - 12 : sy - 1;
    c.fillStyle = rgb([120, 40, 30], light, 1);
    c.fillRect(bx - 4, by0 - 6, 9, 6);
    c.fillStyle = rgb(metal, light, 1.1);
    c.fillRect(bx - 1.5, by0 - 8, 4, 2);
    if (e.tinker && Math.sin(t * 7) > 0.85) this.glow(sx + lean, y0 - 18, 6, [255, 200, 120], 0.35); // a spark
    c.restore();
  }

  drawCreature(e, t, light) {
    const c = this.ctx;
    const def = this.creatures[e.kind];
    const iso = def.iso || {};
    const [sx, sy] = IsoRenderer.toScreen(e.rx, e.ry);
    if (e.pose && !this.posing) {
      // Poses are placeholders until there are sprites for them: sitting sinks the figure onto the
      // seat and hides what would be below its front edge; lying turns the figure on its side;
      // walking in place bobs.
      const h = e.pose.h || 0;
      c.save();
      if (e.pose.how === "sit") {
        const edge = sy - h + (e.pose.floor ? 2 : 4);
        c.beginPath();
        c.rect(sx - 120, edge - 400, 240, 400);
        c.clip();
        c.translate(0, e.pose.floor ? 17 : Math.round(h * 1.1));
      } else if (e.pose.how === "lie") {
        // pivot at the middle of the surface; the figure lies along the tile's long screen axis
        const py = sy - h - 3;
        c.translate(sx, py);
        c.rotate(-Math.PI / 2 * 0.86);
        c.scale(0.92, 0.92);
        c.translate(-sx, -(sy - 22)); // the figure's middle (about 22 px above its feet) onto the pivot
      } else if (e.pose.how === "walk") {
        c.translate(0, -h - Math.abs(Math.sin(t * 9)) * 2);
      }
      this.posing = true;
      try { this.drawCreature(e, t, light); } finally { this.posing = false; c.restore(); }
      return;
    }
    const base = this.col(iso.color || def.fg || "#ccc");

    // selection ring under the figure
    if (iso.ring && !(this.posing && e.pose?.how === "lie")) {
      c.strokeStyle = iso.ring;
      c.globalAlpha = 0.85;
      c.lineWidth = 2;
      c.beginPath();
      c.ellipse(sx, sy, 15, 7.5, 0, 0, Math.PI * 2);
      c.stroke();
      c.globalAlpha = 1;
      c.lineWidth = 1;
    }
    c.fillStyle = "rgba(0,0,0,0.4)";
    c.beginPath();
    c.ellipse(sx, sy, 10, 5, 0, 0, Math.PI * 2);
    c.fill();

    // an animation for the current state (e.g. "thinking") wins over the still sprite
    const slot = e.state && iso.states?.[e.state];
    const fr = frameOf(slot, t - (e.stateSince ?? t));
    if (fr) {
      const k = slot.scale ?? iso.scale ?? 1;
      const [ax, ay] = slot.anchor || iso.anchor || [fr.sw / 2, fr.sh];
      c.drawImage(fr.img, fr.sx, fr.sy, fr.sw, fr.sh, sx - ax * k, sy - ay * k, fr.sw * k, fr.sh * k);
      return;
    }
    const sprite = this.spriteFor(def);
    if (sprite) {
      const k = iso.scale || 1;
      const bob = Math.sin(t * 2 + e.rx) * 0.6;
      this.drawSprite(sprite, iso, sx, sy - (e.moving ? 0 : bob), [sprite.naturalWidth / 2, sprite.naturalHeight], e.alpha ?? 1, light);
      const head = sy - (iso.anchor ? iso.anchor[1] : sprite.naturalHeight) * k;
      if (iso.glow && e.state && e.state !== "idle") {
        const g = e.state === "thinking" ? 0.18 + 0.15 * Math.sin(t * 3) : 0.25;
        this.glow(sx, head + 10, 20, this.col(iso.glow), g);
      }
      if (e.state === "thinking") this.thinkingMotes(sx, head - 4, t - (e.stateSince ?? t), this.col(iso.glow || "parchment"));
      return;
    }

    if (iso.shape === "cat") return this.drawCat(e, sx, sy, t, light, iso);
    if (iso.shape === "imp") return this.drawImp(e, sx, sy, t, light, iso);
    if (iso.shape === "brass") return this.drawBrass(e, sx, sy, t, light, iso);

    // placeholder figure: robe, hood or head
    const bob = e.moving ? Math.abs(Math.sin(t * 14)) * 2 : Math.sin(t * 2 + e.rx) * 0.6;
    const top = sy - 34 - bob;
    c.globalAlpha = e.alpha ?? 1;
    c.fillStyle = rgb(base, light, 0.75);
    c.beginPath();
    c.moveTo(sx - 9, sy - 2);
    c.lineTo(sx + 9, sy - 2);
    c.lineTo(sx + 5, top + 12);
    c.lineTo(sx - 5, top + 12);
    c.closePath();
    c.fill();
    c.fillStyle = rgb(base, light, 0.5);
    c.beginPath();
    c.moveTo(sx + 2, sy - 2);
    c.lineTo(sx + 9, sy - 2);
    c.lineTo(sx + 5, top + 12);
    c.lineTo(sx + 1, top + 12);
    c.closePath();
    c.fill();
    if (iso.hood) {
      c.fillStyle = rgb(base, light, 0.65);
      c.beginPath();
      c.moveTo(sx, top - 4);
      c.lineTo(sx + 7, top + 13);
      c.lineTo(sx - 7, top + 13);
      c.closePath();
      c.fill();
      c.fillStyle = "rgba(10,8,16,0.9)";
      c.beginPath();
      c.arc(sx, top + 9, 3.2, 0, Math.PI * 2);
      c.fill();
      if (iso.glow) {
        // two points of light in the hood; brighter while Tally thinks or speaks
        const eyes = e.state === "thinking" ? 0.55 + 0.45 * Math.sin(t * 5) : e.state === "speaking" ? 1 : 0.6;
        c.fillStyle = iso.glow;
        c.globalAlpha = (e.alpha ?? 1) * eyes;
        for (const dx of [-1.3, 1.3]) c.fillRect(sx + dx - 0.6, top + 8.4, 1.2, 1);
        c.globalAlpha = e.alpha ?? 1;
      }
    } else {
      c.fillStyle = rgb(this.col(iso.skin || "#d9b48a"), light, 1);
      c.beginPath();
      c.arc(sx, top + 7, 5, 0, Math.PI * 2);
      c.fill();
    }
    if (iso.glow) {
      const g = e.state === "thinking" ? 0.25 + 0.2 * Math.sin(t * 3) : e.state === "speaking" ? 0.4 : 0.25;
      this.glow(sx, top + 10, 18, this.col(iso.glow), g * (e.alpha ?? 1));
    }
    if (e.state === "thinking") this.thinkingMotes(sx, top - 6, t - (e.stateSince ?? t), this.col(iso.glow || "parchment"));
    c.globalAlpha = 1;
  }

  // Placeholder "thinking" animation: three ink motes drifting up from the hood.
  thinkingMotes(x, y, el, col) {
    const c = this.ctx;
    for (let i = 0; i < 3; i++) {
      const p = (el * 0.8 + i / 3) % 1; // each mote's progress through its rise
      const a = Math.sin(p * Math.PI) * Math.min(1, el * 2);
      c.fillStyle = `rgba(${col.join(",")},${(0.85 * a).toFixed(3)})`;
      c.beginPath();
      c.arc(x + Math.sin((p + i) * 5) * 4 + (i - 1) * 3, y - p * 16, 1.6 - p * 0.6, 0, Math.PI * 2);
      c.fill();
    }
  }

  // The standing tiles in back-to-front order, furniture grouped by footprint. The map only changes
  // when furniture moves (a new map array then), so the order is worked out once per map.
  standingOrder(map, legend) {
    if (this.order && this.order.map === map) return this.order.items;
    // flat things (the pool, mats) are drawn with the floor, under everything, so they need no footprint
    const groups = footprints(map, legend, (id) => (id && !FLAT.has(this.isoOf(id).shape) ? this.isoOf(id).footprint : null));
    const items = [], seen = new Set();
    for (let y = 0; y < map.length; y++) {
      for (let x = 0; x < map[y].length; x++) {
        const id = legend[map[y][x]];
        if (!id || FLAT.has(this.isoOf(id).shape)) continue;
        const g = groups.get(`${x},${y}`);
        if (g) {
          if (seen.has(g)) continue;
          seen.add(g);
          items.push({ depth: g.x0 + g.y0, x: g.x0, kind: "tile", group: true, box: g, cells: g.cells });
        } else {
          items.push({ depth: x + y, x, kind: "tile", box: cellBox(x, y), cells: [[x, y]] });
        }
      }
    }
    this.order = { map, items: depthOrder(items) };
    return this.order.items;
  }

  // ---------- frame ----------

  draw(world, entities, t, player) {
    const c = this.ctx;
    const { map, legend } = world;

    // camera eases toward the player
    const [px, py] = IsoRenderer.toScreen(player.rx, player.ry);
    if (!this.cam) this.cam = [px, py];
    this.cam[0] += (px - this.cam[0]) * 0.12;
    this.cam[1] += (py - this.cam[1]) * 0.12;
    this.origin = originFor(this.w, this.h, this.cam, this.zoom, this.dpr);

    c.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    c.fillStyle = PALETTE.void;
    c.fillRect(0, 0, this.w, this.h);
    c.setTransform(this.dpr * this.zoom, 0, 0, this.dpr * this.zoom, this.dpr * this.origin[0], this.dpr * this.origin[1]);
    c.imageSmoothingEnabled = false; // pixel-art sprites stay crisp when zoomed

    // moving lights: the owner carries a small lantern, Tally a faint glow
    const extra = entities.map((e) => {
      const l = this.creatures[e.kind].iso?.light;
      return l ? { x: e.rx, y: e.ry, ...l, rgb: hexToRgb(l.color) } : null;
    }).filter(Boolean);

    // The light grid and the room base light are built once and refilled each frame.
    if (!this.lightGrid || this.lightGrid.length !== map.length || this.lightGrid[0]?.length !== map[0]?.length) {
      this.roomBase = this.ambientGrid(world);
      this.lightGrid = map.map((row) => Array.from({ length: row.length }, () => [0, 0, 0]));
    }
    this.flickerLights(t);
    const light = this.lightGrid;
    for (let y = 0; y < map.length; y++) {
      for (let x = 0; x < map[y].length; x++) this.lightAt(x, y, t, extra, light[y][x], this.roomBase[y][x]);
    }

    // 0. painted backdrops, if any have been added
    for (const b of this.backdrops) {
      if (b.img.complete && b.img.naturalWidth) c.drawImage(b.img, b.at[0], b.at[1]);
    }

    // 1. floors under everything (so walls and objects sort cleanly on top)
    for (let y = 0; y < map.length; y++) {
      for (let x = 0; x < map[y].length; x++) {
        const id = legend[map[y][x]];
        if (!id) continue;
        const iso = this.isoOf(id);
        if (iso.shape === "block" || this.paintedOver(x, y)) continue;
        const [sx, sy] = IsoRenderer.toScreen(x, y);
        this.drawFloor(x, y, sx, sy, iso, light[y][x], id);
        if (iso.shape !== "floor" && iso.shape !== "inlay" && FLAT.has(iso.shape)) this.drawTile(x, y, map[y][x], id, t, light[y][x], false);
      }
    }

    // 1b. a page the cat knocked off the pile, on the floor beside it (ambient.js); it blocks nobody
    const loose = world.life?.loosePage();
    if (loose) {
      const [lx, ly] = loose.from, [psx, psy] = IsoRenderer.toScreen(loose.x, loose.y);
      const lt = light[Math.round(loose.y)]?.[Math.round(loose.x)] || AMBIENT;
      c.save();
      c.translate(psx, psy - loose.lift);
      c.rotate((hash(lx * 2, ly) - 0.5) * 1.5 + loose.spin);
      c.scale(1, 0.5);
      c.fillStyle = rgb(this.col(this.isoOf("papers").color || "#d8d0c0"), lt, 1);
      c.fillRect(-6, -8, 12, 16);
      c.restore();
    }

    // 2. everything that stands up, back to front: furniture by its whole footprint (view.js)
    const items = [...this.standingOrder(map, legend)];
    // a cat on a lap shares the sitter's cell: draw it just after them, so it sits on them
    for (const e of entities) {
      const fig = { depth: e.rx + e.ry + 0.5 + (e.lap ? 0.01 : 0), x: e.rx, kind: "creature", e, figure: true, box: cellBox(e.rx, e.ry) };
      let i = items.findIndex((o) => o.depth > fig.depth || (o.depth === fig.depth && o.x > fig.x));
      if (i < 0) i = items.length;
      items.splice(i, 0, fig);
      placeAmong(items, fig);
    }

    const pd = player.rx + player.ry, pc = player.rx - player.ry;
    for (const it of items) {
      if (it.kind === "creature") {
        const lx = Math.round(it.e.rx), ly = Math.round(it.e.ry);
        this.drawCreature(it.e, t, this.creatureLightFrom(light[ly]?.[lx] || AMBIENT));
        continue;
      }
      for (const [x, y] of it.cells) {
        const id = legend[map[y][x]];
        const iso = this.isoOf(id);
        if (iso.painted && this.paintedOver(x, y)) continue;
        // Tall things in front of the owner are cut down so they never disappear behind a wall.
        const ahead = x + y - pd;
        const cut = (iso.h || 0) > 20 && ahead > 0 && ahead <= 7 && Math.abs(x - y - pc) <= 3 + ahead * 0.5;
        this.drawTile(x, y, map[y][x], id, t, light[y][x], cut);
      }
    }

    // 3. hover outline
    if (this.hover && map[this.hover.y]?.[this.hover.x]) {
      const [hx, hy] = IsoRenderer.toScreen(this.hover.x, this.hover.y);
      c.strokeStyle = PALETTE.hover;
      c.lineWidth = 1.5;
      this.diamond(hx, hy, TW, TH);
      c.stroke();
      c.lineWidth = 1;
    }

    // 4. vignette
    c.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    const g = c.createRadialGradient(this.w / 2, this.h / 2, Math.min(this.w, this.h) * 0.3, this.w / 2, this.h / 2, Math.max(this.w, this.h) * 0.75);
    g.addColorStop(0, "rgba(0,0,0,0)");
    g.addColorStop(1, "rgba(0,0,0,0.75)");
    c.fillStyle = g;
    c.fillRect(0, 0, this.w, this.h);
  }
}
