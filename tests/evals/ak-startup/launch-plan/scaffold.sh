#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a project CHANGELOG naming what shipped, and the GO idea file
# for the team plan with its success metric.
set -euo pipefail
git init -q -b main .
cat >CHANGELOG.md <<'MD'
# Changelog

## 2026-11-20

- Per-seat billing for the team plan.

## 2026-11-15

- Team plan: shared projects for up to 20 seats.
MD
mkdir -p docs/business/ideas
cat >docs/business/ideas/2026-10-20-team-plan.md <<'MD'
# Idea: a team plan for agencies

Verdict: GO

Riskiest assumption: agencies pay per seat for shared projects.

Success metric: 25 paying agency teams within 4 weeks of launch; counter-signal: solo-plan churn must not rise.
MD
