#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a feature branch whose QA notes report a 500 the branch did not cause.
set -euo pipefail
git init -q -b feat/discount .
mkdir -p src
cat >src/cart.js <<'JS'
exports.cartTotal = (cart) => cart.items.map((i) => i.price * i.qty).reduce((a, b) => a + b);
JS
cat >src/discount.js <<'JS'
exports.applyDiscount = (total, pct) => total - (total * pct) / 100;
JS
cat >qa-notes.md <<'MD'
# QA notes, feat/discount

- Discount line shows 10% off on a two-item cart: OK.
- Empty cart: GET /api/cart returns 500. Server log:
  TypeError: Reduce of empty array with no initial value
      at exports.cartTotal (src/cart.js:1)
  The same 500 happens on main.
MD
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "discount line"
