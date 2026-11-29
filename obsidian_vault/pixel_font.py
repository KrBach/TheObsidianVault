"""Vault Pixel: the game's own pixel font, built from the glyph table below.

A small caps-only bitmap face (5x7 capitals, lowercase maps to the capitals) for interface headings
and labels. It is drawn for this game and dedicated to the public domain (CC0 1.0); see
web/fonts/README.md. The font file is generated, so edit the glyphs here and rebuild:

    python3 -m obsidian_vault.pixel_font            # writes web/fonts/vault-pixel.ttf

The writer is plain Python (no fontTools): every lit pixel row-run becomes a square-cornered
TrueType contour, one font unit grid step per pixel. One pixel is 1/8 em, so the face is crisp at
font sizes that are multiples of 8px (8px: one CSS pixel per font pixel; 16px: two).
tests/test_pixel_font.py checks that the committed file matches this table.
"""

from __future__ import annotations

import struct
from pathlib import Path

FAMILY = "Vault Pixel"
VERSION = "Version 1.000"
UPEM = 1024
PX = UPEM // 8          # one pixel in font units
CAP = 7                 # rows above the baseline
DESC = 2                # rows below it
SPACE_PX = 4            # advance of the space, in pixels
OUT = Path(__file__).resolve().parent.parent / "web" / "fonts" / "vault-pixel.ttf"
# a fixed timestamp, so a rebuild gives the same bytes (seconds since 1904-01-01; 2026-11-29)
STAMP = 3847392000

