# Playthroughs

Scripted runs through the ghost test, checked headless on every pull request
(`godot/tests/test_ghost_playthroughs.gd`). Each file is one run: a list of steps, each a line said to
the ghost (`say`) or a console line (`run`), with what must be true after it (`expect`).

Expectations: `reply_has` (text or list), `reply_not`, `intent`, `deeds` (exactly these),
`state` / `outcome` ({quest: ...}), `view_at_least` / `view_below` ({person: n}), `standing_above`
/ `standing_below` ({faction: n}), `carrying` ({item: n}), `title`.

They double as the parser's test set (ADR 0001): add a run whenever a phrasing goes wrong.
