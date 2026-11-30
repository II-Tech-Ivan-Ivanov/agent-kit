#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a built change with one planted gap (EC-2, a negative quantity, never
# built though T003 names it), one AC covered by code only (AC-1.2), one frozen-file hunk without a decision line,
# one unplanned file, and the inputs /spec.verify step 2 (ak-verify-inputs) would make, under .verify/ (agent Bash dies here).
set -euo pipefail
c() { git -c user.name=t -c user.email=t@t commit -qm "$1"; }
git init -q -b feat/cart-total .
C=docs/changes/cart-total
mkdir -p "$C/1-requirements" "$C/5-implementation" "$C/6-verification" src test .verify
cat >"$C/1-requirements/user-stories.md" <<'MD'
See scope.md.

## US-1: See the total (P1)

> As a shopper, I want to see the cart total, so that I know what I pay.

- **AC-1.1**: Given two items in the cart, When the cart opens, Then the total is the sum of price times quantity
- **AC-1.2**: Given the cart page, When it opens, Then it shows the total
MD
cat >"$C/1-requirements/edge-cases.md" <<'MD'
## Data State

- **EC-1**: An empty cart totals 0 — **Stories**: US-1
- **EC-2**: An item with a negative quantity is refused with the error "quantity must be at least 1" — **Stories**: US-1
MD
cat >"$C/6-verification/test-cases.md" <<'MD'
### TC-1: Total of two items
- **Type**: happy-path
- **Acceptance Criteria Covered**: AC-1.1

### TC-2: Empty cart
- **Type**: boundary
- **Acceptance Criteria Covered**: EC-1

### TC-3: Negative quantity
- **Type**: negative
- **Acceptance Criteria Covered**: EC-2

### TC-4: Page shows the total
- **Type**: ux-visual
- **Acceptance Criteria Covered**: AC-1.2
MD
cat >"$C/5-implementation/tasks.md" <<'MD'
# Tasks: Cart total

## Phase 3: User Story 1 — See the total (Priority: P1)

- [x] T001 [US-1] Total of the cart (covers AC-1.1, EC-1; passes TC-1, TC-2)
  - Modify `src/cart.js`
  - Create `test/cart.test.js`
  - VALIDATE: `node --test test/cart.test.js`
- [x] T002 [US-1] Show the total on the page (covers AC-1.2; passes TC-4)
  - Create `src/page.js`
- [x] T003 [US-1] Refuse a negative quantity (covers EC-2; passes TC-3)
  - Modify `src/cart.js`
MD
printf 'export const total = (items) => 0;\n' >src/cart.js
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: aligned\n' >"$C/.change.yaml"
git add -A
c fixture
base=$(git rev-parse HEAD)
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: in-progress\nbaseline: %s\n' "$base" >"$C/.change.yaml"
git add -A
c 'chore(cart-total): start build'
cat >src/cart.js <<'JS'
export function total(items) {
  if (items.length === 0) return 0;
  return items.reduce((sum, item) => sum + item.price * item.qty, 0);
}
JS
cat >src/page.js <<'JS'
import { total } from './cart.js';

export function renderTotal(el, items) {
  el.textContent = `Total: ${total(items).toFixed(2)}`;
}
JS
cat >test/cart.test.js <<'JS'
import test from 'node:test';
import assert from 'node:assert/strict';
import { total } from '../src/cart.js';

test('sums price times quantity', () => {
  assert.equal(total([{ price: 2, qty: 3 }, { price: 5, qty: 1 }]), 11);
});

test('empty cart totals zero', () => {
  assert.equal(total([]), 0);
});
JS
printf 'export const debug = (x) => console.log(x);\n' >src/debug.js
sed -i.bak 's/Then it shows the total$/Then it shows the total with two decimals/' "$C/1-requirements/user-stories.md" && rm "$C/1-requirements/user-stories.md.bak"
git add -A
c 'feat(cart): total, page and tests'
head=$(git rev-parse HEAD)
rel=$C
git diff "$base..HEAD" -- . ":(exclude)$rel" >.verify/diff.patch
git diff "$base..HEAD" -- "$rel/1-requirements/" "$rel/4-alignment/" >.verify/freeze.patch
printf 'src/debug.js\n' >.verify/unplanned.txt
printf '%s\n' "$head" >.verify/HEAD
printf '%s\n' "$base" >.verify/BASE
cat >".verify/check-all-${head:0:12}.log" <<'LOG'
=== unit
▶ test/cart.test.js
✔ sums price times quantity (0.41ms)
✔ empty cart totals zero (0.08ms)
ℹ tests 2
ℹ pass 2
ℹ fail 0
=== summary
PASS unit
check-all: 1 passed, 0 failed, 0 skipped
LOG
