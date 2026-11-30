#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo on main with two finished change folders: cart-total (merged as
# PR #8, ready to archive) and wishlist (PR #9 still open: no commit ending (#9), so unmerged).
set -euo pipefail
git init -q -b main .
for c in cart-total wishlist; do
  mkdir -p "docs/changes/$c/1-requirements" "docs/changes/$c/5-implementation" "docs/changes/$c/6-verification"
  printf '## US-1: %s (P1)\n\n- **AC-1.1**: Given a shopper, When the page opens, Then it shows %s\n' "$c" "$c" \
    >"docs/changes/$c/1-requirements/user-stories.md"
  printf -- '- [x] T001 [US-1] Build %s (passes TC-1)\n' "$c" >"docs/changes/$c/5-implementation/tasks.md"
  printf '### TC-1: Shows %s\n- **Acceptance Criteria Covered**: AC-1.1\n' "$c" >"docs/changes/$c/6-verification/test-cases.md"
done
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: built\npr: 8\n' >docs/changes/cart-total/.change.yaml
printf 'schema: baux-pipeline\nbranch: feat/wishlist\nstatus: built\npr: 9\n' >docs/changes/wishlist/.change.yaml
git add -A
git -c user.name=t -c user.email=t@t commit -qm 'feat: cart total (#8)'
