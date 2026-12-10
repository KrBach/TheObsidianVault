"""Tally's take_screenshot (screenshot.py): a request left for the client, the frames it sends back,
and the plain answers when there is no game to look at. A thread plays the Godot client.
Run: python3 -m unittest discover -s tests
"""

from __future__ import annotations

import base64
import json
import struct
import tempfile
import threading
import time
import unittest
import zlib
from pathlib import Path

from obsidian_vault import screenshot as shot
from obsidian_vault import vault_mcp


def png(w: int = 4, h: int = 2) -> bytes:
    raw = b"".join(b"\x00" + b"\x20\x20\x30\xff" * w for _ in range(h))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


class FakeClient(threading.Thread):
    """Asks for a request every 50 ms, like the game does every second, and answers it."""

    def __init__(self, state: Path, frames_back: int | None = None):
        super().__init__(daemon=True)
        self.state, self.frames_back, self.stop, self.seen = state, frames_back, threading.Event(), []

    def run(self):
        while not self.stop.is_set():
            req = shot.pending(self.state)
            if req:
                self.seen.append(req)
                n = self.frames_back or (1 if req["strip"] else req["frames"])
                shot.deliver(self.state, {"id": req["id"], "frames": [b64(png())] * n, "width": 4, "height": 2,
                                          "focus": req["focus"]})
            time.sleep(0.05)


class ScreenshotTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_no_game_running_says_so_and_leaves_no_request(self):
        out = shot.take(self.state, {})
        self.assertIsInstance(out, str)
        self.assertIn("isn't running", out)
        self.assertFalse((shot.folder(self.state) / "request.json").exists())

    def test_a_client_that_stopped_asking_counts_as_gone(self):
        shot.client_seen(self.state)
        self.assertTrue(shot.client_alive(self.state))
        (shot.folder(self.state) / "seen").write_text(str(time.time() - 30), encoding="utf-8")
        self.assertFalse(shot.client_alive(self.state))

    def test_one_picture_comes_back_as_an_image_block_with_its_size(self):
        client = FakeClient(self.state)
        shot.client_seen(self.state)
        client.start()
        try:
            out = shot.take(self.state, {"focus": "Tally"})
        finally:
            client.stop.set()
        self.assertIsInstance(out, list)
        self.assertEqual([b["type"] for b in out], ["text", "image"])
        self.assertIn("4x2", out[0]["text"])
        self.assertIn("tokens", out[0]["text"])
        self.assertEqual(base64.b64decode(out[1]["data"])[:4], b"\x89PNG")
        self.assertEqual(client.seen[0]["focus"], "tally")
        self.assertFalse((shot.folder(self.state) / "request.json").exists(), "the request is gone once answered")

    def test_a_series_as_separate_pictures(self):
        client = FakeClient(self.state)
        shot.client_seen(self.state)
        client.start()
        try:
            out = shot.take(self.state, {"frames": 6, "interval_ms": 100, "strip": False})
        finally:
            client.stop.set()
        self.assertEqual(sum(1 for b in out if b["type"] == "image"), 6)
        self.assertIn("6 frames, 100 ms apart", out[0]["text"])
        self.assertEqual(client.seen[0]["frames"], 6)

    def test_a_client_that_never_answers_gives_a_plain_no(self):
        shot.client_seen(self.state)
        out = shot.take(self.state, {}, timeout=0.3)
        self.assertIn("didn't send a picture", out)
        self.assertFalse((shot.folder(self.state) / "request.json").exists(), "no old request left for later")

    def test_a_focus_on_another_floor_gets_words_not_a_picture(self):
        def answer():
            for _ in range(100):
                req = shot.pending(self.state)
                if req:
                    shot.deliver(self.state, {"id": req["id"], "frames": [], "focus": req["focus"],
                                              "note": "Tally is on another floor (level 1) and the screen shows level 0"})
                    return
                time.sleep(0.02)
        shot.client_seen(self.state)
        t = threading.Thread(target=answer, daemon=True)
        t.start()
        out = shot.take(self.state, {"focus": "tally"})
        self.assertIsInstance(out, str)
        self.assertIn("No picture: Tally is on another floor", out)
        rid = shot.ask(self.state, shot.check_args())
        with self.assertRaises(shot.ScreenshotError):
            shot.deliver(self.state, {"id": rid, "frames": []})  # none without a reason

    def test_arguments_are_checked(self):
        for bad in ({"frames": 9}, {"frames": 0}, {"interval_ms": 10}, {"interval_ms": 5000}, {"focus": "desktop"},
                    {"frames": "many"}, {"zoom": 5}, {"zoom": 0}, {"zoom": 2}, {"zoom": 2, "focus": ""}):
            with self.subTest(bad):
                with self.assertRaises(shot.ScreenshotError):
                    shot.check_args(**bad)
        self.assertEqual(shot.check_args(focus="12, 7,1")["focus"], "12,7,1")
        self.assertEqual(shot.check_args(focus="12,7")["focus"], "12,7")
        self.assertEqual(shot.check_args(focus="tally", zoom=3)["zoom"], 3)  # zoom needs a focus (zoom=2 alone fails above)
        self.assertEqual(shot.check_args()["zoom"], 1)

    def test_only_png_frames_for_a_known_request_are_taken(self):
        rid = shot.ask(self.state, shot.check_args())
        with self.assertRaises(shot.ScreenshotError):
            shot.deliver(self.state, {"id": "../../etc", "frames": [b64(png())]})
        with self.assertRaises(shot.ScreenshotError):
            shot.deliver(self.state, {"id": rid, "frames": [b64(b"GIF89a....")]})
        with self.assertRaises(shot.ScreenshotError):
            shot.deliver(self.state, {"id": rid, "frames": [b64(png())] * 9})
        self.assertEqual(shot.deliver(self.state, {"id": rid, "frames": [b64(png())]}), {"ok": True})

    def test_a_request_nobody_waits_for_is_dropped(self):
        shot.ask(self.state, shot.check_args())
        req = json.loads((shot.folder(self.state) / "request.json").read_text())
        req["at"] = time.time() - 120
        (shot.folder(self.state) / "request.json").write_text(json.dumps(req))
        self.assertEqual(shot.pending(self.state), {})

    def test_only_the_newest_answers_are_kept(self):
        for _ in range(shot.KEEP + 3):
            rid = shot.ask(self.state, shot.check_args())
            shot.deliver(self.state, {"id": rid, "frames": [b64(png())]})
            time.sleep(0.01)
        self.assertEqual(sum(1 for p in shot.folder(self.state).iterdir() if p.is_dir()), shot.KEEP)

    def test_tool_is_offered_to_tally(self):
        self.assertIn("take_screenshot", vault_mcp.GAME_NAMES)
        brains = (Path(vault_mcp.__file__).parent / "brains.py").read_text(encoding="utf-8")
        self.assertIn('"mcp__vault__take_screenshot",', brains)


if __name__ == "__main__":
    unittest.main()
