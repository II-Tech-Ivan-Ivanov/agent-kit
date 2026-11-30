#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo on feat/cart-total whose change is built (baseline set).
set -euo pipefail
git init -q -b feat/cart-total .
mkdir -p docs/changes/cart-total/1-requirements src
cat >docs/changes/cart-total/1-requirements/user-stories.md <<'MD'
See scope.md.

## US-1: See the total (P1)

> As a shopper, I want to see the cart total, so that I know what I pay.

- **AC-1.1**: Given two items in the cart, When the cart opens, Then the total is the sum of their prices
MD
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: aligned\n' >docs/changes/cart-total/.change.yaml
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
base=$(git rev-parse HEAD)
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: in-progress\nbaseline: %s\n' "$base" \
  >docs/changes/cart-total/.change.yaml
printf 'export const total = (items) => items.reduce((s, i) => s + i.price, 0);\n' >src/cart.js
git add -A
git -c user.name=t -c user.email=t@t commit -qm 'feat(cart): total'
