"""The game's pixel font: the committed file matches its glyph table, and it is a well-formed TrueType
font (table directory, checksums, the tables a browser's font sanitiser insists on, the cmap)."""

import struct
import unittest

from obsidian_vault import pixel_font

REQUIRED = {b"OS/2", b"cmap", b"glyf", b"head", b"hhea", b"hmtx", b"loca", b"maxp", b"name", b"post"}


def tables(data: bytes) -> dict:
    _, n = struct.unpack(">IH", data[:6])
    out = {}
    for i in range(n):
        tag, check, off, length = struct.unpack(">4sIII", data[12 + 16 * i:28 + 16 * i])
        out[tag] = (check, off, length)
    return out


def cmap_lookup(data: bytes, cmap_off: int, code: int) -> int:
    n_sub = struct.unpack(">H", data[cmap_off + 2:cmap_off + 4])[0]
    for i in range(n_sub):
        plat, enc, off = struct.unpack(">HHI", data[cmap_off + 4 + 8 * i:cmap_off + 12 + 8 * i])
        if (plat, enc) != (3, 1):
            continue
        sub = cmap_off + off
        seg2 = struct.unpack(">H", data[sub + 6:sub + 8])[0]
        n = seg2 // 2
        ends = struct.unpack(f">{n}H", data[sub + 14:sub + 14 + seg2])
        starts = struct.unpack(f">{n}H", data[sub + 16 + seg2:sub + 16 + 2 * seg2])
        deltas = struct.unpack(f">{n}H", data[sub + 16 + 2 * seg2:sub + 16 + 3 * seg2])
        for s, e, d in zip(starts, ends, deltas):
            if s <= code <= e:
                return (code + d) & 0xFFFF
        return 0
    raise AssertionError("no Windows Unicode cmap")


class PixelFont(unittest.TestCase):
    def setUp(self):
        self.data = pixel_font.build()

    def test_committed_file_is_current(self):
        self.assertTrue(pixel_font.OUT.exists(), "run: python3 -m obsidian_vault.pixel_font")
        self.assertEqual(pixel_font.OUT.read_bytes(), self.data,
                         "art/fonts/vault-pixel.ttf is stale: run python3 -m obsidian_vault.pixel_font")

    def test_tables_and_checksums(self):
        t = tables(self.data)
        self.assertTrue(REQUIRED <= set(t), set(t))
        self.assertEqual(list(t), sorted(t))
        for tag, (check, off, length) in t.items():
            self.assertLessEqual(off + length, len(self.data))
            self.assertEqual(off % 4, 0, tag)
            if tag != b"head":
                self.assertEqual(pixel_font._checksum(self.data[off:off + length]), check, tag)
        self.assertEqual(pixel_font._checksum(self.data), 0xB1B0AFBA)
        head = t[b"head"][1]
        self.assertEqual(struct.unpack(">I", self.data[head + 12:head + 16])[0], 0x5F0F3CF5)
        self.assertEqual(struct.calcsize(">HhHHHhhhhhhhhhhh10s4I4sHHHhhhHHIIhhHHH"), t[b"OS/2"][2])
        self.assertEqual(t[b"OS/2"][2], 96)
        self.assertEqual(t[b"maxp"][2], 32)
        self.assertEqual(t[b"hhea"][2], 36)
        self.assertEqual(t[b"head"][2], 54)

    def test_glyph_counts_agree(self):
        t = tables(self.data)
        n = struct.unpack(">H", self.data[t[b"maxp"][1] + 4:t[b"maxp"][1] + 6])[0]
        self.assertEqual(n, len(pixel_font.GLYPHS) + 2)
        self.assertEqual(t[b"hmtx"][2], 4 * n)
        self.assertEqual(t[b"loca"][2], 4 * (n + 1))
        loca = struct.unpack(f">{n + 1}I", self.data[t[b"loca"][1]:t[b"loca"][1] + 4 * (n + 1)])
        self.assertEqual(list(loca), sorted(loca))
        self.assertEqual(loca[-1], t[b"glyf"][2])

    def test_cmap_covers_labels(self):
        off = tables(self.data)[b"cmap"][1]
        for ch in "ABCXYZ0123456789 .,:·×!?":
            self.assertNotEqual(cmap_lookup(self.data, off, ord(ch)), 0, ch)
        # lowercase shares the capitals
        self.assertEqual(cmap_lookup(self.data, off, ord("a")), cmap_lookup(self.data, off, ord("A")))
        self.assertEqual(cmap_lookup(self.data, off, ord("ø")), 0)  # not drawn: the fallback font shows it

    def test_glyph_rows(self):
        for ch, spec in pixel_font.GLYPHS.items():
            rows = pixel_font._rows(spec)
            self.assertEqual(len(rows), pixel_font.CAP + pixel_font.DESC, ch)
            self.assertTrue(set("".join(rows)) <= {"#", "."}, ch)

    def test_rects_cover_exactly_the_lit_pixels(self):
        for ch, spec in pixel_font.GLYPHS.items():
            rows = pixel_font._rows(spec)
            lit = [i for r in rows for i, c in enumerate(r) if c == "#"]
            left = min(lit)
            want = {(i - left, pixel_font.CAP - 1 - r) for r, row in enumerate(rows)
                    for i, c in enumerate(row) if c == "#"}
            got = set()
            for x0, y0, x1, y1 in pixel_font._rects(spec)[0]:
                cells = {(x, y) for x in range(x0, x1) for y in range(y0, y1)}
                self.assertFalse(cells & got, f"{ch}: overlapping rectangles")
                got |= cells
            self.assertEqual(got, want, ch)


if __name__ == "__main__":
    unittest.main()
