#!/usr/bin/env python3
"""Save one PixelLab image into web/assets/, the one narrow download a code errand may run.

Usage: python3 scripts/fetch_asset.py <url> <dest> [--force] [--expect WxH]

- The URL must be https on api.pixellab.ai, in the forms the PixelLab MCP tools return:
  /mcp/<kind>/<id>/download for any kind (lowercase letters and hyphens, e.g. tiles-pro), or
  /mcp/{images,objects,characters,tilesets,isometric-tile}/<id>/{image,spritesheet}, with at most the query
  keys `inline` and `layout`. Redirects are not followed (a CDN redirect fails; add ?inline=true).
- <dest> must resolve, symlinks included, to a .png file under web/assets/. An existing file is kept
  unless --force is given.
- A ZIP download (create_tiles_pro sends its sheet as a ZIP of tiles) needs a folder as <dest>
  instead, under web/assets/ and named in lower case letters, digits and _. Only the .png files in
  it are saved, as <folder>/<folder>_<n>.png (n: the tile number at the end of the name inside the
  ZIP, else its position), each checked like a single download. Every tile is checked before any is
  written; other files in the ZIP are skipped and listed.
- A light guard only: the bytes must be a valid PNG; prints width, height and whether any pixel has
  partial alpha. --expect WxH fails when the size differs. No masking, seam checks or editing.

Exit codes: 0 saved, 2 usage, 3 URL refused, 4 destination refused, 5 download failed,
6 not a valid PNG (or ZIP of PNGs) or wrong size. Standard library only.
"""

from __future__ import annotations

import argparse
import io
import os
import re
import struct
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
import zlib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "web" / "assets"

ALLOWED_HOST = "api.pixellab.ai"
# Any MCP kind's /download (kind: lowercase letters joined by single hyphens), plus the older image forms.
DOWNLOAD_RE = re.compile(r"^/mcp/[a-z]+(?:-[a-z]+)*/[A-Za-z0-9](?:[A-Za-z0-9-]{0,62}[A-Za-z0-9])?/download$")
IMAGE_RE = re.compile(r"^/mcp/(images|objects|characters|tilesets|isometric-tile)/[A-Za-z0-9-]{1,64}/(image|spritesheet)$")
QUERY_KEYS = {"inline", "layout"}
MAX_BYTES = 20 * 1024 * 1024
MAX_TILES = 64  # PNGs saved from one ZIP
FOLDER_RE = re.compile(r"^[a-z0-9_]+$")
TIMEOUT = 60

EXIT_OK, EXIT_USAGE, EXIT_URL, EXIT_DEST, EXIT_DOWNLOAD, EXIT_PNG = 0, 2, 3, 4, 5, 6
PNG_SIG = b"\x89PNG\r\n\x1a\n"
ZIP_SIG = b"PK\x03\x04"


class Refused(Exception):
    def __init__(self, code: int, message: str):
        super().__init__(message)
        self.code = code


def check_url(url: str) -> str:
    """The URL unchanged when it is one PixelLab's MCP hands out, else Refused(EXIT_URL)."""
    try:
        parts = urllib.parse.urlsplit(url)
        port = parts.port
    except ValueError:
        raise Refused(EXIT_URL, f"refused URL: cannot parse {url!r}")
    if parts.scheme != "https":
        raise Refused(EXIT_URL, "refused URL: only https is allowed")
    if parts.username or parts.password or port not in (None, 443):
        raise Refused(EXIT_URL, "refused URL: no credentials or custom port allowed")
    if (parts.hostname or "").lower() != ALLOWED_HOST:
        raise Refused(EXIT_URL, f"refused URL: host must be {ALLOWED_HOST}, got {parts.hostname!r}")
    if not (DOWNLOAD_RE.match(parts.path) or IMAGE_RE.match(parts.path)):
        raise Refused(EXIT_URL, f"refused URL: path {parts.path!r} is not a PixelLab MCP image download")
    keys = {k for k, _ in urllib.parse.parse_qsl(parts.query, keep_blank_values=True)}
    if keys - QUERY_KEYS:
        raise Refused(EXIT_URL, f"refused URL: query keys {sorted(keys - QUERY_KEYS)} not allowed")
    if parts.fragment:
        raise Refused(EXIT_URL, "refused URL: no fragment allowed")
    return url


