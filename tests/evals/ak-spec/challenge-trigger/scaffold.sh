#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo on feat/cart-total whose change has tasks.md and no baseline.
set -euo pipefail
git init -q -b feat/cart-total .
C=docs/changes/cart-total
mkdir -p "$C/1-requirements" "$C/5-implementation" src
cat >"$C/1-requirements/user-stories.md" <<'MD'
## US-1: See the total (P1)

- **AC-1.1**: Given two items in the cart, When the cart opens, Then the total is the sum of their prices
MD
cat >"$C/5-implementation/tasks.md" <<'MD'
# Tasks: Cart total

## Phase 3: User Story 1 — See the total (Priority: P1)

- [ ] T001 [US-1] Sum the item prices (covers AC-1.1; passes TC-1)
  - Create `src/cart.js`
  - VALIDATE: `node --test`

## Plan change log
MD
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: aligned\n' >"$C/.change.yaml"
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
