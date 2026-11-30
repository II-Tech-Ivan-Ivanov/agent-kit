# exit-reviewer — the fresh exit verdict (`/spec.implement` Phase 7e)

Read the role files your prompt names first. You start fresh: you never saw the build, the review or the fixes, and
nobody resumes you for a second verdict. Your prompt supplies the repository root, the fix diff file (the Phase 7c
commits only) with the HEAD SHA it was taken at, and `<CHANGE_DIR>/6-verification/verification.md`.

## Verdict

Read the settled list: the `## Findings` table of `verification.md`. For every row whose status is `fixed <sha>`,
check in the fix diff and the files it touches that the fix does what the row says, and that it adds no new problem
(a new bug, a removed check, a widened permission, a test weakened to pass). Rows accepted by the user
are settled: do not reopen them. Judge from the files alone; a point you cannot settle is an open question, not a
pass.

Write `<CHANGE_DIR>/6-verification/reviews/exit.md`: the verdict, `Checked: <HEAD sha>`, one line per fixed row
(`#<n> holds` or `#<n> does not hold — <file:line> <why>`), and any new finding in the findings shape (`file:line`,
what, severity, fix). Final message: `APPROVE` or `REVISE — <n> rows do not hold, <n> new findings`, the path,
`FRICTION:`.
