"""The server's client mode (`python3 -m obsidian_vault --client`), as the Godot client starts it: one
handshake line on stdout, the session token on every request, one server per state folder, and a
clean stop when the client's end of stdin closes.
Run: python3 -m unittest discover -s tests
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class ClientModeTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        vault = base / "vault"
        vault.mkdir()
        (vault / "soul.md").write_text("# Soul\n", encoding="utf-8")
        (vault / "bootstrap.md").write_text("# Bootstrap\n", encoding="utf-8")
        config = base / "config.toml"
        config.write_text("", encoding="utf-8")
        self.state = base / "state"
        self.env = {**os.environ, "VAULT_CONFIG": str(config), "VAULT_STATE_DIR": str(self.state),
                    "TALLY_CORE_DIR": str(vault), "TALLY_BRAIN": "claude-code", "CLAUDE_PATH": "",
                    "VAULT_PORT": "8765"}
        self.procs = []

    def tearDown(self):
        for p in self.procs:
            if p.poll() is None:
                p.kill()
                p.wait(10)
            for f in (p.stdin, p.stdout, p.stderr):
                if f:
                    f.close()
        self.tmp.cleanup()

    def start(self):
        p = subprocess.Popen([sys.executable, "-m", "obsidian_vault", "--client"], cwd=ROOT, env=self.env,
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.procs.append(p)
        return p, json.loads(p.stdout.readline())

    def get(self, port, path, token=None):
        req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", headers={"X-Vault-Token": token} if token else {})
        try:
            with urllib.request.urlopen(req, timeout=10) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            with e:
                return e.code, json.loads(e.read() or b"{}")

    def test_handshake_then_token_on_every_request(self):
        p, hello = self.start()
        self.assertTrue(hello["ok"], hello)
        self.assertEqual(set(hello), {"ok", "port", "token", "api_version"})
        self.assertNotEqual(hello["port"], 8765)  # a free port of its own, not the browser game's
        self.assertGreater(len(hello["token"]), 30)
        port, token = hello["port"], hello["token"]
        self.assertEqual(self.get(port, "/api/health", token)[1]["api_version"], hello["api_version"])
        self.assertEqual(self.get(port, "/api/health")[0], 401)
        self.assertEqual(self.get(port, "/api/health", "wrong")[0], 401)
        status, world = self.get(port, "/api/world", token)  # the token makes the client the owner
        self.assertEqual(status, 200)
        self.assertEqual(world["role"], "owner")
        self.assertEqual(self.get(port, "/index.html")[0], 401)  # static files too
        self.assertEqual(p.stdout.read(0), "")
        self.assertTrue((self.state / "server.log").exists())

    def test_it_stops_when_stdin_closes(self):
        p, hello = self.start()
        self.assertTrue(hello["ok"])
        p.stdin.close()
        self.assertEqual(p.wait(20), 0)

    def post(self, port, path, token):
        req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", data=b"{}", method="POST",
                                     headers={"X-Vault-Token": token, "Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.loads(r.read())

    def fake_running(self, status="running"):
        """An errand record as a running errand leaves it (written after the server started, which
        closes records left "running" by a restart)."""
        d = self.state / "errands"
        d.mkdir(parents=True, exist_ok=True)
        (d / "e1.json").write_text(json.dumps({"id": "e1", "kind": "code", "title": "Tiny errand",
                                               "status": status, "approved": 1}), encoding="utf-8")

    def test_quit_when_done_waits_for_the_running_errand_then_stops(self):
        p, hello = self.start()
        port, token = hello["port"], hello["token"]
        self.fake_running()
        self.assertEqual([e["id"] for e in self.get(port, "/api/errands", token)[1]["errands"]
                          if e["status"] == "running"], ["e1"])
        answer = self.post(port, "/api/quit_when_done", token)
        self.assertEqual(answer["running"], [{"id": "e1", "title": "Tiny errand"}])
        p.stdin.close()  # the client window closes
        time.sleep(1.5)
        self.assertIsNone(p.poll(), "the server must stay while the errand runs")
        self.assertEqual(self.get(port, "/api/health", token)[0], 200)
        self.fake_running("failed")  # it ends (a failure or the ceiling: the same for the server)
        self.assertEqual(p.wait(20), 0)
        self.assertFalse((self.state / "client.json").exists())

    def test_a_reopened_client_attaches_to_the_finishing_server(self):
        first, hello = self.start()
        port, token = hello["port"], hello["token"]
        self.fake_running()
        self.post(port, "/api/quit_when_done", token)
        first.stdin.close()
        time.sleep(1)
        second, again = self.start()  # no second server: a relay with the first one's port and token
        self.assertTrue(again["ok"], again)
        self.assertEqual((again["port"], again["token"]), (port, token))
        self.fake_running("done")
        time.sleep(7)  # longer than the drain's poll: the attached server must not stop
        self.assertIsNone(first.poll())
        second.stdin.close()  # the reopened client quits (no Quit when done this time): both stop
        self.assertEqual(second.wait(20), 0)
        self.assertEqual(first.wait(20), 0)

    def test_one_server_per_state_folder(self):
        first, hello = self.start()
        self.assertTrue(hello["ok"])
        (self.state / "client.json").unlink()  # nothing to attach to: refused, as before
        second, refused = self.start()
        self.assertFalse(refused["ok"])
        self.assertIn("already running", refused["error"])
        self.assertEqual(second.wait(20), 1)
        first.stdin.close()
        first.wait(20)
        third, again = self.start()  # the lock went with the first process
        self.assertTrue(again["ok"])


if __name__ == "__main__":
    unittest.main()
