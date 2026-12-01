"""Enlarge a small pixel-art PNG for Tally to look at (look_closer): nearest neighbour, so pixels stay
crisp, on a dark backdrop so its transparent edges read. Standard library only.

Reads 8-bit, non-interlaced PNGs: RGBA, RGB, grey, grey+alpha and palette (with tRNS), which is what
PixelLab and the game's own sprites are. Anything else raises ValueError.
"""

from __future__ import annotations

import struct
import zlib

BACKDROP = (24, 20, 30)


def read(data: bytes) -> tuple[int, int, list[list[tuple[int, int, int, int]]]]:
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    i, idat, plte, trns = 8, b"", b"", b""
    w = h = bit = ctype = inter = None
    while i < len(data):
        n = struct.unpack(">I", data[i:i + 4])[0]
        kind, chunk = data[i + 4:i + 8], data[i + 8:i + 8 + n]
        i += 12 + n
        if kind == b"IHDR":
            w, h, bit, ctype, _, _, inter = struct.unpack(">IIBBBBB", chunk)
        elif kind == b"PLTE":
            plte = chunk
        elif kind == b"tRNS":
            trns = chunk
        elif kind == b"IDAT":
            idat += chunk
    if bit != 8 or inter or ctype not in (0, 2, 3, 4, 6):
        raise ValueError("unsupported PNG")
    bpp = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
    raw, stride, prev, o, rows = zlib.decompress(idat), w * bpp, bytearray(w * bpp), 0, []
    for _ in range(h):
        f, line = raw[o], bytearray(raw[o + 1:o + 1 + stride])
        o += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        row = []
        for x in range(w):
            px = line[x * bpp:(x + 1) * bpp]
            if ctype == 6:
                row.append(tuple(px))
            elif ctype == 2:
                row.append((*px, 255))
            elif ctype == 0:
                row.append((px[0], px[0], px[0], 255))
            elif ctype == 4:
                row.append((px[0], px[0], px[0], px[1]))
            else:
                k = px[0]
                row.append((*plte[k * 3:k * 3 + 3], trns[k] if k < len(trns) else 255))
        rows.append(row)
    return w, h, rows


def write(w: int, h: int, rows) -> bytes:
    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(v for px in r for v in px) for r in rows)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def enlarged(data: bytes, k: int = 3, pad: int = 4) -> bytes:
    """The PNG k times larger (nearest), on a dark backdrop with a small margin, as RGB PNG bytes."""
    w, h, rows = read(data)
    W, H = (w + 2 * pad) * k, (h + 2 * pad) * k
    out = [[BACKDROP] * W for _ in range(H)]
    for y in range(h):
        for x in range(w):
            r, g, b, a = rows[y][x]
            if not a:
                continue
            t = a / 255
            c = (round(r * t + BACKDROP[0] * (1 - t)), round(g * t + BACKDROP[1] * (1 - t)), round(b * t + BACKDROP[2] * (1 - t)))
            for dy in range(k):
                line = out[(y + pad) * k + dy]
                for dx in range(k):
                    line[(x + pad) * k + dx] = c
    return write(W, H, out)