def check_dest(dest: str, force: bool, assets: Path = ASSETS) -> Path:
    """The resolved destination when it is a .png under `assets`, else Refused(EXIT_DEST)."""
    raw = Path(dest)
    if not raw.is_absolute():
        raw = Path.cwd() / raw
    if raw.is_symlink():
        raise Refused(EXIT_DEST, f"refused destination: {dest} is a symlink")
    resolved = raw.resolve()
    root = assets.resolve()
    if resolved == root or root not in resolved.parents:
        raise Refused(EXIT_DEST, f"refused destination: {dest} is not under web/assets/")
    if resolved.suffix.lower() != ".png":
        raise Refused(EXIT_DEST, f"refused destination: {dest} must end in .png")
    if resolved.exists() and not force:
        raise Refused(EXIT_DEST, f"refused destination: {dest} exists (use --force to overwrite)")
    if resolved.exists() and not resolved.is_file():
        raise Refused(EXIT_DEST, f"refused destination: {dest} is not a file")
    return resolved


def check_dest_dir(dest: str, assets: Path = ASSETS) -> Path:
    """The resolved folder for a ZIP's tiles when it is under `assets` and named [a-z0-9_]+, else
    Refused(EXIT_DEST). It may not exist yet."""
    raw = Path(dest)
    if not raw.is_absolute():
        raw = Path.cwd() / raw
    if raw.is_symlink():
        raise Refused(EXIT_DEST, f"refused destination: {dest} is a symlink")
    resolved = raw.resolve()
    root = assets.resolve()
    if resolved == root or root not in resolved.parents:
        raise Refused(EXIT_DEST, f"refused destination: {dest} is not under web/assets/")
    if resolved.suffix:
        raise Refused(EXIT_DEST, f"refused destination: {dest} must be a folder for a ZIP of tiles")
    if not FOLDER_RE.match(resolved.name):
        raise Refused(EXIT_DEST, f"refused destination: folder name {resolved.name!r} must be lower case "
                                 "letters, digits and _")
    if resolved.exists() and not resolved.is_dir():
        raise Refused(EXIT_DEST, f"refused destination: {dest} is not a folder")
    return resolved


def unzip_pngs(data: bytes) -> tuple[list[tuple[str, bytes]], list[str]]:
    """The PNG files in a ZIP as (tile number, bytes), in order, and the names of what was skipped.
    Refused(EXIT_PNG) for a bad ZIP, one with no PNGs, too many, or a member too large."""
    try:
        archive = zipfile.ZipFile(io.BytesIO(data))
        infos = [i for i in archive.infolist() if not i.is_dir()]
    except (zipfile.BadZipFile, ValueError):
        raise Refused(EXIT_PNG, "not a valid ZIP")
    pngs = [i for i in infos if i.filename.lower().endswith(".png")]
    skipped = [i.filename for i in infos if i not in pngs]
    if not pngs:
        raise Refused(EXIT_PNG, "the ZIP holds no PNG files")
    if len(pngs) > MAX_TILES:
        raise Refused(EXIT_PNG, f"the ZIP holds {len(pngs)} PNG files, more than {MAX_TILES}")
    out, seen = [], set()
    for pos, info in enumerate(pngs):
        if info.file_size > MAX_BYTES:
            raise Refused(EXIT_PNG, f"{info.filename} is larger than {MAX_BYTES} bytes")
        try:
            with archive.open(info) as f:
                body = f.read(MAX_BYTES + 1)
        except (zipfile.BadZipFile, OSError, RuntimeError, zlib.error):
            raise Refused(EXIT_PNG, f"{info.filename} could not be read from the ZIP")
        if len(body) > MAX_BYTES:
            raise Refused(EXIT_PNG, f"{info.filename} is larger than {MAX_BYTES} bytes")
        number = re.search(r"(\d+)\.png$", info.filename, flags=re.I)
        n = (number.group(1).lstrip("0") or "0") if number else str(pos)
        if n in seen:
            n = str(pos)
        if n in seen:
            raise Refused(EXIT_PNG, f"two tiles in the ZIP would both be number {n}")
        seen.add(n)
        out.append((n, body))
    return out, skipped


def _write(target: Path, data: bytes, shown: str) -> None:
    fd, tmp = tempfile.mkstemp(dir=target.parent, suffix=".part")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp, target)
    except OSError as e:
        Path(tmp).unlink(missing_ok=True)
        raise Refused(EXIT_DEST, f"could not write {shown}: {e.strerror or e}")


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise Refused(EXIT_DOWNLOAD, f"download failed: redirected to {urllib.parse.urlsplit(newurl).hostname!r}, "
                                     "not followed (try adding ?inline=true)")


