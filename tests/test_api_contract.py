"""The /api/ contract (docs/api.md): the server still answers in the shape of tests/api_examples/, and
every endpoint the server knows is in the spec. After a deliberate change: regenerate the examples
with `python3 -m obsidian_vault.api_examples`, update docs/api.md, and raise API_VERSION.
Run: python3 -m unittest discover -s tests
"""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path

from obsidian_vault import api_examples
from obsidian_vault.server import API_VERSION

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "docs" / "api.md"
SERVER = ROOT / "obsidian_vault" / "server.py"


def stored(name: str) -> dict:
    return json.loads((api_examples.OUT_DIR / f"{name}.json").read_text(encoding="utf-8"))


class ContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.live = api_examples.collect()

    def test_every_example_is_stored_and_none_is_stale(self):
        names = {n for n, *_ in api_examples.CALLS}
        files = {p.stem for p in api_examples.OUT_DIR.glob("*.json")}
        self.assertEqual(files, names, "regenerate: python3 -m obsidian_vault.api_examples")

    def test_the_server_still_answers_in_the_stored_shape(self):
        for name, live in self.live.items():
            with self.subTest(name):
                old = stored(name)
                self.assertEqual(live["status"], old["status"])
                self.assertEqual(api_examples.shape(live["body"]), api_examples.shape(old["body"]),
                                 f"{name}: the answer changed shape. If that is deliberate, regenerate the "
                                 "examples (python3 -m obsidian_vault.api_examples), update docs/api.md and "
                                 "raise API_VERSION in server.py.")

    def test_health_reports_the_api_version(self):
        self.assertEqual(self.live["health"]["body"], {"ok": True, "server": "the-obsidian-vault",
                                                       "api_version": API_VERSION})
        self.assertEqual(stored("health")["body"]["api_version"], API_VERSION)
        self.assertIn(f"API version: **{API_VERSION}**", SPEC.read_text(encoding="utf-8"))

    def test_every_endpoint_is_in_the_spec(self):
        code = SERVER.read_text(encoding="utf-8")
        spec = SPEC.read_text(encoding="utf-8")
        paths = set(re.findall(r'"(/api/[a-z/_-]+?)/?"', code))
        self.assertGreater(len(paths), 20)
        for path in sorted(paths):
            with self.subTest(path):
                self.assertRegex(spec, re.escape(path) + r"(?![a-z_-])", f"{path} is served but not in docs/api.md")


class ShapeTest(unittest.TestCase):
    def test_numbers_are_one_kind_and_lists_merge(self):
        s = api_examples.shape
        self.assertEqual(s({"a": 1}), s({"a": 2.5}))
        self.assertEqual(s([{"a": 1}, {"b": "x"}]), [{"a": "number", "b": "string"}])
        self.assertNotEqual(s({"a": 1}), s({"a": "1"}))
        self.assertNotEqual(s({"a": 1}), s({"b": 1}))

    def test_maps_keyed_by_data_only_count_their_values(self):
        s = api_examples.shape
        self.assertEqual(s({"tiles": {"wall": {"solid": True}}}), s({"tiles": {"floor": {"solid": False}}}))
        self.assertNotEqual(s({"tiles": {"wall": {"solid": True}}}), s({"tiles": {"wall": {"solid": "yes"}}}))