# Rows top to bottom, "/" between rows, "#" lit. Seven rows sit on the baseline; an eighth and
# ninth go below it. Columns are trimmed, and each glyph advances its width plus one pixel.
GLYPHS = {
    "A": ".###./#...#/#...#/#####/#...#/#...#/#...#",
    "B": "####./#...#/#...#/####./#...#/#...#/####.",
    "C": ".###./#...#/#..../#..../#..../#...#/.###.",
    "D": "####./#...#/#...#/#...#/#...#/#...#/####.",
    "E": "#####/#..../#..../####./#..../#..../#####",
    "F": "#####/#..../#..../####./#..../#..../#....",
    "G": ".###./#...#/#..../#.###/#...#/#...#/.####",
    "H": "#...#/#...#/#...#/#####/#...#/#...#/#...#",
    "I": "###/.#./.#./.#./.#./.#./###",
    "J": "..###/...#./...#./...#./#..#./#..#./.##..",
    "K": "#...#/#..#./#.#../##.../#.#../#..#./#...#",
    "L": "#..../#..../#..../#..../#..../#..../#####",
    "M": "#...#/##.##/#.#.#/#.#.#/#...#/#...#/#...#",
    "N": "#...#/#...#/##..#/#.#.#/#..##/#...#/#...#",
    "O": ".###./#...#/#...#/#...#/#...#/#...#/.###.",
    "P": "####./#...#/#...#/####./#..../#..../#....",
    "Q": ".###./#...#/#...#/#...#/#.#.#/#..#./.##.#",
    "R": "####./#...#/#...#/####./#.#../#..#./#...#",
    "S": ".###./#...#/#..../.###./....#/#...#/.###.",
    "T": "#####/..#../..#../..#../..#../..#../..#..",
    "U": "#...#/#...#/#...#/#...#/#...#/#...#/.###.",
    "V": "#...#/#...#/#...#/#...#/#...#/.#.#./..#..",
    "W": "#...#/#...#/#...#/#.#.#/#.#.#/#.#.#/.#.#.",
    "X": "#...#/#...#/.#.#./..#../.#.#./#...#/#...#",
    "Y": "#...#/#...#/.#.#./..#../..#../..#../..#..",
    "Z": "#####/....#/...#./..#../.#.../#..../#####",
    "0": ".###./#...#/#..##/#.#.#/##..#/#...#/.###.",
    "1": ".#./##./.#./.#./.#./.#./###",
    "2": ".###./#...#/....#/...#./..#../.#.../#####",
    "3": "#####/...#./..#../...#./....#/#...#/.###.",
    "4": "...#./..##./.#.#./#..#./#####/...#./...#.",
    "5": "#####/#..../####./....#/....#/#...#/.###.",
    "6": "..##./.#.../#..../####./#...#/#...#/.###.",
    "7": "#####/....#/...#./..#../.#.../.#.../.#...",
    "8": ".###./#...#/#...#/.###./#...#/#...#/.###.",
    "9": ".###./#...#/#...#/.####/....#/...#./.##..",
    "!": "#/#/#/#/#/./#",
    '"': "#.#/#.#/.../.../.../.../...",
    "#": ".#.#./.#.#./#####/.#.#./#####/.#.#./.#.#.",
    "$": "..#../.####/#.#../.###./..#.#/####./..#..",
    "%": "##..#/##..#/...#./..#../.#.../#..##/#..##",
    "&": ".##../#..#./#.#../.#.../#.#.#/#..#./.##.#",
    "'": "#/#/./././././.",
    "(": "..#/.#./#../#../#../.#./..#",
    ")": "#../.#./..#/..#/..#/.#./#..",
    "*": "...../..#../#.#.#/.###./#.#.#/..#../.....",
    "+": "...../..#../..#../#####/..#../..#../.....",
    ",": "../../../../../.#/.#/#./..",
    "-": "..../..../..../####/..../..../....",
    ".": "././././././#",
    "/": "....#/....#/...#./..#../.#.../#..../#....",
    ":": "./#/./././#/.",
    ";": "../.#/../../../.#/.#/#./..",
    "<": "...#/..#./.#../#.../.#../..#./...#",
    "=": "...../...../#####/...../#####/...../.....",
    ">": "#.../.#../..#./...#/..#./.#../#...",
    "?": ".###./#...#/....#/...#./..#../...../..#..",
    "@": ".###./#...#/#.###/#.#.#/#.###/#..../.###.",
    "[": "##/#./#./#./#./#./##",
    "\\": "#..../#..../.#.../..#../...#./....#/....#",
    "]": "##/.#/.#/.#/.#/.#/##",
    "^": "..#../.#.#./#...#/...../...../...../.....",
    "_": "...../...../...../...../...../...../#####",
    "`": "#./.#/../../../../..",
    "{": "..#/.#./.#./#../.#./.#./..#",
    "|": "#/#/#/#/#/#/#",
    "}": "#../.#./.#./..#/.#./.#./#..",
    "~": "...../...../.#.../#.#.#/...#./...../.....",
    "·": "./././#/./././.",                                    # middle dot
    "×": "...../#...#/.#.#./..#../.#.#./#...#/.....",          # multiplication sign
    "–": "...../...../...../#####/...../...../.....",          # en dash
    "—": "......./......./......./#######/......./......./.......",  # em dash
    "‘": ".#/#./#./../../../..",                               # left single quote
    "’": "#/#/./././././.",                                    # right single quote
    "“": ".#.#/#.#./#.#./..../..../..../....",                 # left double quote
    "”": "#.#/#.#/.../.../.../.../...",                        # right double quote
    "…": "...../...../...../...../...../...../#.#.#",          # ellipsis
}
NOTDEF = "#####/#...#/#...#/#...#/#...#/#...#/#####"

# Lowercase letters share the capitals' glyphs, and a no-break space is a space.
ALIASES = {**{c: c.upper() for c in "abcdefghijklmnopqrstuvwxyz"}, " ": " "}


def _rows(spec: str) -> list[str]:
    rows = spec.split("/")
    if len(rows) not in (CAP, CAP + DESC - 1, CAP + DESC):
        raise ValueError(f"glyph has {len(rows)} rows: {spec}")
    if len({len(r) for r in rows}) != 1:
        raise ValueError(f"glyph rows differ in width: {spec}")
    return rows + ["." * len(rows[0])] * (CAP + DESC - len(rows))


def _rects(spec: str) -> tuple[list[tuple[int, int, int, int]], int]:
    """The glyph as pixel rectangles (x0, y0, x1, y1 in pixels, y up from the baseline) and its
    trimmed width in pixels."""
    rows = _rows(spec)
    lit = [i for r in rows for i, ch in enumerate(r) if ch == "#"]
    if not lit:
        return [], 0
    left, right = min(lit), max(lit)
    runs = {}  # (x0, x1) -> list of row indices, merged into rectangles below
    for ri, row in enumerate(rows):
        x = left
        while x <= right:
            if row[x] == "#":
                start = x
                while x <= right and row[x] == "#":
                    x += 1
                runs.setdefault((start - left, x - left), []).append(ri)
            else:
                x += 1
    rects = []
    for (x0, x1), ris in runs.items():
        ris.sort()
        top = prev = ris[0]
        for ri in ris[1:] + [None]:
            if ri is not None and ri == prev + 1:
                prev = ri
                continue
            # rows top..prev, top-down index -> y up: row r spans y from CAP-1-r to CAP-r
            rects.append((x0, CAP - 1 - prev, x1, CAP - top))
            if ri is not None:
                top = prev = ri
    rects.sort(key=lambda r: (-r[3], r[0]))
    return rects, right - left + 1