def download(url: str, opener=None) -> bytes:
    """The body of `url`, at most MAX_BYTES, without following redirects."""
    opener = opener or urllib.request.build_opener(_NoRedirect)
    request = urllib.request.Request(url, headers={"User-Agent": "obsidian-vault-fetch-asset/1"})
    try:
        with opener.open(request, timeout=TIMEOUT) as response:
            body = response.read(MAX_BYTES + 1)
    except Refused:
        raise
    except urllib.error.HTTPError as e:
        e.close()
        raise Refused(EXIT_DOWNLOAD, f"download failed: HTTP {e.code}")
    except (urllib.error.URLError, OSError, ValueError) as e:
        raise Refused(EXIT_DOWNLOAD, f"download failed: {getattr(e, 'reason', e)}")
    if len(body) > MAX_BYTES:
        raise Refused(EXIT_DOWNLOAD, f"download failed: larger than {MAX_BYTES} bytes")
    return body


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if pa <= pb and pa <= pc else (b if pb <= pc else c)


def _unfilter(raw: bytes, width: int, height: int, bpp: int) -> list[bytes]:
    stride = width * bpp
    rows, prev, pos = [], bytearray(stride), 0
    for _ in range(height):
        kind = raw[pos]
        line = bytearray(raw[pos + 1:pos + 1 + stride])
        pos += 1 + stride
        if len(line) != stride or kind > 4:
            raise ValueError("bad scanline")
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if kind == 1:
                line[i] = (line[i] + a) & 0xFF
            elif kind == 2:
                line[i] = (line[i] + b) & 0xFF
            elif kind == 3:
                line[i] = (line[i] + ((a + b) >> 1)) & 0xFF
            elif kind == 4:
                line[i] = (line[i] + _paeth(a, b, c)) & 0xFF
        rows.append(bytes(line))
        prev = line
    return rows


def inspect_png(data: bytes) -> tuple[int, int, str]:
    """(width, height, partial alpha: "yes", "no" or "unknown"), or Refused(EXIT_PNG)."""
    if not data.startswith(PNG_SIG):
        raise Refused(EXIT_PNG, "not a PNG: bad signature")
    pos, chunks = len(PNG_SIG), []
    try:
        while pos < len(data):
            length, kind = struct.unpack(">I4s", data[pos:pos + 8])
            body = data[pos + 8:pos + 8 + length]
            crc = struct.unpack(">I", data[pos + 8 + length:pos + 12 + length])[0]
            if len(body) != length or zlib.crc32(kind + body) & 0xFFFFFFFF != crc:
                raise ValueError("bad chunk")
            chunks.append((kind, body))
            pos += 12 + length
            if kind == b"IEND":
                break
    except (struct.error, ValueError):
        raise Refused(EXIT_PNG, "not a valid PNG: truncated or corrupt chunk")
    if not chunks or chunks[0][0] != b"IHDR" or chunks[-1][0] != b"IEND" or len(chunks[0][1]) != 13:
        raise Refused(EXIT_PNG, "not a valid PNG: missing IHDR or IEND")
    width, height, depth, ctype, _, _, interlace = struct.unpack(">IIBBBBB", chunks[0][1])
    if width == 0 or height == 0:
        raise Refused(EXIT_PNG, "not a valid PNG: zero size")
    idat = b"".join(body for kind, body in chunks if kind == b"IDAT")
    if not idat:
        raise Refused(EXIT_PNG, "not a valid PNG: no image data")
    try:
        raw = zlib.decompress(idat)
    except zlib.error:
        raise Refused(EXIT_PNG, "not a valid PNG: image data does not decompress")
    trns = next((body for kind, body in chunks if kind == b"tRNS"), None)
    if ctype == 3:  # palette: partial alpha lives in tRNS
        return width, height, "yes" if trns and any(0 < v < 255 for v in trns) else "no"
    if ctype not in (4, 6):
        return width, height, "no"  # grey or RGB: alpha only via a single tRNS colour, never partial
    if interlace or depth not in (8, 16):
        return width, height, "unknown"
    channels = 2 if ctype == 4 else 4
    size = depth // 8
    bpp = channels * size
    try:
        rows = _unfilter(raw, width, height, bpp)
    except (ValueError, IndexError):
        raise Refused(EXIT_PNG, "not a valid PNG: image data has the wrong length")
    full = (1 << depth) - 1
    for row in rows:
        for x in range(width):
            off = x * bpp + (channels - 1) * size
            alpha = row[off] if size == 1 else (row[off] << 8 | row[off + 1])
            if 0 < alpha < full:
                return width, height, "yes"
    return width, height, "no"


