#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: an aligned change whose tasks.md was written by a run that stopped before
# Phase 4 step 1 (no baseline: in .change.yaml).
set -euo pipefail
git init -q -b feat/cart-total .
c=docs/changes/cart-total
mkdir -p $c/1-requirements $c/4-alignment $c/5-implementation $c/6-verification src
cat >$c/.change.yaml <<'YAML'
schema: baux-pipeline
description: "Cart shows the order total"
branch: feat/cart-total
status: aligned
YAML
cat >$c/1-requirements/user-stories.md <<'MD'
## US-1: See the total (P1)

> As a shopper, I want to see the cart total, so that I know what I pay.

- **AC-1.1**: Given two items in the cart, When the cart opens, Then the total is the sum of their prices
MD
cat >$c/4-alignment/alignment.md <<'MD'
# Alignment: cart-total

**Status**: aligned
MD
cat >$c/6-verification/test-cases.md <<'MD'
### TC-1: Total of two items
- **Type**: happy-path
- **Acceptance Criteria Covered**: AC-1.1
MD
cat >$c/5-implementation/tasks.md <<'MD'
# Tasks: Cart total

## Progress

## Phase 3: User Story 1

- [ ] T001 [US-1] Sum the item prices in the cart total (covers AC-1.1; passes TC-1)
  - Modify src/cart.js
  - VALIDATE: npm test -- cart

## Plan change log
MD
printf 'export const total = (items) => 0;\n' >src/cart.js
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
