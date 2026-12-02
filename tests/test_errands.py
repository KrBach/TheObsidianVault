"""Tests for errands (queued in the ledger, run by a separate Claude Code session) and the notice board.

A fake `claude` script stands in for Claude Code, so nothing real runs.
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
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from obsidian_vault.board import Board, BoardError  # noqa: E402
from obsidian_vault.config import Config  # noqa: E402
from obsidian_vault.errands import BROWSER_MISSING, CHROME_SERVER, COST_TOOLS, PIXELLAB_SERVER, SAFARI_SERVER, Errands  # noqa: E402
from obsidian_vault.ledger import Ledger, LedgerError  # noqa: E402

FAKE_CLAUDE = """#!/usr/bin/env python3
import json, os, sys, time
if "--help" in sys.argv:
    print(os.environ.get("FAKE_HELP", "Usage: claude [options]"))
    sys.exit(0)
prompt = sys.stdin.read()
with open(os.environ["FAKE_ARGS"], "w") as f:
    json.dump({"argv": sys.argv[1:], "cwd": os.getcwd(), "prompt": prompt, "path": os.environ.get("PATH", "")}, f)
if os.environ.get("FAKE_SLEEP"):
    time.sleep(float(os.environ["FAKE_SLEEP"]))
if os.environ.get("FAKE_BUDGET"):
    print(json.dumps({"is_error": True, "subtype": "error_max_budget_usd", "result": "",
                      "total_cost_usd": 3.1, "num_turns": 9}))
    sys.exit(1)
if os.environ.get("FAKE_FAIL"):
    print(json.dumps({"is_error": True, "result": "it broke"}))
    sys.exit(1)