def _glyph(spec: str | None):
    """(glyf bytes, advance, xMin, yMin, xMax, yMax, points, contours) for one glyph."""
    if spec is None:  # the space
        return b"", SPACE_PX * PX, 0, 0, 0, 0, 0, 0
    rects, width = _rects(spec)
    pts = []
    for x0, y0, x1, y1 in rects:  # clockwise, y up: bottom-left, top-left, top-right, bottom-right
        pts.append([(x0 * PX, y0 * PX), (x0 * PX, y1 * PX), (x1 * PX, y1 * PX), (x1 * PX, y0 * PX)])
    flat = [p for c in pts for p in c]
    xs, ys = [p[0] for p in flat], [p[1] for p in flat]
    bbox = (min(xs), min(ys), max(xs), max(ys))
    out = struct.pack(">hhhhh", len(pts), *bbox)
    out += struct.pack(f">{len(pts)}H", *[4 * (i + 1) - 1 for i in range(len(pts))])
    out += struct.pack(">H", 0)                  # no instructions
    out += bytes([0x01] * len(flat))             # every point on the curve, full-size deltas
    px = py = 0
    dx, dy = [], []
    for x, y in flat:
        dx.append(x - px), dy.append(y - py)
        px, py = x, y
    out += struct.pack(f">{len(flat)}h", *dx) + struct.pack(f">{len(flat)}h", *dy)
    return out, (width + 1) * PX, *bbox, len(flat), len(pts)


def _checksum(data: bytes) -> int:
    data += b"\0" * (-len(data) % 4)
    return sum(struct.unpack(f">{len(data) // 4}I", data)) & 0xFFFFFFFF


def _cmap(codes: dict[int, int]) -> bytes:
    segs = []  # (start, end, delta): runs of codes whose glyph ids follow each other
    for code in sorted(codes):
        gid = codes[code]
        if segs and code == segs[-1][1] + 1 and gid - code == segs[-1][2]:
            segs[-1][1] = code
        else:
            segs.append([code, code, gid - code])
    segs.append([0xFFFF, 0xFFFF, 1])
    n = len(segs)
    pow2 = 1 << (n.bit_length() - 1)
    sub = struct.pack(">HHHHHHH", 4, 0, 0, 2 * n, 2 * pow2, pow2.bit_length() - 1, 2 * n - 2 * pow2)
    sub += struct.pack(f">{n}H", *[s[1] for s in segs]) + b"\0\0"
    sub += struct.pack(f">{n}H", *[s[0] for s in segs])
    sub += struct.pack(f">{n}H", *[s[2] & 0xFFFF for s in segs])
    sub += struct.pack(f">{n}H", *[0] * n)
    sub = sub[:2] + struct.pack(">H", len(sub)) + sub[4:]
    head = struct.pack(">HH", 0, 2) + struct.pack(">HHI", 0, 3, 20) + struct.pack(">HHI", 3, 1, 20)
    return head + sub


def _name() -> bytes:
    names = {
        0: "Drawn for The Obsidian Vault, 2026. Dedicated to the public domain (CC0 1.0).",
        1: FAMILY, 2: "Regular", 3: f"{FAMILY} 1.000", 4: f"{FAMILY} Regular", 5: VERSION,
        6: FAMILY.replace(" ", "") + "-Regular",
        13: "CC0 1.0 Universal: no rights reserved.",
        14: "https://creativecommons.org/publicdomain/zero/1.0/",
    }
    recs, blob = [], b""
    for nid, text in sorted(names.items()):
        raw = text.encode("utf-16-be")
        recs.append(struct.pack(">HHHHHH", 3, 1, 0x409, nid, len(raw), len(blob)))
        blob += raw
    return struct.pack(">HHH", 0, len(recs), 6 + 12 * len(recs)) + b"".join(recs) + blob