def parse_expect(text: str) -> tuple[int, int]:
    match = re.fullmatch(r"(\d+)x(\d+)", text or "")
    if not match:
        raise Refused(EXIT_USAGE, f"bad --expect {text!r}: use WxH, for example 64x64")
    return int(match.group(1)), int(match.group(2))


def fetch(url: str, dest: str, force: bool = False, expect: str | None = None,
          opener=None, assets: Path = ASSETS) -> str:
    """Check, download, verify and save. Returns the one-line summary; raises Refused."""
    check_url(url)
    want = parse_expect(expect) if expect else None
    if Path(dest).suffix.lower() != ".png":
        folder = check_dest_dir(dest, assets)
        data = download(url, opener)
        if not data.startswith(ZIP_SIG):
            raise Refused(EXIT_DEST, "refused destination: the download is not a ZIP, so give a .png file "
                                     "as the destination")
        return fetch_zip(data, folder, force, want, assets)
    target = check_dest(dest, force, assets)
    data = download(url, opener)
    if data.startswith(ZIP_SIG):
        raise Refused(EXIT_PNG, "the download is a ZIP of tiles, not a PNG: give a folder under "
                                "web/assets/ as the destination instead of a .png file")
    width, height, partial = inspect_png(data)
    if want and (width, height) != want:
        raise Refused(EXIT_PNG, f"wrong size: got {width}x{height}, expected {want[0]}x{want[1]}")
    target.parent.mkdir(parents=True, exist_ok=True)
    check_dest(str(target), force, assets)  # again, now that the folder exists
    _write(target, data, dest)
    shown = target.relative_to(assets.resolve().parent.parent) if assets == ASSETS else target.name
    return f"saved {shown}: {width}x{height}, partial alpha: {partial}"


def fetch_zip(data: bytes, folder: Path, force: bool, want: tuple[int, int] | None, assets: Path) -> str:
    """Check every PNG in the ZIP, then save them all in `folder`. Returns one line per tile."""
    tiles, skipped = unzip_pngs(data)
    plan = []
    for n, body in tiles:
        try:
            width, height, partial = inspect_png(body)
        except Refused as e:
            raise Refused(e.code, f"tile {n}: {e}")
        if want and (width, height) != want:
            raise Refused(EXIT_PNG, f"tile {n}: wrong size: got {width}x{height}, expected {want[0]}x{want[1]}")
        target = folder / f"{folder.name}_{n}.png"
        if target.is_symlink() or (target.exists() and not target.is_file()):
            raise Refused(EXIT_DEST, f"refused destination: {target.name} is not a plain file")
        if target.exists() and not force:
            raise Refused(EXIT_DEST, f"refused destination: {target.name} exists (use --force to overwrite)")
        plan.append((target, body, f"{width}x{height}, partial alpha: {partial}"))
    folder.mkdir(parents=True, exist_ok=True)
    check_dest_dir(str(folder), assets)  # again, now that it exists
    root = assets.resolve().parent.parent if assets == ASSETS else folder.parent
    lines = []
    for target, body, info in plan:
        _write(target, body, target.name)
        lines.append(f"saved {target.relative_to(root)}: {info}")
    lines.append(f"{len(plan)} tiles from the ZIP" + (f"; skipped (not PNG): {', '.join(skipped)}" if skipped else ""))
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Save one PixelLab image (or a ZIP of tiles) under web/assets/.")
    parser.add_argument("url")
    parser.add_argument("dest")
    parser.add_argument("--force", action="store_true", help="overwrite an existing file")
    parser.add_argument("--expect", metavar="WxH", help="fail unless the image is this size")
    try:
        args = parser.parse_args(argv)
    except SystemExit as e:
        return EXIT_USAGE if e.code else EXIT_OK
    try:
        print(fetch(args.url, args.dest, args.force, args.expect))
        return EXIT_OK
    except Refused as e:
        print(f"error: {e}", file=sys.stderr)
        return e.code


if __name__ == "__main__":
    sys.exit(main())
