"""The plan's own usage figures, as Claude Code reports them (Tally's request, 1 Dec late).

Each Claude Code turn streams a `rate_limit_event` whose `rate_limit_info.unifiedWindows` gives the
plan's utilisation of the 5-hour block and of the week, with when each resets. The brain hands the
latest one here; it is kept in <state_dir>/plan-usage.json, so the meter (and Tally's queue_status
tool, in its own process) can show the real figure next to the API-price estimate. Only these numbers
are kept: no prompts, no content.
"""

from __future__ import annotations

import json
import time
from pathlib import Path

from .atomic import write_text

WINDOWS = {"five_hour": "5-hour block", "seven_day": "week"}
STALE_SECONDS = 6 * 3600  # older than a block: say so rather than pass it off as current


class PlanUsage:
    def __init__(self, state_dir: Path, clock_fn=time.time):
        self.file = Path(state_dir) / "plan-usage.json"
        self.clock = clock_fn

    def record(self, info: dict) -> None:
        """Keep the windows of a rate_limit_event's rate_limit_info. Never raises."""
        try:
            wins = info.get("unifiedWindows") if isinstance(info, dict) else None
            out = {}
            for key in WINDOWS:
                w = (wins or {}).get(key)
                if isinstance(w, dict) and isinstance(w.get("utilization"), (int, float)):
                    out[key] = {"utilization": float(w["utilization"]), "resets_at": float(w.get("resetsAt") or 0),
                                "status": str(w.get("status") or "")}
            if not out and isinstance(info, dict) and info.get("rateLimitType") in WINDOWS \
                    and isinstance(info.get("utilization"), (int, float)):
                out[info["rateLimitType"]] = {"utilization": float(info["utilization"]),
                                              "resets_at": float(info.get("resetsAt") or 0), "status": str(info.get("status") or "")}
            if not out:
                return
            self.file.parent.mkdir(parents=True, exist_ok=True)
            write_text(self.file, json.dumps({"seen": self.clock(), **out}) + "\n")
        except (OSError, TypeError, ValueError):
            pass

    def reading(self) -> dict | None:
        try:
            data = json.loads(self.file.read_text(encoding="utf-8"))
            return data if isinstance(data, dict) else None
        except (OSError, ValueError):
            return None

    def line(self, clock_text=None) -> str:
        """'Plan (Claude's own figures): 5-hour block 29% (resets 23:00); week 57% (resets Mon 12:00).', or ''."""
        r = self.reading()
        if not r:
            return ""
        now = self.clock()
        fmt = clock_text or (lambda t: time.strftime("%H:%M", time.localtime(t)))
        parts = []
        for key, name in WINDOWS.items():
            w = r.get(key)
            if not isinstance(w, dict):
                continue
            if w.get("resets_at") and w["resets_at"] <= now:
                parts.append(f"{name} reset since (was {round(100 * w['utilization'])}%)")
            else:
                parts.append(f"{name} {round(100 * w['utilization'])}%"
                             + (f" (resets {fmt(w['resets_at'])})" if w.get("resets_at") else ""))
        if not parts:
            return ""
        age = now - float(r.get("seen") or 0)
        when = "" if age < 600 else f", as of {round(age / 60)} min ago" if age < STALE_SECONDS else ", old: no turn since"
        return f"Plan (Claude's own figures{when}): " + "; ".join(parts) + "."
