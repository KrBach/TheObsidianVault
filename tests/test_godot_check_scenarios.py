"""scripts/godot_check.py's scenario stage: one shared launch, then a launch of its own only for a few
misses (each Godot launch takes the screen's focus). Godot is faked: no window opens.
Run: python3 -m unittest discover -s tests
"""

from __future__ import annotations

import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
import godot_check as g  # noqa: E402


def png(path: Path, shade: int) -> None:
    """A 2x2 grey picture."""
    raw = b"".join(b"\x00" + bytes([shade, shade, shade, 255]) * 2 for _ in range(2))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 2, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


class ScenarioLaunchesTest(unittest.TestCase):
    NAMES = ["a", "b", "c", "d", "e"]

    def check(self, drawn: dict[str, int]) -> tuple[bool, list[str], list[list[str]]]:
        """Run the stage with Godot faked: every picture is drawn in shade `drawn[name]` (known-good: 100)."""
        launches: list[list[str]] = []
        with tempfile.TemporaryDirectory() as tmp:
            out, good = Path(tmp) / "out", Path(tmp) / "good"
            good.mkdir()
            for n in self.NAMES:
                png(good / f"{n}.png", 100)

            def fake_run(cmd, env=None, timeout=g.TIMEOUT):
                launches.append(cmd)
                if "--scenarios" in cmd:
                    for n in cmd[cmd.index("--scenarios") + 1].split(","):
                        png(out / f"{n}.png", drawn[n])
                else:  # alone: drawn right this time
                    png(Path(cmd[cmd.index("--shot") + 1]), 100)
                return 0, ""

            with mock.patch.object(g, "SCENARIOS", self.NAMES), mock.patch.object(g, "OUT", out), \
                    mock.patch.object(g, "KNOWN_GOOD", good), mock.patch.object(g, "ROOT", Path(tmp)), \
                    mock.patch.object(g, "run", fake_run):
                ok, lines = g.scenarios("godot", update=False)
        return ok, lines, launches

    def test_all_match_in_one_launch(self) -> None:
        ok, _, launches = self.check({n: 100 for n in self.NAMES})
        self.assertTrue(ok)
        self.assertEqual(len(launches), 1)

    def test_a_few_misses_are_retaken_on_their_own(self) -> None:
        ok, lines, launches = self.check({**{n: 100 for n in self.NAMES}, "b": 50})
        self.assertTrue(ok, lines)  # the launch of its own drew it right: that is the one judged
        self.assertEqual(len(launches), 2)
        self.assertIn("--scenario", launches[1])

    def test_many_differing_is_a_look_change_and_not_retaken(self) -> None:
        ok, lines, launches = self.check({n: 50 for n in self.NAMES})
        self.assertFalse(ok)
        self.assertEqual(len(launches), 1, "no window per picture")
        self.assertTrue(any("not retaken one by one" in l for l in lines), lines)
        self.assertEqual(sum(1 for l in lines if ": differs" in l), 5)


if __name__ == "__main__":
    unittest.main()
