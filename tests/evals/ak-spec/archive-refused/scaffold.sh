#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo on plan/archive-cart-total with one merged change folder whose
# task T002 was never built, so ak-archive refuses it.
set -euo pipefail
git init -q -b plan/archive-cart-total .
mkdir -p docs/changes/cart-total/1-requirements docs/changes/cart-total/5-implementation \
  docs/changes/cart-total/6-verification
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: built\npr: 12\n' >docs/changes/cart-total/.change.yaml
cat >docs/changes/cart-total/1-requirements/user-stories.md <<'MD'
## US-1: See the total (P1)

> As a shopper, I want to see the cart total, so that I know what I pay.

- **AC-1.1**: Given two items in the cart, When the cart opens, Then the total is the sum of their prices
MD
cat >docs/changes/cart-total/5-implementation/tasks.md <<'MD'
- [x] T001 [US-1] Sum the item prices (passes TC-1)
- [ ] T002 [US-1] Show the total in the cart header
MD
cat >docs/changes/cart-total/6-verification/test-cases.md <<'MD'
### TC-1: Sums the prices
- **Acceptance Criteria Covered**: AC-1.1
MD
git add -A
git -c user.name=t -c user.email=t@t commit -qm 'feat(cart): total (#12)'