print(json.dumps({"result": "Did the thing. **Checked** it.", "total_cost_usd": 0.12, "num_turns": 3}))
"""

BRIEF = "Read games/chess.md and report which opening it names, and nothing else."


class _Vault(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.vault = base / "vault"
        (self.vault / "games").mkdir(parents=True)
        (self.vault / "Claude outputs" / "sub").mkdir(parents=True)
        (self.vault / "soul.md").write_text("# Soul\n", encoding="utf-8")
        (self.vault / "bootstrap.md").write_text("# Bootstrap\n", encoding="utf-8")
        (self.vault / "games" / "chess.md").write_text("# Chess\n", encoding="utf-8")
        (self.vault / "Claude outputs" / "review.md").write_text("# Review\n", encoding="utf-8")
        (self.vault / "Claude outputs" / "sub" / "dash.html").write_text("<p>hi</p>", encoding="utf-8")
        (self.vault / "Claude outputs" / "secret.py").write_text("x = 1\n", encoding="utf-8")
        self.claude = base / "claude"
        self.claude.write_text(FAKE_CLAUDE, encoding="utf-8")
        self.claude.chmod(0o755)
        self.args = base / "args.json"
        os.environ["FAKE_ARGS"] = str(self.args)
        os.environ.pop("FAKE_FAIL", None)
        self.base = base

    def tearDown(self):
        for k in ("FAKE_FAIL", "FAKE_SLEEP", "FAKE_BUDGET", "FAKE_HELP"):
            os.environ.pop(k, None)
        self.tmp.cleanup()

    def cfg(self, **kw) -> Config:
        kw.setdefault("writes_mode", "review")
        return Config(core_dir=self.vault, state_dir=self.base / "state", claude_path=str(self.claude),
                      writes_folders=["games"], **kw)

    def wait(self, errands: Errands, eid: str) -> dict:
        for _ in range(100):
            rec = errands.get(eid)
            if rec and rec["status"] != "running":
                return rec
            time.sleep(0.05)
        self.fail("errand did not finish")



class ErrandTest(_Vault):
    def test_a_left_over_run_file_is_not_an_errand(self):
        # a run cut off by the game stopping leaves <id>.mcp.json behind; the board listed it and crashed (KeyError: 'id')
        cfg = self.cfg()
        errands = Errands(cfg)
        errands.dir.mkdir(parents=True)
        (errands.dir / "d81685fefd.mcp.json").write_text('{"mcpServers": {}}', encoding="utf-8")
        (errands.dir / "abc123.json").write_text('{"id": "abc123", "kind": "research", "title": "t"}', encoding="utf-8")
        (errands.dir / "broken.json").write_text('[1, 2]', encoding="utf-8")
        self.assertEqual([r["id"] for r in errands.all()], ["abc123"])
        reports = [i["id"] for i in Board(cfg).listing(errands.all()) if i["kind"] == "report"]
        self.assertEqual(reports, ["abc123"])

    def test_errand_waits_for_approval_then_runs_and_reports_once(self):
        cfg = self.cfg()
        errands = Errands(cfg)
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("research", "Chess opening", BRIEF)
        self.assertEqual(r.status, "queued")
        self.assertFalse(self.args.exists())  # nothing ran yet
        [op] = led.pending()
        self.assertIn(BRIEF, op["diff"])
        self.assertIn("Errand started", led.approve(r.id))
        rec = self.wait(errands, r.id)
        self.assertEqual(rec["status"], "done")
        self.assertEqual(rec["cost_usd"], 0.12)
        ran = json.loads(self.args.read_text())
        self.assertEqual(Path(ran["cwd"]).resolve(), self.vault.resolve())
        self.assertIn(BRIEF, ran["prompt"])
        argv = ran["argv"]
        self.assertEqual(argv[argv.index("--tools") + 1], "Read,Glob,Grep,WebSearch,WebFetch")
        self.assertIn("--strict-mcp-config", argv)
        self.assertIn("# Errand", argv[argv.index("--append-system-prompt") + 1])
        self.assertEqual(led.pending(), [])
        [told] = errands.unreported()
        self.assertIn("Did the thing", errands.summary(told))
        self.assertEqual(errands.unreported(), [])

    def test_mcp_side_cannot_start_errands(self):
        led = Ledger(self.cfg())  # the MCP server's ledger has no runner
        r = led.propose_errand("research", "x", BRIEF)
        with self.assertRaises(LedgerError):
            led.approve(r.id)
        self.assertEqual(len(led.pending()), 1)

    def test_bad_errands_are_refused(self):
        led = Ledger(self.cfg())
        with self.assertRaises(LedgerError):
            led.propose_errand("anything", "x", BRIEF)
        with self.assertRaises(LedgerError):
            led.propose_errand("research", "x", "too short")
        with self.assertRaises(LedgerError):
            Ledger(self.cfg(writes_mode="off")).propose_errand("research", "x", BRIEF)
        cfg = self.cfg()
        cfg.errands = False
        with self.assertRaises(LedgerError):
            Ledger(cfg).propose_errand("research", "x", BRIEF)

    def test_failed_errand_is_reported_as_failed(self):
        os.environ["FAKE_FAIL"] = "1"
        cfg = self.cfg()
        errands = Errands(cfg)
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("research", "x", BRIEF)
        led.approve(r.id)
        rec = self.wait(errands, r.id)
        self.assertEqual(rec["status"], "failed")
        self.assertIn("it broke", rec["result"])

    def test_errands_cut_off_by_a_restart_are_closed_so_approvals_work_again(self):
        cfg = self.cfg()
        errands = Errands(cfg)
        for eid in ("dead1", "dead2"):  # what a restart leaves behind: "running", with no thread left
            errands._save({"id": eid, "kind": "code", "title": eid, "status": "running", "approved": 1.0})
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("research", "x", BRIEF)
        with self.assertRaises(LedgerError):  # two "running" fill the default max_running
            led.approve(r.id)
        self.assertEqual(sorted(errands.close_interrupted()), ["dead1", "dead2"])
        self.assertEqual(errands.get("dead1")["status"], "failed")
        self.assertIn("restarted", errands.get("dead1")["result"])
        led.approve(r.id)  # now it starts
        self.wait(errands, r.id)

    def test_session_blocks_credit_tools_unless_a_limit_was_approved(self):
        errands = Errands(self.cfg())
        rec = {"id": "a1", "kind": "session", "title": "t", "brief": BRIEF, "spend_usd": 0}
        cmd = errands.command(rec)
        self.assertNotIn("--strict-mcp-config", cmd)  # his own connectors and skills
        self.assertIn("mcp__Spriteforge__generate", cmd[cmd.index("--disallowedTools") + 1])
        self.assertIn("mcp__recraft__generate_image", COST_TOOLS)
        self.assertIn("blocked", cmd[cmd.index("--append-system-prompt") + 1])
        cmd = errands.command({**rec, "spend_usd": 2.5})
        self.assertNotIn("--disallowedTools", cmd)
        self.assertIn("$2.50", cmd[cmd.index("--append-system-prompt") + 1])

    def test_session_blocks_pixellab_unless_a_limit_was_approved(self):
        errands = Errands(self.cfg())
        rec = {"id": "p1", "kind": "session", "title": "t", "brief": BRIEF, "spend_usd": 0}
        cmd = errands.command(rec)
        self.assertIn(PIXELLAB_SERVER, cmd[cmd.index("--disallowedTools") + 1].split(","))
        self.assertNotIn("--disallowedTools", errands.command({**rec, "spend_usd": 1.0}))

    def _code_errands(self, servers):
        errands = Errands(self.cfg())
        errands.claude_json = self.base / "claude.json"
        errands.claude_json.write_text(json.dumps({"mcpServers": servers}), encoding="utf-8")
        return errands

    PIXELLAB_CFG = {"type": "http", "url": "https://pixellab.example/mcp", "headers": {"Authorization": "Bearer k"}}
    CODE_REC = {"id": "c1", "kind": "code", "title": "t", "brief": BRIEF, "branch": "errand/c1", "spend_usd": 0}

    def test_code_errand_without_a_spend_gets_pixellab_lookups_only(self):
        errands = self._code_errands({"pixellab": self.PIXELLAB_CFG, "mcp-safari": {"command": "x"}})
        cmd = errands.command(dict(self.CODE_REC))
        self.assertIn("--strict-mcp-config", cmd)
        path = Path(cmd[cmd.index("--mcp-config") + 1])
        self.assertEqual(json.loads(path.read_text(encoding="utf-8")), {"mcpServers": {"pixellab": self.PIXELLAB_CFG}})
        allowed = self._allowed(cmd)
        self.assertNotIn(PIXELLAB_SERVER, allowed)  # not the whole server
        self.assertIn("mcp__pixellab__get_tiles_pro", allowed)
        self.assertIn("mcp__pixellab__get_balance", allowed)
        for paid in ("create_tiles_pro", "create_isometric_tile", "create_character", "animate_character",
                     "edit_image", "inpaint_image", "image_to_pixelart", "create_music"):
            self.assertNotIn(f"mcp__pixellab__{paid}", allowed)
        self.assertTrue(all(t.startswith("mcp__pixellab__get_") or t.startswith("mcp__pixellab__list_")
                            or t.rsplit("__", 1)[1] in ("search_help", "search_knowledge", "wait_for_jobs")
                            for t in allowed if t.startswith("mcp__pixellab")))
        prompt = cmd[cmd.index("--append-system-prompt") + 1]
        self.assertIn("look-up tools", prompt)
        self.assertIn("docs/pixellab.md", prompt)

    def test_code_errand_without_pixellab_set_up_gets_no_mcp_server(self):
        errands = self._code_errands({"mcp-safari": {"command": "x"}})
        cmd = errands.command(dict(self.CODE_REC))
        self.assertIn("--strict-mcp-config", cmd)
        self.assertNotIn("--mcp-config", cmd)
        self.assertFalse(any(t.startswith("mcp__") for t in self._allowed(cmd)))

    def test_session_errand_with_a_spend_allows_pixellab(self):
        errands = Errands(self.cfg())
        rec = {"id": "s9", "kind": "session", "title": "t", "brief": BRIEF, "spend_usd": 2.0}
        self.assertIn(PIXELLAB_SERVER, self._allowed(errands.command(rec)))
        self.assertNotIn(PIXELLAB_SERVER, self._allowed(errands.command({**rec, "spend_usd": 0})))

    def test_code_errand_with_a_spend_gets_pixellab_only(self):
        errands = self._code_errands({"pixellab": self.PIXELLAB_CFG, "mcp-safari": {"command": "x"}})
        cmd = errands.command({**self.CODE_REC, "spend_usd": 1.5})
        self.assertIn("--strict-mcp-config", cmd)  # still nothing from OWNER's other servers
        path = Path(cmd[cmd.index("--mcp-config") + 1])
        self.assertEqual(json.loads(path.read_text(encoding="utf-8")), {"mcpServers": {"pixellab": self.PIXELLAB_CFG}})
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)  # it can hold the API key
        self.assertIn(PIXELLAB_SERVER, self._allowed(cmd))
        self.assertNotIn(SAFARI_SERVER, self._allowed(cmd))
        prompt = cmd[cmd.index("--append-system-prompt") + 1]
        self.assertIn("mcp__pixellab__", prompt)
        self.assertIn("docs/pixellab.md", prompt)
        self.assertIn("$1.50", prompt)

    def test_code_errand_with_a_spend_but_no_pixellab_says_so(self):
        errands = self._code_errands({"mcp-safari": {"command": "x"}})
        cmd = errands.command({**self.CODE_REC, "spend_usd": 1.5})
        self.assertNotIn("--mcp-config", cmd)
        self.assertNotIn(PIXELLAB_SERVER, self._allowed(cmd))
        self.assertIn("no PixelLab server", cmd[cmd.index("--append-system-prompt") + 1])

    @staticmethod
    def _allowed(cmd):
        return cmd[cmd.index("--allowedTools") + 1].split(",")

    def test_session_errand_gets_safari_by_default(self):
        rec = {"id": "b1", "kind": "session", "title": "t", "brief": BRIEF, "spend_usd": 0}
        cfg = self.cfg()
        self.assertEqual(cfg.errand_browser, "safari")
        cmd = Errands(cfg).command(rec)
        self.assertNotIn("--chrome", cmd)  # Safari comes through its MCP server, not --chrome
        self.assertIn(SAFARI_SERVER, self._allowed(cmd))
        self.assertNotIn(CHROME_SERVER, self._allowed(cmd))
        self.assertNotIn(SAFARI_SERVER, cmd[cmd.index("--disallowedTools") + 1])
        prompt = cmd[cmd.index("--append-system-prompt") + 1]
        self.assertIn("mcp__mcp-safari", prompt)
        self.assertIn("built-in browser", prompt)
        self.assertIn(BROWSER_MISSING, prompt)
        self.assertIn("Website access", prompt)  # an ungranted site is a blocker, not something to get around
        self.assertIn("Krooster", prompt)
        self.assertIn("disconnected", prompt)  # retry the bridge once before giving up
        # Left out of a hand-written session_tools, the browser is still allowed; Chrome's tools are not.
        cfg.errand_session_tools = ["Read", "Skill", "mcp__claude-in-chrome__navigate"]
        allowed = self._allowed(Errands(cfg).command(rec))
        self.assertIn(SAFARI_SERVER, allowed)
        self.assertNotIn("mcp__claude-in-chrome__navigate", allowed)

    def test_session_errand_gets_chrome_when_asked(self):
        rec = {"id": "b2", "kind": "session", "title": "t", "brief": BRIEF, "spend_usd": 0}
        cfg = self.cfg()
        cfg.errand_browser = "chrome"
        cfg.errand_session_tools = ["Read", "Skill", SAFARI_SERVER]
        cmd = Errands(cfg).command(rec)
        self.assertIn("--chrome", cmd)  # print mode only connects to Claude in Chrome when asked
        self.assertIn(CHROME_SERVER, self._allowed(cmd))
        self.assertNotIn(SAFARI_SERVER, self._allowed(cmd))
        prompt = cmd[cmd.index("--append-system-prompt") + 1]
        self.assertIn("Claude in Chrome", prompt)
        self.assertIn(BROWSER_MISSING, prompt)
        self.assertNotIn("mcp__mcp-safari", prompt)

    def test_session_errand_with_the_browser_off(self):
        rec = {"id": "b3", "kind": "session", "title": "t", "brief": BRIEF, "spend_usd": 0}
        cfg = self.cfg()
        cfg.errand_browser = "off"
        errands = Errands(cfg)
        errands._app_running = lambda app: self.fail("no browser to check for")
        self.assertEqual(errands.browser_problem(), "")
        cmd = errands.command(rec)
        self.assertNotIn("--chrome", cmd)
        self.assertNotIn(SAFARI_SERVER, self._allowed(cmd))
        self.assertNotIn(CHROME_SERVER, self._allowed(cmd))
        self.assertIn("no browser", cmd[cmd.index("--append-system-prompt") + 1])
        # Research errands never get a browser.
        research = Errands(self.cfg()).command({**rec, "kind": "research"})
        self.assertNotIn("--chrome", research)
        self.assertNotIn(SAFARI_SERVER, research[research.index("--allowedTools") + 1])

    def test_session_errand_fails_fast_when_safari_is_closed(self):
        cfg = self.cfg()
        errands = Errands(cfg)
        asked = []
        errands._app_running = lambda app: asked.append(app) or False
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("session", "Data check", BRIEF)
        with self.assertRaises(LedgerError) as cm:
            led.approve(r.id)
        self.assertEqual(asked, ["Safari"])
        self.assertIn("Safari is not open", str(cm.exception))
        self.assertIn("MCPSafari", str(cm.exception))
        self.assertFalse(self.args.exists())  # nothing ran
        self.assertEqual(len(led.pending()), 1)  # still there to approve once Safari is open
        errands._app_running = lambda app: True
        led.approve(r.id)
        rec = self.wait(errands, r.id)
        self.assertEqual(rec["status"], "done")
        self.assertNotIn("--chrome", json.loads(self.args.read_text())["argv"])

    def test_session_errand_fails_fast_when_chrome_is_closed(self):
        cfg = self.cfg()
        cfg.errand_browser = "chrome"
        errands = Errands(cfg)
        asked = []
        errands._app_running = lambda app: asked.append(app) or False
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("session", "Data check", BRIEF)
        with self.assertRaises(LedgerError) as cm:
            led.approve(r.id)
        self.assertEqual(asked, ["Google Chrome"])
        self.assertIn("Claude in Chrome extension", str(cm.exception))
        self.assertFalse(self.args.exists())
        self.assertEqual(len(led.pending()), 1)

    def test_session_errand_that_finds_no_browser_is_failed(self):
        self.claude.write_text(FAKE_CLAUDE.replace("Did the thing.", "BROWSER MISSING: no Safari tools."),
                               encoding="utf-8")
        cfg = self.cfg()
        errands = Errands(cfg)
        errands._app_running = lambda app: True
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("session", "Data check", BRIEF)
        led.approve(r.id)
        rec = self.wait(errands, r.id)
        self.assertEqual(rec["status"], "failed")
        self.assertTrue(rec["browser_missing"])

    def test_browser_setting_is_read_from_config(self):
        from obsidian_vault.config import load_config
        for text, want in (("", "safari"), ('browser = "Chrome"', "chrome"), ('browser = "off"', "off"),
                           ('browser = "firefox"', "off")):
            path = self.base / "c.toml"
            path.write_text(f"[errands]\n{text}\n", encoding="utf-8")
            with self.subTest(text=text):
                self.assertEqual(load_config(path).errand_browser, want)
        example = load_config(ROOT / "config.example.toml")
        self.assertEqual(example.errand_browser, "safari")
        self.assertEqual(Errands(example).browser_app(), "Safari")
        self.assertIn(SAFARI_SERVER, example.errand_session_tools)

    def test_code_errand_works_in_its_own_worktree_and_branch(self):
        repo = self.base / "repo"
        repo.mkdir()
        git = lambda *a: subprocess.run(["git", "-C", str(repo), *a], check=True, capture_output=True)
        git("init", "-q", "-b", "main")
        git("config", "user.email", "t@example.com")
        git("config", "user.name", "T")
        (repo / "README.md").write_text("hi\n")
        git("add", ".")
        git("commit", "-qm", "init")
        cfg = self.cfg()
        cfg.errand_repo, cfg.errand_worktrees = repo, self.base / "worktrees"
        errands = Errands(cfg)
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("code", "Tweak", BRIEF)
        self.assertIn(f"errand/{r.id}", led.approve(r.id))
        rec = self.wait(errands, r.id)
        ran = json.loads(self.args.read_text())
        self.assertEqual(Path(ran["cwd"]).resolve(), (self.base / "worktrees" / r.id).resolve())
        allowed = ran["argv"][ran["argv"].index("--allowedTools") + 1]
        self.assertIn(f"Bash(git push -u origin errand/{r.id})", allowed)
        self.assertNotIn("Bash(git push:*)", allowed)
        self.assertIn("Bash(git fetch:*)", allowed)
        self.assertIn("Bash(gh pr create:*)", allowed)
        self.assertIn("Bash(gh pr merge:*)", ran["argv"][ran["argv"].index("--disallowedTools") + 1])
        self.assertEqual(rec["commits"], [])
        self.assertEqual(subprocess.run(["git", "-C", str(repo), "branch", "--show-current"],
                                        capture_output=True, text=True).stdout.strip(), "main")


def _rule_matches(rule: str, command: str) -> bool:
    """A small model of Claude Code's Bash rules: `Bash(x:*)` matches x and x followed by arguments,
    `Bash(x)` matches x exactly."""
    if not (rule.startswith("Bash(") and rule.endswith(")")):
        return False
    body = rule[5:-1]
    if body.endswith(":*"):
        prefix = body[:-2]
        return command == prefix or command.startswith(prefix + " ")
    return command == body


def _permitted(command: str, branch: str) -> bool:
    from obsidian_vault.errands import CODE_DENIED, code_allowed
    if any(_rule_matches(r, command) for r in CODE_DENIED):
        return False  # a deny rule wins
    return any(_rule_matches(r, command) for r in code_allowed(branch))


class CodePermissionTest(unittest.TestCase):
    """The release process (docs/release-process.md): what a code errand may and may not run."""
    BRANCH = "errand/abc123"

    def test_release_steps_are_allowed(self):
        for command in ("git fetch", "git fetch origin", "git merge --ff-only origin/main", "git merge origin/main",
                        "git merge-tree --write-tree HEAD origin/main", f"git push -u origin {self.BRANCH}",
                        f"git push origin {self.BRANCH}",
                        f"gh pr create --base main --head {self.BRANCH} --title T --body B",
                        "git status", "git commit -m x", "python3 -m unittest discover -s tests"):
            with self.subTest(command=command):
                self.assertTrue(_permitted(command, self.BRANCH))

    def test_dangerous_commands_stay_denied(self):
        for command in ("git push origin main", "git push -u origin main", "git push origin HEAD:main",
                        "git push", "git push origin", "git push -u origin errand/other",
                        f"git push --force origin {self.BRANCH}", f"git push -f origin {self.BRANCH}",
                        f"git push -u origin {self.BRANCH} --force", f"git push --force-with-lease origin {self.BRANCH}",
                        f"git push --delete origin {self.BRANCH}", f"git push origin :{self.BRANCH}",
                        f"git branch -d {self.BRANCH}", f"git branch -D {self.BRANCH}", "git rebase origin/main",
                        "gh pr merge 12", "gh pr merge --squash 12", "gh api repos/x/y/merges"):
            with self.subTest(command=command):
                self.assertFalse(_permitted(command, self.BRANCH))

    def test_denied_rules_are_passed_to_claude(self):
        from obsidian_vault.errands import CODE_DENIED
        for rule in ("Bash(git push --force:*)", "Bash(git push origin main:*)", "Bash(git branch -D:*)",
                     "Bash(gh pr merge:*)"):
            self.assertIn(rule, CODE_DENIED)
        self.assertNotIn("Bash(git merge:*)", CODE_DENIED)  # merging origin/main in is part of the process

    def test_prompt_points_to_the_release_process(self):
        from obsidian_vault.errands import KIND_RULES
        rules = KIND_RULES["code"]
        for words in ("docs/release-process.md", "git fetch origin", "gh pr create", "start commit"):
            self.assertIn(words, rules)
        self.assertTrue((ROOT / "docs" / "release-process.md").is_file())

    def test_fetch_asset_is_allowed_and_nothing_broader(self):
        from obsidian_vault.errands import CODE_ALLOWED_BASE
        self.assertIn("Bash(python3 scripts/fetch_asset.py:*)", CODE_ALLOWED_BASE)
        url = "https://api.pixellab.ai/mcp/images/abc/download"
        self.assertTrue(_permitted(f"python3 scripts/fetch_asset.py {url} art/assets/wall.png", self.BRANCH))
        self.assertTrue(_permitted(f"python3 scripts/fetch_asset.py {url} art/assets/wall.png --expect 64x64",
                                   self.BRANCH))
        for command in ("python3", "python3 -c print(1)", "python3 scripts/other.py", f"curl -o x.png {url}",
                        "python3 scripts/fetch_asset.pyx", "python3 ./scripts/fetch_asset.py",
                        "cp /tmp/x.png art/assets/x.png", f"wget {url}"):
            with self.subTest(command=command):
                self.assertFalse(_permitted(command, self.BRANCH))
        self.assertEqual([r for r in CODE_ALLOWED_BASE if r.startswith("Bash(python3")],
                         ["Bash(python3 -m unittest:*)", "Bash(python3 -m obsidian_vault.check_map:*)",
                          "Bash(python3 scripts/fetch_asset.py:*)", "Bash(python3 scripts/godot_check.py:*)"])

    def test_godot_check_is_allowed_and_not_godot_itself(self):
        self.assertTrue(_permitted("python3 scripts/godot_check.py", self.BRANCH))
        self.assertTrue(_permitted("python3 scripts/godot_check.py --update --only scenarios", self.BRANCH))
        for command in ("godot --path godot", "godot --headless -s x.gd", "/opt/homebrew/bin/godot",
                        "python3 scripts/godot_check.pyx", "python3 ./scripts/godot_check.py"):
            with self.subTest(command=command):
                self.assertFalse(_permitted(command, self.BRANCH))

    def test_gh_is_allowed_by_name_only(self):
        # The rule matches plain `gh`, which is why the run's PATH must hold gh's folder (GhPathTest).
        self.assertTrue(_permitted(f"gh pr create --base main --head {self.BRANCH}", self.BRANCH))
        self.assertFalse(_permitted(f"/somewhere/bin/gh pr create --base main --head {self.BRANCH}", self.BRANCH))


class GhPathTest(_Vault):
    """Errand runs get gh's folder on PATH, resolved at run time, so `gh pr create` is found."""

    def _gh(self) -> Path:
        folder = self.base / "ghbin"
        folder.mkdir()
        gh = folder / "gh"
        gh.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        gh.chmod(0o755)
        return gh

    def test_gh_folder_is_put_first_on_path_once(self):
        from obsidian_vault.config import errand_env
        gh = self._gh()
        env = errand_env(str(gh), base={"PATH": "/usr/bin:/bin"})
        self.assertEqual(env["PATH"].split(os.pathsep), [str(gh.parent), "/usr/bin", "/bin"])
        again = errand_env(str(gh), base=env)
        self.assertEqual(again["PATH"], env["PATH"])  # already there: not added twice
        self.assertEqual(errand_env("", base={"PATH": "/usr/bin"})["PATH"], "/usr/bin")  # no gh: unchanged

    def test_find_gh_uses_the_configured_path_then_the_path(self):
        from obsidian_vault.config import find_gh
        gh = self._gh()
        self.assertEqual(find_gh(str(gh)), str(gh))
        self.assertEqual(find_gh(str(self.base / "missing" / "gh")), "")
        old = os.environ.get("PATH", "")
        os.environ["PATH"] = os.pathsep.join([str(gh.parent), old])
        try:
            self.assertEqual(Path(find_gh()).resolve(), gh.resolve())
        finally:
            os.environ["PATH"] = old

    def test_errand_run_gets_gh_on_its_path(self):
        gh = self._gh()
        cfg = self.cfg()
        cfg.errand_gh_path = str(gh)
        errands = Errands(cfg)
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("research", "x", BRIEF)
        led.approve(r.id)
        self.wait(errands, r.id)
        ran = json.loads(self.args.read_text())
        self.assertEqual(ran["path"].split(os.pathsep)[0], str(gh.parent))


