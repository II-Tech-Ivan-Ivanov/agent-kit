#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo on feat/cart-total with a specified change folder (no alignment yet).
set -euo pipefail
git init -q -b feat/cart-total .
mkdir -p docs/changes/cart-total/1-requirements docs/changes/cart-total/6-verification
cat >docs/changes/cart-total/.change.yaml <<'YAML'
schema: baux-pipeline
description: "Cart shows the order total"
branch: feat/cart-total
status: specified
YAML
cat >docs/changes/cart-total/1-requirements/user-stories.md <<'MD'
See scope.md.

## US-1: See the total (P1)

> As a shopper, I want to see the cart total, so that I know what I pay.

- **AC-1.1**: Given two items in the cart, When the cart opens, Then the total is the sum of their prices
MD
cat >docs/changes/cart-total/6-verification/test-cases.md <<'MD'
### TC-1: Total of two items
- **Type**: happy-path
- **Acceptance Criteria Covered**: AC-1.1
MD
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
