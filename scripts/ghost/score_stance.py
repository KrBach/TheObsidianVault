#!/usr/bin/env python3
"""Scores the stances an eval run saved (eval_parser.gd --out) against godot/content/ghost/stance-labels.json.

Only the labelled axes count (the level 4 set), so runs at bigger levels compare on the same ground.
  python3 scripts/ghost/score_stance.py run.json [run2.json ...]
Per run: axis recall (labelled scores found with the right sign), precision (scores given that are
labelled), moral lines with no stance at all, and neutral lines given a stance.
"""
import json, sys
from pathlib import Path

L = json.loads((Path(__file__).resolve().parents[2] / "godot/content/ghost/stance-labels.json").read_text())
axes, labels = L["axes"], L["labels"]
for path in sys.argv[1:]:
    st = json.loads(Path(path).read_text()).get("stances", {})
    tp = fp = fn = wrong_sign = 0
    moral_empty = neutral_marked = moral = neutral = 0
    for text, want in labels.items():
        got = {a: int(v) for a, v in st.get(text, {}).items() if a in axes and v}
        if want:
            moral += 1
            moral_empty += not got
        else:
            neutral += 1
            neutral_marked += bool(got)
        for a, v in want.items():
            if got.get(a) == v:
                tp += 1
            else:
                fn += 1
                wrong_sign += got.get(a) == -v
        fp += sum(1 for a, v in got.items() if want.get(a) != v)
    rec = tp / max(tp + fn, 1); prec = tp / max(tp + fp, 1)
    print(f"{Path(path).name}: recall {tp}/{tp+fn} ({rec:.0%}), precision {prec:.0%} ({fp} extra), wrong sign {wrong_sign}; "
          f"moral lines with no stance {moral_empty}/{moral}; neutral lines given one {neutral_marked}/{neutral}")
