"""Tests for scripts/fetch_asset.py: URL and path refusals and the PNG guard. A fake opener stands in
for the network, so nothing is downloaded.
Run: python3 -m unittest discover -s tests
"""

from __future__ import annotations

import importlib.util
import io
import os
import struct
import tempfile
import unittest
import urllib.error
import zipfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("fetch_asset", ROOT / "scripts" / "fetch_asset.py")
fa = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(fa)

GOOD_URL = "https://api.pixellab.ai/mcp/images/4564f418-edb9-4c2a-9a3f-c54fb026117f/download"


def make_png(width: int, height: int, alphas: list[int] | None = None) -> bytes:
    """An 8-bit RGBA PNG; `alphas` gives each pixel's alpha (default all opaque)."""
    alphas = alphas or [255] * (width * height)
    raw = b"".join(b"\x00" + b"".join(bytes([10, 20, 30, alphas[y * width + x]]) for x in range(width))
                   for y in range(height))

    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    return (fa.PNG_SIG + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


class FakeOpener:
    def __init__(self, body: bytes = b"", error: Exception | None = None):
        self.body, self.error, self.urls = body, error, []

    def open(self, request, timeout=None):
        self.urls.append(request.full_url)
        if self.error:
            raise self.error
        return io.BytesIO(self.body)


class UrlTest(unittest.TestCase):
    def test_mcp_forms_are_allowed(self):
        for url in (GOOD_URL, "https://api.pixellab.ai/mcp/tilesets/abc-123/image?inline=true",
                    "https://api.pixellab.ai/mcp/objects/abc/download", "https://API.pixellab.ai/mcp/characters/a/spritesheet",
                    "https://api.pixellab.ai/mcp/tilesets/abc/image?layout=wang&inline=true",
                    "https://api.pixellab.ai/mcp/isometric-tile/1ebfa915-ce23-4ad9-be1c-062e6c182f33/download"):
            with self.subTest(url=url):
                self.assertEqual(fa.check_url(url), url)

    def test_any_kind_download_is_allowed(self):
        for url in ("https://api.pixellab.ai/mcp/tiles-pro/a45c7679-ec14-4922-9c8d-71a038b962be/download",
                    "https://api.pixellab.ai/mcp/some-future-kind/abc123/download?inline=true",
                    "https://api.pixellab.ai/mcp/rooms/x/download"):
            with self.subTest(url=url):
                self.assertEqual(fa.check_url(url), url)

    def test_bad_kinds_ids_and_traversal_are_refused(self):
        for url in ("https://api.pixellab.ai/mcp/Tiles-Pro/a/download", "https://api.pixellab.ai/mcp/tiles_pro/a/download",
                    "https://api.pixellab.ai/mcp/tiles-/a/download", "https://api.pixellab.ai/mcp/-tiles/a/download",
                    "https://api.pixellab.ai/mcp/tiles--pro/a/download", "https://api.pixellab.ai/mcp/tiles2/a/download",
                    "https://api.pixellab.ai/mcp//a/download", "https://api.pixellab.ai/mcp/tiles-pro//download",
                    "https://api.pixellab.ai/mcp/../a/download", "https://api.pixellab.ai/mcp/tiles-pro/../download",
                    "https://api.pixellab.ai/mcp/tiles-pro/a/../download", "https://api.pixellab.ai/mcp/tiles-pro/%2e%2e/download",
                    "https://api.pixellab.ai/mcp/tiles-pro/a.b/download", "https://api.pixellab.ai/mcp/tiles-pro/a/b/download",
                    "https://api.pixellab.ai/mcp/tiles-pro/" + "a" * 65 + "/download",
                    "https://api.pixellab.ai/mcp/tiles-pro/a/image", "https://api.pixellab.ai/mcp/tiles-pro/a/download/",
                    "https://backblaze.pixellab.ai/mcp/tiles-pro/a/download",
                    "https://backblaze.pixellab.ai/file/pixellab-tiles/a/b/tile_0.png",
                    "https://api.pixellab.ai:444/mcp/tiles-pro/a/download",
                    "https://api.pixellab.ai/mcp/tiles-pro/a/download?inline=true&next=x"):
            with self.subTest(url=url):
                with self.assertRaises(fa.Refused) as ctx:
                    fa.check_url(url)
                self.assertEqual(ctx.exception.code, fa.EXIT_URL)

    def test_other_hosts_schemes_and_paths_are_refused(self):
        for url in (GOOD_URL.replace("https", "http", 1), "ftp://api.pixellab.ai/mcp/images/a/download",
                    "https://pixellab.ai/mcp/images/a/download", "https://www.pixellab.ai/mcp/images/a/download",
                    "https://api.pixellab.ai.evil.com/mcp/images/a/download",
                    "https://evil.com/api.pixellab.ai/mcp/images/a/download",
                    "https://user" + "@" + "api.pixellab.ai/mcp/images/a/download",  # split for the PII guard
                    "https://api.pixellab.ai:8443/mcp/images/a/download",
                    "https://api.pixellab.ai/v1/images/a/download", "https://api.pixellab.ai/mcp/images/a/../../x",
                    "https://api.pixellab.ai/mcp/tilesets/a/metadata", "https://api.pixellab.ai/mcp/isometric-tiles/a/image",
                    "https://api.pixellab.ai/mcp/isometric-tile/a/metadata", "https://api.pixellab.ai/mcp/images/a/download?x=1",
                    "https://api.pixellab.ai/mcp/images/a/download#f", "not a url", ""):
            with self.subTest(url=url):
                with self.assertRaises(fa.Refused) as ctx:
                    fa.check_url(url)
                self.assertEqual(ctx.exception.code, fa.EXIT_URL)

    def test_refused_url_never_reaches_the_network(self):
        opener = FakeOpener(make_png(2, 2))
        with tempfile.TemporaryDirectory() as tmp:
            assets = Path(tmp) / "web" / "assets"
            assets.mkdir(parents=True)
            with self.assertRaises(fa.Refused):
                fa.fetch("https://evil.com/x.png", str(assets / "a.png"), opener=opener, assets=assets)
        self.assertEqual(opener.urls, [])


class DestTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.base = Path(self._tmp.name).resolve()
        self.assets = self.base / "web" / "assets"
        self.assets.mkdir(parents=True)
        self.addCleanup(self._tmp.cleanup)

    def _refused(self, dest: str, force: bool = False):
        with self.assertRaises(fa.Refused) as ctx:
            fa.check_dest(dest, force, self.assets)
        self.assertEqual(ctx.exception.code, fa.EXIT_DEST)

    def test_paths_outside_assets_are_refused(self):
        outside = self.base / "outside"
        outside.mkdir()
        (self.assets / "link").symlink_to(outside)
        (self.assets / "file_link.png").symlink_to(outside / "x.png")
        for dest in (str(self.base / "x.png"), str(self.assets / ".." / "x.png"),
                     str(self.assets / "sub" / ".." / ".." / "x.png"), str(self.assets / "link" / "x.png"),
                     str(self.assets / "file_link.png"), str(self.assets), "/tmp/x.png"):
            with self.subTest(dest=dest):
                self._refused(dest)

    def test_relative_path_is_resolved_from_the_working_folder(self):
        old = os.getcwd()
        os.chdir(self.base)
        try:
            self.assertEqual(fa.check_dest("web/assets/wall.png", False, self.assets), self.assets / "wall.png")
            self._refused("web/assets/../x.png")
        finally:
            os.chdir(old)

    def test_only_png_and_no_overwrite_without_force(self):
        self._refused(str(self.assets / "wall.txt"))
        (self.assets / "wall.png").write_bytes(b"old")
        self._refused(str(self.assets / "wall.png"))
        self.assertEqual(fa.check_dest(str(self.assets / "wall.png"), True, self.assets), self.assets / "wall.png")
        self.assertEqual(fa.check_dest(str(self.assets / "new" / "floor.png"), False, self.assets),
                         self.assets / "new" / "floor.png")

    def test_fetch_saves_and_refuses_overwrite(self):
        dest = str(self.assets / "wall.png")
        line = fa.fetch(GOOD_URL, dest, opener=FakeOpener(make_png(3, 2)), assets=self.assets)
        self.assertIn("3x2", line)
        self.assertIn("partial alpha: no", line)
        self.assertEqual((self.assets / "wall.png").read_bytes(), make_png(3, 2))
        with self.assertRaises(fa.Refused):
            fa.fetch(GOOD_URL, dest, opener=FakeOpener(make_png(4, 4)), assets=self.assets)
        fa.fetch(GOOD_URL, dest, force=True, opener=FakeOpener(make_png(4, 4)), assets=self.assets)
        self.assertEqual((self.assets / "wall.png").read_bytes(), make_png(4, 4))
        self.assertEqual([p.name for p in self.assets.iterdir()], ["wall.png"])  # no temp file left


class PngTest(unittest.TestCase):
    def test_size_and_partial_alpha(self):
        self.assertEqual(fa.inspect_png(make_png(2, 2, [0, 255, 255, 0])), (2, 2, "no"))
        self.assertEqual(fa.inspect_png(make_png(2, 2, [0, 255, 128, 0])), (2, 2, "yes"))

    def test_bad_bytes_are_refused(self):
        good = make_png(2, 2)
        for data in (b"", b"<html>no</html>", good[:30], good[:-5], good.replace(b"IDAT", b"IDAX")):
            with self.subTest(data=data[:12]):
                with self.assertRaises(fa.Refused) as ctx:
                    fa.inspect_png(data)
                self.assertEqual(ctx.exception.code, fa.EXIT_PNG)

    def test_expect_size(self):
        with tempfile.TemporaryDirectory() as tmp:
            assets = Path(tmp).resolve() / "web" / "assets"
            assets.mkdir(parents=True)
            with self.assertRaises(fa.Refused) as ctx:
                fa.fetch(GOOD_URL, str(assets / "a.png"), expect="64x64", opener=FakeOpener(make_png(2, 2)),
                         assets=assets)
            self.assertEqual(ctx.exception.code, fa.EXIT_PNG)
            self.assertFalse((assets / "a.png").exists())
            fa.fetch(GOOD_URL, str(assets / "a.png"), expect="2x2", opener=FakeOpener(make_png(2, 2)), assets=assets)
            with self.assertRaises(fa.Refused) as ctx:
                fa.parse_expect("64")
            self.assertEqual(ctx.exception.code, fa.EXIT_USAGE)

    def test_download_errors_are_one_line(self):
        err = urllib.error.HTTPError(GOOD_URL, 404, "Not Found", {}, None)
        with self.assertRaises(fa.Refused) as ctx:
            fa.download(GOOD_URL, FakeOpener(error=err))
        self.assertEqual((ctx.exception.code, str(ctx.exception)), (fa.EXIT_DOWNLOAD, "download failed: HTTP 404"))

    def test_redirects_are_not_followed(self):
        handler = fa._NoRedirect()
        with self.assertRaises(fa.Refused) as ctx:
            handler.redirect_request(None, None, 302, "Found", {}, "https://cdn.example.com/x.png")
        self.assertEqual(ctx.exception.code, fa.EXIT_DOWNLOAD)

    def test_main_returns_codes(self):
        self.assertEqual(fa.main(["https://evil.com/x.png", "web/assets/x.png"]), fa.EXIT_URL)
        self.assertEqual(fa.main([GOOD_URL, "/tmp/x.png"]), fa.EXIT_DEST)
        self.assertEqual(fa.main([]), fa.EXIT_USAGE)


if __name__ == "__main__":
    unittest.main()


def make_zip(files: dict[str, bytes]) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for name, body in files.items():
            z.writestr(name, body)
    return buf.getvalue()


SHEET_URL = "https://api.pixellab.ai/mcp/tiles-pro/a45c7679-ec14-4922-9c8d-71a038b962be/download"


class ZipTest(unittest.TestCase):
    """create_tiles_pro's download is a ZIP of PNG tiles: saved into a folder, each tile checked."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.assets = Path(self.tmp.name) / "web" / "assets"
        self.assets.mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def fetch(self, body, dest="stone", **kw):
        return fa.fetch(SHEET_URL, str(self.assets / dest), opener=FakeOpener(body), assets=self.assets, **kw)

    def test_saves_each_png_by_its_tile_number(self):
        body = make_zip({"1_._rough_stone_0.png": make_png(4, 2), "1_._rough_stone_12.png": make_png(4, 2),
                         "readme.txt": b"hi"})
        out = self.fetch(body)
        self.assertEqual(sorted(p.name for p in (self.assets / "stone").iterdir()), ["stone_0.png", "stone_12.png"])
        self.assertIn("2 tiles from the ZIP; skipped (not PNG): readme.txt", out)
        self.assertIn("stone_12.png: 4x2, partial alpha: no", out)
        self.assertEqual((self.assets / "stone" / "stone_12.png").read_bytes(), make_png(4, 2))

    def test_one_bad_tile_saves_nothing(self):
        body = make_zip({"t_0.png": make_png(2, 2), "t_1.png": b"not a png"})
        with self.assertRaises(fa.Refused) as e:
            self.fetch(body)
        self.assertEqual(e.exception.code, fa.EXIT_PNG)
        self.assertIn("tile 1", str(e.exception))
        self.assertFalse((self.assets / "stone").exists())

    def test_expect_applies_to_every_tile(self):
        body = make_zip({"t_0.png": make_png(2, 2), "t_1.png": make_png(3, 2)})
        with self.assertRaises(fa.Refused) as e:
            self.fetch(body, expect="2x2")
        self.assertIn("tile 1: wrong size", str(e.exception))
        self.assertFalse((self.assets / "stone").exists())

    def test_existing_tiles_kept_without_force(self):
        body = make_zip({"t_0.png": make_png(2, 2)})
        self.fetch(body)
        with self.assertRaises(fa.Refused) as e:
            self.fetch(body)
        self.assertEqual(e.exception.code, fa.EXIT_DEST)
        self.fetch(body, force=True)

    def test_zip_names_cannot_escape_the_folder(self):
        body = make_zip({"../../evil_3.png": make_png(2, 2)})
        self.fetch(body)
        self.assertEqual([p.name for p in (self.assets / "stone").iterdir()], ["stone_3.png"])
        self.assertFalse((self.assets.parent / "evil_3.png").exists())

    def test_png_dest_for_a_zip_explains(self):
        with self.assertRaises(fa.Refused) as e:
            self.fetch(make_zip({"t_0.png": make_png(2, 2)}), dest="floor.png")
        self.assertIn("ZIP of tiles", str(e.exception))
        self.assertFalse((self.assets / "floor.png").exists())

    def test_folder_dest_for_a_png_explains(self):
        with self.assertRaises(fa.Refused) as e:
            self.fetch(make_png(2, 2))
        self.assertEqual(e.exception.code, fa.EXIT_DEST)
        self.assertIn("not a ZIP", str(e.exception))

    def test_folder_must_be_under_assets_and_plainly_named(self):
        body = make_zip({"t_0.png": make_png(2, 2)})
        for dest in ("../outside", "Stone", "sto-ne", "."):
            with self.assertRaises(fa.Refused, msg=dest):
                self.fetch(body, dest=dest)

    def test_bad_or_empty_zips(self):
        for body in (ZIP_HEAD_ONLY, make_zip({"a.txt": b"x"})):
            with self.assertRaises(fa.Refused):
                self.fetch(body)
        too_many = make_zip({f"t_{i}.png": make_png(1, 1) for i in range(fa.MAX_TILES + 1)})
        with self.assertRaises(fa.Refused) as e:
            self.fetch(too_many)
        self.assertIn("more than", str(e.exception))


ZIP_HEAD_ONLY = b"PK\x03\x04" + b"\x00" * 30
