// The vault's palette: one place for the colours the renderer draws with, and for its base light.
//
// Art direction (the style guide in the Private vault, draft): obsidian near-blacks as the base,
// vivid near-neon accents on top, strong contrast, no middle-grey mush. Three accent families:
//   ember  fire, braziers, candles (and the imp)
//   ink    notes, links, the graph, the pool
//   brass  Brass, the bell, fittings and inlays
//
// Any colour field in an `iso` block of world/tiles.json may name an entry here instead of giving
// a hex value ("color": "ember"); the renderer's col() resolves it. Hex values still work.
// The UI around the canvas takes the same accents as CSS variables in web/style.css.

export const PALETTE = {
  // obsidian bases: near-black with a violet cast
  void: "#030206", // outside the map, the vignette edge
  obsidian: "#07050c", // the darkest stone
  glass: "#0d0916", // the glass floor
  stone: "#181026", // obsidian walls, the fireplace
  soot: "#0a0507", // the fireplace opening

  // ember: fire, braziers, candles
  ember: "#ff6a12",
  emberHot: "#ffa030",
  emberCore: "#ffe27a",
  emberGlow: "#ff7a24", // the colour fire casts on its surroundings
  candleGlow: "#ffa850",

  // ink: notes, links, the graph, water
  ink: "#2d7dff",
  inkBright: "#6cb4ff",
  inkDeep: "#06143c",
  inkGlow: "#2a6cff",

  // brass: Brass, the bell, fittings
  brass: "#f0b43a",
  brassDark: "#7a5216",
  brassGlow: "#ffc24a",

  // the other accents already in the vault
  violet: "#9a5cff", // a fleck of light in the glass floor
  tally: "#3ff5df", // Tally's teal
  wine: "#5c0f24", // the welcome mat
  velvet: "#4a0f38", // the couch

  // wood, cloth and paper: kept dark, so the accents carry the colour
  wood: "#3e2212",
  woodDark: "#26140a",
  iron: "#1c1820",
  steel: "#5a6070",
  parchment: "#efe4c6",
  parchmentDim: "#a89a78",
  writing: "#3a3040",
  skin: "#d9b48a",
  shadow: "rgba(0,0,0,0.45)",
  pin: "#ff3a4a", // the newest pin on the notice board
  hover: "rgba(255,224,102,0.6)",
};

// Base light at room level 1 with no warmth: cool and dark, so a room's light comes from its level
// and its flames. world.lighting in world/vault.json scales (`level`) and tints (`warm`) it per room.
export const AMBIENT = [0.17, 0.14, 0.3];
// The same brightness, tinted toward firelight.
export const AMBIENT_WARM = [0.34, 0.19, 0.08];
// Characters never sink below this light (per channel), so they stay readable in the dimmest room.
export const CREATURE_MIN = [0.5, 0.46, 0.52];

// Hex (or a palette name) to [r, g, b]. rgba() strings are not resolved here; draw them directly.
export function toRgb(colour) {
  const hex = colour && colour[0] !== "#" ? PALETTE[colour] || "#ff00ff" : colour || "#ff00ff";
  const n = parseInt(hex.slice(1), 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

// Neutral white light at level 1, for bright rooms: `white` 1 replaces AMBIENT's cool violet with
// this, so a bright room shows sprites in their own colours instead of tinted purple.
export const AMBIENT_WHITE = [0.3, 0.3, 0.3];

// A room's light row with its preset filled in: {"preset": "gloom"} takes the preset's level,
// warmth and whiteness from world.lighting.presets, and any key the row sets itself wins.
export function roomLight(row, presets = {}) {
  const { level = 1, warm = 0, white = 0 } = { ...((row && presets[row.preset]) || {}), ...(row || {}) };
  return { level, warm, white };
}

// The base light [r, g, b] for a room's { level, warm, white }: AMBIENT blended toward
// AMBIENT_WHITE by white, then tinted toward AMBIENT_WARM by warm, then scaled by level.
// Flames add to it (iso.js lightAt).
export function baseLight({ level = 1, warm = 0, white = 0 } = {}) {
  return AMBIENT.map((v, i) => {
    const hue = v * (1 - white) + AMBIENT_WHITE[i] * white;
    return level * (hue * (1 - warm) + AMBIENT_WARM[i] * warm);
  });
}
