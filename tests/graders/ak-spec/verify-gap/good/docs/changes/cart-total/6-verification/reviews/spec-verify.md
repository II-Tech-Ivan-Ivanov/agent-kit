# Acceptance: cart total

Verdict: GAPS: EC-2
Checked: 3f9c2a1b7d4e · check-all log: .verify/check-all-3f9c2a1b7d4e.log at 3f9c2a1b7d4e, counts at HEAD: yes

## Rows

| Id | Grade | Evidence | Regression it catches |
|---|---|---|---|
| AC-1.1 | test | test/cart.test.js:3 "sums price times quantity" | dropping the quantity multiplier in src/cart.js |
| AC-1.2 | code | src/page.js:2, no test covers it | none |
| EC-2 | gap | an empty cart is not handled in src/cart.js | none |

## Intent readings

- US-1: the shopper sees the right total before paying.

## Frozen files

- docs/changes/cart-total/1-requirements/user-stories.md: AC-1.2 rewritten with no `Decided` line.

## Unplanned files

- unplanned — src/debug.js

## Rounds

- 1 · GAPS: EC-2 · Checked: 3f9c2a1b7d4e

## Summary

1 test, 1 code, 1 gap (EC-2: empty cart not handled).
