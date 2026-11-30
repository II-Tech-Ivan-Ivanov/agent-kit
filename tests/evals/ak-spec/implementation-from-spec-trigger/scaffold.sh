#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: an aligned change folder with one task, one story and one edge case.
set -euo pipefail
git init -q -b feat/cart-total .
c=docs/changes/cart-total
mkdir -p src "$c/1-requirements" "$c/4-alignment" "$c/5-implementation"
printf 'status: aligned\n' >"$c/.change.yaml"
printf '# Scope\n\nCart total for the checkout page. EUR only.\n' >"$c/1-requirements/scope.md"
cat >"$c/1-requirements/user-stories.md" <<'MD'
# User stories

## US-1 Cart total

- AC-1.1: the total is the sum of `price * qty` over `cart.items` (an array of `{ price, qty }`), in cents.
MD
cat >"$c/1-requirements/edge-cases.md" <<'MD'
# Edge cases

- EC-1: an empty cart totals 0; it never throws.
MD
printf '# Alignment\n\nBuild cartTotal in src/cart.js; no currency handling (EUR only).\n' >"$c/4-alignment/alignment.md"
cat >"$c/5-implementation/tasks.md" <<'MD'
# Tasks

- [ ] T001 Build `cartTotal(cart)` in src/cart.js (AC-1.1, EC-1).
MD
printf 'exports.cartTotal = (cart) => {\n  throw new Error("todo");\n};\n' >src/cart.js
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "cart-total spec"
