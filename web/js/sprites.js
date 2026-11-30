// Drop-in sprites from the assets folder (docs/tile-spec.md).
//
// A PNG named after a tile id in world/tiles.json, put in web/assets/ (for example
// web/assets/wall.png or web/assets/shelf.png), replaces how that tile is drawn: the code-drawn
// placeholder, or the sprite named in its `iso` block. The server lists the folder once when it
// sends the world (`world.assets`, obsidian_vault/assets.py), so a missing file is never requested.
// A file that fails to load is dropped with one warning and the tile keeps its current art.
// Kept free of the DOM (the image maker is passed in) so the tests can run it without a browser.

export const ASSET_DIR = "assets/";

// The file name for a tile id: the id itself, lower case, ".png".
export function assetName(id) {
  return `${id}.png`;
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

export class AssetSprites {
  // plan: tile id -> path. makeImage: () => an object with onload, onerror, src, naturalWidth.
  constructor(plan, makeImage = () => new Image(), warn = (m) => console.warn(m)) {
    this.images = {};
    this.failed = new Set();
    this.warn = warn;
    for (const [id, path] of Object.entries(plan || {})) {
      const img = makeImage();
      img.onerror = () => this.fail(id, path, "could not be loaded");
      img.onload = () => { if (!img.naturalWidth) this.fail(id, path, "is empty"); };
      this.images[id] = img; // before src: an error can fire at once
      img.src = path;
    }
  }

  fail(id, path, why) {
    if (this.failed.has(id)) return;
    this.failed.add(id);
    delete this.images[id];
    this.warn(`Sprite ${path} ${why}; tile "${id}" keeps its current art.`);
  }

  // The loaded image for a tile id, or null (not there, still loading, or bad).
  get(id) {
    const img = id && this.images[id];
    return img && img.complete !== false && img.naturalWidth ? img : null;
  }

  // Ids with a file (loaded or still loading), for the test room's list.
  ids() {
    return Object.keys(this.images);
  }
}