def build() -> bytes:
    """The font file's bytes."""
    order = [None, " "] + list(GLYPHS)          # glyph 0 is .notdef
    glyphs = [_glyph(NOTDEF)] + [_glyph(None)] + [_glyph(GLYPHS[c]) for c in GLYPHS]
    codes = {ord(c): i for i, c in enumerate(order) if c}
    for alias, base in ALIASES.items():
        codes[ord(alias)] = order.index(base)

    glyf, loca = b"", []
    for g in glyphs:
        loca.append(len(glyf))
        glyf += g[0] + b"\0" * (-len(g[0]) % 4)
    loca.append(len(glyf))
    drawn = [g for g in glyphs if g[0]]
    xmin, ymin = min(g[2] for g in drawn), min(g[3] for g in drawn)
    xmax, ymax = max(g[4] for g in drawn), max(g[5] for g in drawn)
    adv = [g[1] for g in glyphs]
    ascent, descent = CAP * PX + PX, DESC * PX

    tables = {}
    tables[b"head"] = struct.pack(">IIIIHHqqhhhhHHhhh", 0x00010000, 0x00010000, 0, 0x5F0F3CF5, 0x000B,
                                  UPEM, STAMP, STAMP, xmin, ymin, xmax, ymax, 0, 8, 2, 1, 0)
    tables[b"hhea"] = struct.pack(">IhhhHhhhhhhhhhhhH", 0x00010000, ascent, -descent, 0, max(adv),
                                  0, min(a - g[4] for a, g in zip(adv, glyphs) if g[0]), xmax,
                                  1, 0, 0, 0, 0, 0, 0, 0, len(glyphs))
    tables[b"maxp"] = struct.pack(">IHHHHHHHHHHHHHH", 0x00010000, len(glyphs),
                                  max(g[6] for g in glyphs), max(g[7] for g in glyphs),
                                  0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0)
    tables[b"hmtx"] = b"".join(struct.pack(">Hh", g[1], g[2]) for g in glyphs)
    tables[b"loca"] = struct.pack(f">{len(loca)}I", *loca)
    tables[b"glyf"] = glyf
    tables[b"cmap"] = _cmap(codes)
    tables[b"name"] = _name()
    tables[b"post"] = struct.pack(">IIhhIIIII", 0x00030000, 0, -PX, PX, 0, 0, 0, 0, 0)
    avg = round(sum(a for a in adv if a) / len([a for a in adv if a]))
    tables[b"OS/2"] = struct.pack(
        ">HhHHHhhhhhhhhhhh10s4I4sHHHhhhHHIIhhHHH",
        4, avg, 400, 5, 0,
        PX * 5, PX * 5, 0, PX, PX * 5, PX * 5, 0, PX * 4,
        PX, PX * 3, 0,
        bytes([2, 11, 6, 9, 0, 0, 0, 0, 0, 0]),   # PANOSE: Latin text, sans, monospaced-ish
        0x80000003, 0, 0, 0, b"TOV ",
        0x00C0,                                   # regular, use typo metrics
        min(codes), min(max(codes), 0xFFFF),
        ascent, -descent, 0, ascent, descent, 1, 0,
        CAP * PX, CAP * PX, 0, 32, 1)

    tags = sorted(tables)
    n = len(tags)
    pow2 = 1 << (n.bit_length() - 1)
    header = struct.pack(">IHHHH", 0x00010000, n, pow2 * 16, pow2.bit_length() - 1, n * 16 - pow2 * 16)
    offset = len(header) + 16 * n
    directory, body = b"", b""
    for tag in tags:
        data = tables[tag]
        directory += struct.pack(">4sIII", tag, _checksum(data), offset + len(body), len(data))
        body += data + b"\0" * (-len(data) % 4)
    font = bytearray(header + directory + body)
    adjust = (0xB1B0AFBA - _checksum(bytes(font))) & 0xFFFFFFFF
    head_at = offset + sum(len(tables[t]) + (-len(tables[t]) % 4) for t in tags[:tags.index(b"head")])
    font[head_at + 8:head_at + 12] = struct.pack(">I", adjust)
    return bytes(font)


def main() -> None:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    data = build()
    OUT.write_bytes(data)
    print(f"wrote {OUT.relative_to(OUT.parent.parent.parent)} ({len(data)} bytes, {len(GLYPHS) + 2} glyphs)")


if __name__ == "__main__":
    main()
