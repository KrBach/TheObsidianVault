# Fonts

## Vault Pixel (`vault-pixel.ttf`)

The interface's pixel font, used for headings and labels (window titles, the menu's section labels,
the HUD buttons, portrait names, the right-click menu's header, ledger and board kinds).

- **Source:** drawn for this game. The glyphs are the `GLYPHS` table in
  [obsidian_vault/pixel_font.py](../../obsidian_vault/pixel_font.py), and the file is built from it
  with `python3 -m obsidian_vault.pixel_font`. Edit the table, never the `.ttf`;
  [tests/test_pixel_font.py](../../tests/test_pixel_font.py) fails when the file is stale.
- **Licence:** CC0 1.0 Universal, a public-domain dedication
  (https://creativecommons.org/publicdomain/zero/1.0/). Use, change and share it freely, with or
  without credit. This applies to the font and its glyph table only; the rest of the repository stays
  under the GPL in [LICENSE](../../LICENSE).
- **What it covers:** 5×7 capitals, digits and ASCII punctuation, plus `· × – — ‘ ’ “ ” …`.
  Lowercase letters show as capitals (a caps face, like many 90s game fonts). Anything else
  (accented letters, symbols such as ☰) falls through, character by character, to the fallback.
- **Sizes:** one font pixel is 1/8 em, so it is crisp at multiples of 8px: 8px for small labels,
  16px for titles.
- **Fallback:** the body's monospace stack (`--font` in [style.css](../style.css): DejaVu Sans
  Mono, Menlo, Consolas, Courier New). If the file fails to load, the labels simply show in that.

Body text (the talk log, notes, diffs) stays in the monospace stack at 14px, for reading.
