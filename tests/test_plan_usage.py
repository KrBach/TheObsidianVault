"""The plan's own usage figures (Tally's request, 1 Dec late): Claude Code streams a rate_limit_event
each turn; the brain hands it to PlanUsage, and the meter's line for Tally leads with it."""

import json
import stat
import sys
import tempfile
import unittest
from pathlib import Path

from obsidian_vault.brains import ClaudeCodeBrain
from obsidian_vault.persona import Persona
from obsidian_vault.plan_usage import PlanUsage
from obsidian_vault.usage import Meter

from tests.test_rotation import make_cfg

INFO = {"status": "allowed_warning", "rateLimitType": "seven_day", "utilization": 0.57,
        "unifiedWindows": {"five_hour": {"utilization": 0.29, "resetsAt": 10_003_600, "status": "allowed"},
                           "seven_day": {"utilization": 0.57, "resetsAt": 10_086_400, "status": "allowed"}}}

FAKE = """#!{python}
import json, sys
sys.stdin.read()
print(json.dumps({{"type": "system", "session_id": "s1"}}))
print(json.dumps({{"type": "rate_limit_event", "rate_limit_info": {info}}}))
print(json.dumps({{"type": "result", "session_id": "s1"}}))
"""


class PlanUsageTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        self.now = 10_000_000.0
        self.p = PlanUsage(self.base, lambda: self.now)

    def test_nothing_known_says_nothing(self):
        self.assertEqual(self.p.line(), "")

    def test_the_windows_are_kept_and_said(self):
        self.p.record(INFO)
        self.assertEqual(json.loads((self.base / "plan-usage.json").read_text())["five_hour"]["utilization"], 0.29)
        line = self.p.line(lambda t: "HH:MM")
        self.assertEqual(line, "Plan (Claude's own figures): 5-hour block 29% (resets HH:MM); week 57% (resets HH:MM).")

    def test_old_and_reset_readings_say_so(self):
        self.p.record(INFO)
        self.now += 4000  # past the block's reset, an hour later
        line = self.p.line(lambda t: "HH:MM")
        self.assertIn("5-hour block reset since (was 29%)", line)
        self.assertIn("as of 67 min ago", line)
        self.now += 7 * 3600
        self.assertIn("old: no turn since", self.p.line(lambda t: "x"))

    def test_odd_events_are_ignored(self):
        self.p.record({"status": "allowed"})
        self.p.record("nonsense")
        self.assertEqual(self.p.line(), "")

    def test_the_brain_hands_the_event_on_and_the_meter_leads_with_it(self):
        exe = self.base / "claude"
        import time
        soon = {**INFO, "unifiedWindows": {k: {**v, "resetsAt": time.time() + 3600} for k, v in INFO["unifiedWindows"].items()}}
        exe.write_text(FAKE.format(python=sys.executable, info=json.dumps(soon)), encoding="utf-8")
        exe.chmod(exe.stat().st_mode | stat.S_IXUSR)
        cfg = make_cfg(self.base)
        cfg.claude_path = str(exe)
        b = ClaudeCodeBrain(cfg, Persona("sys", ["soul.md"], []))
        b.on_rate_limit = PlanUsage(cfg.state_dir).record
        list(b.talk("hello"))
        line = Meter(cfg).line()
        self.assertTrue(line.startswith("Plan (Claude's own figures"), line)
        self.assertIn("5-hour block 29%", line)
        self.assertIn("Usage:", line)  # the estimate is still there, after it


if __name__ == "__main__":
    unittest.main()
