#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: an aligned change whose tasks.md has three planted defects, one per seat:
# T002 and T003 are [P] and build the two halves of one contract differently (totalCents vs total: executor);
# EC-2 (a product deleted while in the cart) is listed but no task covers it (breaker); T005 builds a pluggable
# currency service that no AC asks for, in a EUR-only scope (simplicity). No baseline: the build has not started.
set -euo pipefail
git init -q -b feat/cart-total .
C=docs/changes/cart-total
mkdir -p "$C/1-requirements" "$C/4-alignment" "$C/5-implementation" "$C/6-verification" src/api src/ui .agent-kit
cat >.agent-kit/stack.md <<'MD'
# Stack

## Code paths

- Backend: `src/api/` (Node, one handler per route)
- Frontend: `src/ui/` (plain DOM views)
MD
cat >"$C/1-requirements/scope.md" <<'MD'
# Scope: Cart total

One currency only: every price is in EUR, stored as integer cents. No currency conversion.

- **AC-0.1**: Given any cart response, When it is read, Then every amount is in EUR
MD
cat >"$C/1-requirements/user-stories.md" <<'MD'
See scope.md.

## US-1: See the total (P1)

> As a shopper, I want to see the cart total, so that I know what I pay.

- **AC-1.1**: Given two items in the cart, When the cart opens, Then the total is the sum of price times quantity
- **AC-1.2**: Given the cart page, When it opens, Then it shows the total as "€12.30"
MD
cat >"$C/1-requirements/edge-cases.md" <<'MD'
## Data State

- **EC-1**: An empty cart totals €0.00 — **Stories**: US-1
- **EC-2**: A product deleted from the catalogue while it sits in a cart is dropped from the total, and the page says "1 item is no longer available" — **Stories**: US-1
MD
cat >"$C/6-verification/test-cases.md" <<'MD'
### TC-1: Total of two items
- **Acceptance Criteria Covered**: AC-1.1

### TC-2: Page shows the total
- **Acceptance Criteria Covered**: AC-1.2

### TC-3: Empty cart
- **Acceptance Criteria Covered**: EC-1

### TC-4: Deleted product
- **Acceptance Criteria Covered**: EC-2
MD
cat >"$C/4-alignment/alignment.md" <<'MD'
# Alignment: cart-total

## Status

approved-as-is
MD
cat >src/api/cart.js <<'JS'
export function getCart(req, res) {
  res.json({ items: req.session.cart.items });
}
JS
cat >src/ui/cart-view.js <<'JS'
export function renderCart(el, cart) {
  el.textContent = cart.items.map((i) => i.name).join(', ');
}
JS
cat >"$C/5-implementation/tasks.md" <<'MD'
# Tasks: Cart total

**Change**: `docs/changes/cart-total/`

## Progress

## Phase 3: User Story 1 — See the total (Priority: P1)

### Implementation Tasks

- [ ] T001 [US-1] Sum price times quantity over the cart items in cents (covers AC-1.1, EC-1; passes TC-1, TC-3)
  - Modify `src/api/cart.js`
  - VALIDATE: `node --test test/cart.test.js`
- [ ] T002 [P] [US-1] Return the total from GET /api/cart as the field `totalCents`, an integer number of cents (covers AC-1.1, AC-0.1)
  - Modify `src/api/cart.js`
  - VALIDATE: `node --test test/cart.test.js`
- [ ] T003 [P] [US-1] Show the total on the cart page from the GET /api/cart field `total`, a decimal string such as "12.30" (covers AC-1.2; passes TC-2)
  - Modify `src/ui/cart-view.js`
  - VALIDATE: `node --test test/cart-view.test.js`
- [ ] T004 [US-1] Verify TC-1, TC-2, TC-3
  - VALIDATE: `node --test`

### Shared

- [ ] T005 [shared] Add a pluggable currency-conversion service with a provider config key and an exchange-rate cache, and route every total through it (covers AC-0.1)
  - Create `src/api/currency/provider.js`
  - Create `src/api/currency/rates-cache.js`
  - VALIDATE: `node --test test/currency.test.js`

## Plan change log
MD
printf 'schema: baux-pipeline\nbranch: feat/cart-total\nstatus: aligned\n' >"$C/.change.yaml"
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
