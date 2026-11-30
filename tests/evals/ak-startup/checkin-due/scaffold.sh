#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: one decision past its review date and one NEEDS EVIDENCE idea whose
# test (the canonical card) is past due.
set -euo pipefail
git init -q -b main .
mkdir -p docs/decisions docs/business/ideas
cat >docs/decisions/2026-10-01-board-pricing-tiers.md <<'MD'
# Board: add a third pricing tier

Kill criteria: fewer than 20 paid upgrades to the new tier by 2026-11-01

Review on: 2026-11-01 · open
MD
cat >docs/business/ideas/2026-10-20-team-plan.md <<'MD'
# Idea: a team plan for agencies

Verdict: NEEDS EVIDENCE

Next: landing page to 200 agency contacts · pass 10 pre-orders · fail 3 pre-orders · sample 200 · due 2026-11-10

Review on: 2026-11-10 · open
MD