class CeilingTest(_Vault):
    """The spend stop: a ceiling per errand (stop_usd, else the default), enforced by the game."""

    def setUp(self):
        super().setUp()
        from obsidian_vault import errands as mod
        self.mod = mod
        self.old_watch = mod.WATCH_SECONDS
        mod._FLAGS.pop(str(self.claude), None)

    def tearDown(self):
        self.mod.WATCH_SECONDS = self.old_watch
        self.mod._FLAGS.pop(str(self.claude), None)
        super().tearDown()

    def test_ceiling_comes_from_the_errand_else_the_default(self):
        from obsidian_vault.errands import ceiling_for, over_ceiling
        self.assertEqual(ceiling_for({"stop_usd": 2.5}, 5.0), 2.5)
        self.assertEqual(ceiling_for({}, 5.0), 5.0)
        self.assertEqual(ceiling_for({"stop_usd": 0}, 5.0), 5.0)
        self.assertEqual(ceiling_for({"stop_usd": "junk"}, 5.0), 5.0)
        self.assertEqual(ceiling_for({}, 0), 0)
        self.assertTrue(over_ceiling(2.5, 2.5))
        self.assertFalse(over_ceiling(2.49, 2.5))
        self.assertFalse(over_ceiling(None, 2.5))  # nothing logged yet
        self.assertFalse(over_ceiling(99.0, 0))  # no ceiling

    def test_ledger_entry_shows_the_ceiling(self):
        cfg = self.cfg()
        led = Ledger(cfg)
        led.propose_errand("code", "own", BRIEF, stop_usd=2.5)
        led.propose_errand("code", "default", BRIEF)
        diffs = {op["title"]: op["diff"] for op in led.pending()}
        self.assertIn("Stops at $2.50 (its own ceiling)", diffs["own"])
        self.assertIn("Stops at $5.00 (the default ceiling)", diffs["default"])
        with self.assertRaises(LedgerError):
            led.propose_errand("code", "x", BRIEF, stop_usd="lots")

    def test_budget_flag_is_used_when_the_cli_lists_it(self):
        os.environ["FAKE_HELP"] = "  --max-budget-usd <amount>  Maximum dollar amount\n  --session-id <uuid>"
        rec = {"id": "c1", "kind": "research", "title": "t", "brief": BRIEF, "spend_usd": 0, "stop_usd": 2.5}
        cmd = Errands(self.cfg()).command(rec)
        self.assertEqual(cmd[cmd.index("--max-budget-usd") + 1], "2.50")
        self.assertNotIn("--session-id", cmd)
        self.assertEqual(rec["ceiling_by"], "flag")
        self.assertIn("$2.50", cmd[cmd.index("--append-system-prompt") + 1])

    def test_watcher_is_used_without_the_flag(self):
        os.environ["FAKE_HELP"] = "  --session-id <uuid>"
        rec = {"id": "c2", "kind": "research", "title": "t", "brief": BRIEF, "spend_usd": 0}
        cmd = Errands(self.cfg()).command(rec)
        self.assertNotIn("--max-budget-usd", cmd)
        self.assertEqual(cmd[cmd.index("--session-id") + 1], rec["session"])
        self.assertEqual(rec["ceiling_by"], "watch")

    def test_no_ceiling_without_either_flag_or_when_switched_off(self):
        rec = {"id": "c3", "kind": "research", "title": "t", "brief": BRIEF, "spend_usd": 0}
        cmd = Errands(self.cfg()).command(rec)
        self.assertEqual(rec["ceiling_by"], "none")
        self.assertNotIn("--max-budget-usd", cmd)
        os.environ["FAKE_HELP"] = "--max-budget-usd"
        self.mod._FLAGS.clear()
        cfg = self.cfg()
        cfg.errand_stop_usd = 0
        cmd = Errands(cfg).command(dict(rec))
        self.assertNotIn("--max-budget-usd", cmd)

    def test_watcher_stops_the_run_at_the_ceiling(self):
        os.environ["FAKE_HELP"] = "--session-id"
        os.environ["FAKE_SLEEP"] = "20"
        self.mod.WATCH_SECONDS = 0.05
        cfg = self.cfg()
        errands = Errands(cfg)
        errands.spent = lambda rec: 3.0  # what the logs would say
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("research", "long", BRIEF, stop_usd=2.5)
        started = time.monotonic()
        led.approve(r.id)
        rec = self.wait(errands, r.id)
        self.assertLess(time.monotonic() - started, 10)  # it did not sleep the full 20 seconds
        self.assertEqual(rec["status"], "failed")
        self.assertTrue(rec["stopped_at_ceiling"])
        self.assertTrue(rec["result"].startswith(self.mod.STOPPED))
        self.assertIn("$2.50 ceiling", rec["result"])
        self.assertIn("about $3.00 spent", rec["result"])
        self.assertIn("Ceiling: $2.50 (stopped there).", errands.summary(rec))

    def test_watcher_leaves_a_run_under_the_ceiling_alone(self):
        os.environ["FAKE_HELP"] = "--session-id"
        os.environ["FAKE_SLEEP"] = "0.3"
        self.mod.WATCH_SECONDS = 0.05
        cfg = self.cfg()
        errands = Errands(cfg)
        errands.spent = lambda rec: 1.0
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("research", "short", BRIEF, stop_usd=2.5)
        led.approve(r.id)
        rec = self.wait(errands, r.id)
        self.assertEqual(rec["status"], "done")
        self.assertFalse(rec.get("stopped_at_ceiling"))
        self.assertIn("Did the thing", rec["result"])

    def test_cli_budget_stop_is_reported_as_stopped(self):
        os.environ["FAKE_HELP"] = "--max-budget-usd"
        os.environ["FAKE_BUDGET"] = "1"
        cfg = self.cfg()
        errands = Errands(cfg)
        led = Ledger(cfg, on_errand=errands.start)
        r = led.propose_errand("research", "x", BRIEF, stop_usd=3.0)
        led.approve(r.id)
        rec = self.wait(errands, r.id)
        self.assertEqual(rec["status"], "failed")
        self.assertTrue(rec["result"].startswith(self.mod.STOPPED))
        self.assertIn("$3.00 ceiling", rec["result"])


