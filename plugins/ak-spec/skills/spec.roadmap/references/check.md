# check [--links] [<scope>]

Read-only. `<scope>` is a phase, `<phase>/<epic>`, `EP-n`, a change slug or a `docs/…` folder; none
means everything.

1. Run `ak-roadmap check [<scope>]` (full: structure, GAPs and open work; the gate `ak-archive` uses),
   or `ak-roadmap check --links [<scope>]` when the request says `--links` (structure only; the CI gate).
2. Show the findings as printed, grouped by kind, then one suggested action per kind:
   - `dup`, `unknown`, `orphan`: a broken or missing link; propose the line fix (edit protocol);
   - `gap`: an AC or EC without a test case; `/spec.specify <change folder>` adds it;
   - `open`: unfinished work; finish it, or `/spec.roadmap move <phase>`.
3. Fix nothing without the user's yes. Exit 0 with no finding: say it is clean.
