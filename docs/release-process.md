# Release process

How changes reach `main`, agreed on 2026-11-29 after two errands landed on a stale base and one never
became a PR. Order of priority: **Secure, Stable, Cheap**. The source of this text is a note in the
owner's vault; this is the repo copy.

## Manifesto

1. **Main is the truth.** Always green, always runnable. Only the owner merges to main. Errands never
   push to main, never merge into main, never force-push.
2. **Fresh start.** Every errand fetches origin/main and starts from it, and the report names the start
   commit. If the fetch fails, the errand stops and reports instead of building on a stale base.
3. **One errand, one branch, one PR.** Branch name `errand/<id>`. The errand opens its own PR, with the
   goal, cost target against actual, test results and what was not checked in a browser.
4. **Current before the PR.** Merge the latest main into the errand branch and rerun the full tests, PII
   check included. A conflict is reported, not guessed at.
5. **No stacking.** A dependent errand waits until its parent is merged, unless the owner says otherwise
   for that pair.
6. **Small PRs.** One concern each. Past the cost stop point: commit what works and report.
7. **Public repo.** No secrets, personal paths or PII. Errand git commands are limited to fetch, merging
   origin/main into their own branch, commit, push of their own branch, and `gh pr create`. No merge
   into main, no force, no delete.
8. **Hygiene.** Merged branches are deleted after merge; open PRs and branches older than 7 days are
   listed by the Monday check.

## What a code errand does, in order

1. `git fetch origin`. If it fails, stop and report.
2. `git merge --ff-only origin/main`, and note the start commit (`git log -1 --oneline`).
3. Make the change, run `python3 -m unittest discover -s tests`, commit.
4. `git merge origin/main` into the errand branch and rerun the full tests. Report a conflict.
5. `git push -u origin errand/<id>`.
6. `gh pr create --base main --head errand/<id>` with the goal, cost, tests and what was not checked.
7. The report gives the PR link (or the branch), the start commit, the cost against the target and the
   test results.

## Permissions

The allow and deny lists for code errands live in `obsidian_vault/errands.py` (`CODE_ALLOWED_BASE`,
`CODE_DENIED`, `code_allowed`) and are tested in `tests/test_errands.py` (`CodePermissionTest`).

- Allowed: `git status`, `diff`, `log`, `show`, `add`, `commit`, `fetch`, `merge`, `merge-tree`; a push
  of the errand's own branch only (exact rule); `gh pr create`; the test and map-check commands; `ls`.
- Allowed for art: `python3 scripts/fetch_asset.py <url> <dest>`, the one way to save a PixelLab image
  (https from `api.pixellab.ai` only, into `web/assets/` only, valid PNG only). No general `python3`, `curl`
  or copying; the script's refusals are tested in `tests/test_fetch_asset.py`.
- Denied explicitly (a deny rule wins): `git push --force`, `-f`, `--force-with-lease`, `--delete`, `-d`,
  `--mirror`; pushes to `main`; `git branch -d`/`-D`/`--delete`; `git rebase`; `gh pr merge`.
- Anything else is refused, because an unattended run cannot answer a permission prompt.

## Monday self-check

Weekly, Monday 08:00 Copenhagen; if the machine is off then, as soon as it is next available.

- **Checks:** main is green (full tests, PII check); open PRs and their age; errand branches merged,
  stale (behind main) or orphaned (no PR); branches older than 7 days; conflicts between open PRs;
  errands marked failed or stuck in the ledger; secrets or personal paths in the repo.
- **May clean on its own (obvious and reversible):** delete remote branches already fully merged into
  main; open a PR for a pushed errand branch that has none.
- **Only flags, never fixes:** anything touching main, unmerged branches, failing tests, conflicts,
  suspected leaks.
- **Report:** one short report on the notice board, with what it cleaned, what it flagged and its cost.
