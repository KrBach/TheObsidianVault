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

// tile id -> path, for every tile that has a file in the listing.
export function assetPlan(tiles, files) {
  const have = new Set(files || []);
  const plan = {};
  for (const id of Object.keys(tiles || {})) {
    if (have.has(assetName(id))) plan[id] = ASSET_DIR + assetName(id);
  }
  return plan;
}

// tile id -> mask path, for every tile that has both a sprite and a mask in the listing.
export function glowPlan(tiles, files) {
  const have = new Set(files || []);
  const plan = {};
  for (const id of Object.keys(tiles || {})) {
    if (have.has(assetName(id)) && have.has(glowName(id))) plan[id] = ASSET_DIR + glowName(id);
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
