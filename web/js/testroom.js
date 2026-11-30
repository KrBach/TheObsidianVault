// The test room: a debug view for judging a drop-in sprite (docs/tile-spec.md). Off by default;
// opened with F9 or "Test room" in the Esc menu. For the chosen tile it draws, at every zoom and
// under each sample light (dark, bright, and each by a fire), the file from web/assets/ next to the
// art the game draws without it. When the file has a self-lit mask (<id>_glow.png), a third column
// shows the file without the mask, so the mask's effect is side by side. All go through the
// renderer's own drawing and lighting, so what shows here is what the map shows.

import { ZOOMS } from "./view.js";
import { PALETTE } from "./palette.js";
import { WALL_VARIANTS, wallChain } from "./sprites.js";

const $ = (id) => document.getElementById(id);

export function initTestRoom(getRenderer) {
  const el = $("testroom"), pick = $("testroom-pick"), canvas = $("testroom-canvas");

  function fillList(r) {
    const have = new Set(r.assets.ids());
    // tile ids plus the wall variants (sprites.js), which are drawn as a wall with that orientation
    const all = [...Object.keys(r.tiles), ...("wall" in r.tiles ? WALL_VARIANTS : [])];
    const ids = all.sort((a, b) => (have.has(b) - have.has(a)) || a.localeCompare(b));
    const keep = pick.value;
    pick.replaceChildren(...ids.map((id) => {
      const o = document.createElement("option");
      o.value = id;
      const glow = r.assets.glows[id] ? ` + ${id}_glow.png` : "";
      if (have.has(id)) o.textContent = `${id} (file: assets/${id}.png${glow})`;
      else if (WALL_VARIANTS.includes(id)) {
        const used = wallChain(id).find((n) => have.has(n));
        o.textContent = `${id} (no file yet; shows ${used ? `assets/${used}.png` : "the drawn wall"})`;
      } else o.textContent = `${id} (no file yet)`;
      return o;
    }));
    if (ids.includes(keep)) pick.value = keep;
  }

  function draw() {
    const r = getRenderer();
    if (!r) return;
    const id = pick.value;
    // a wall variant without its own file shows the file it falls back to
    const img = WALL_VARIANTS.includes(id) ? wallChain(id).map((n) => r.assets.get(n)).find(Boolean) || null : r.assets.get(id);
    const glow = img ? r.assets.glowOf(img) : null;
    const lights = r.sampleLights();
    const label = 14;
    // columns per light: the file (with its mask), the file without its mask (only when it has
    // one), and the current art
    const cols = glow
      ? [["file", true, true], ["file, no glow", true, false], ["current", false, true]]
      : [["file", true, true], ["current", false, true]];
    // one cell per (light, column); sized for the sprite, or a wall-height tile without one
    const w0 = Math.max(80, (img?.naturalWidth || 64) + 16), h0 = Math.max(110, (img?.naturalHeight || 88) + 24);
    const rows = ZOOMS.map((z) => ({ z, h: h0 * z + label }));
    const width = lights.length * cols.length * w0 * ZOOMS[ZOOMS.length - 1];
    canvas.width = width;
    canvas.height = rows.reduce((s, q) => s + q.h, 0) + label;
    const c = canvas.getContext("2d");
    c.fillStyle = PALETTE.void;
    c.fillRect(0, 0, canvas.width, canvas.height);
    c.font = "11px monospace";
    c.fillStyle = PALETTE.parchmentDim;
    if (!img) c.fillText(r.assets.ids().includes(id) ? "file still loading or bad (see the console)" : `no assets/${id}.png: both columns show the current art`, 4, 11);
    let y = label;
    for (const { z, h } of rows) {
      let x = 0;
      for (const [name, light] of lights) {
        for (const [col, asset, withGlow] of cols) {
          const cw = w0 * z;
          c.fillStyle = PALETTE.parchmentDim;
          c.fillText(`${z}x ${name}: ${col}`, x + 4, y + 11);
          r.drawSample(c, id, light, z, x + cw / 2, y + h - 20 * z, asset, 0, withGlow);
          x += cw;
        }
      }
      y += h;
    }
  }

  const isOpen = () => !el.hidden;
  function open() {
    const r = getRenderer();
    if (!r) return;
    fillList(r);
    el.hidden = false;
    draw();
    setTimeout(draw, 300); // a file still loading when the room opened
  }
  function close() { el.hidden = true; }
  pick.addEventListener("change", draw);
  $("testroom-close").addEventListener("click", close);
  return { open, close, isOpen };
}