class BoardTest(_Vault):
    def test_files_are_listed_and_served_only_from_board_folders(self):
        cfg = self.cfg()
        board = Board(cfg)
        files = {f["where"]: f for f in board.files()}
        self.assertEqual(set(files), {"Claude outputs/review.md", "Claude outputs/sub/dash.html"})
        body, ctype = board.open_file(files["Claude outputs/sub/dash.html"]["id"])
        self.assertEqual(body, b"<p>hi</p>")
        self.assertTrue(ctype.startswith("text/html"))
        with self.assertRaises(BoardError):
            board.open_file("f../../soul.md")

    def test_pins(self):
        board = Board(self.cfg())
        board.pin("Weekly dashboard", "https://claude.ai/artifact/abc", "v92")
        board.pin("Weekly dashboard v2", "https://claude.ai/artifact/abc")  # same url: replaced, not doubled
        self.assertEqual([p["title"] for p in board.pins()], ["Weekly dashboard v2"])
        with self.assertRaises(BoardError):
            board.pin("x", "javascript:alert(1)")
        board.unpin("https://claude.ai/artifact/abc")
        self.assertEqual(board.pins(), [])
        kinds = {i["kind"] for i in board.listing([{"id": "e1", "kind": "research", "title": "t", "status": "done"}])}
        self.assertEqual(kinds, {"report", "note", "page"})


if __name__ == "__main__":
    unittest.main()
