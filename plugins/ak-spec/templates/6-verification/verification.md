# Verification: [FEATURE NAME]

**Change**: `docs/changes/<slug>/` · **Baseline**: [sha from `.change.yaml`]

_Written by the implementation command's lead. Reviewers' own reports live in `6-verification/reviews/`, committed
with this file; every verdict that counts is copied here as one line. A verdict counts only while its `Checked:` SHA
equals HEAD (a commit that changes only the change folder does not move it); otherwise it is re-run before merge or
delivery._

## Gate runs

- [step] · [full | changed] · [passed | failed: <gate names>] · Checked: [sha] · log: [path from the worktree root of the whole output, under `6-verification/logs/` (not committed)]

## Findings

_One row per finding after duplicates are merged (the higher severity is kept, never lowered). Severity: low,
medium, high, critical. Label: fix (fixed now), contest (the fixer disagrees and cites a readable `file:line`),
escalate (goes to the user). Status: open, fixed `<sha>`,
accepted by the user `<date>`. A contest or an escalation reaches the user in the `clarify-first` batch._

| # | From | Where (`file:line`) | Finding | Severity | Label | Status |
|---|---|---|---|---|---|---|
| 1 | [seat] | [path:line] | [one line] | [severity] | [label] | [status] |

Count: [n] raised, [n] merged as duplicates, [n] fixed, [n] accepted, [n] open.

## Exit

- Exit reviewer (fresh): [APPROVE | REVISE] · Checked: [sha]
- Security: [no open finding | n open] · Checked: [sha]
- Acceptance (`spec.verify`, evidence per AC and EC in `reviews/spec-verify.md`): [PASS | GAPS: <ids>] · Checked: [sha]
