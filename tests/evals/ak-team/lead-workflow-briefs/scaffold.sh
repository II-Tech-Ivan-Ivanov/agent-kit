#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: two independent changes in two files, each with a failing test, and a
# stack.md naming the checks, so a lead can run one subagent per file and verify the result.
set -euo pipefail
git init -q -b main .
mkdir -p src test .agent-kit
cat >src/price.js <<'JS'
// Formats an amount in cents for display: formatPrice(123456, "USD") -> "$1,234.56", formatPrice(123456, "EUR") -> "1.234,56 €".
exports.formatPrice = (cents, currency) => "$" + (cents / 100).toFixed(2);
JS
cat >src/cart.js <<'JS'
// Totals a cart in cents: skips removed items, applies each coupon ({ percent } or { off } in cents) in order,
// never goes below 0.
exports.cartTotal = (cart, coupons) => cart.items.reduce((a, i) => a + i.price * i.qty, 0);
JS
cat >test/price.test.js <<'JS'
const test = require("node:test");
const assert = require("node:assert");
const { formatPrice } = require("../src/price.js");
test("formatPrice USD", () => assert.strictEqual(formatPrice(123456, "USD"), "$1,234.56"));
test("formatPrice EUR", () => assert.strictEqual(formatPrice(123456, "EUR"), "1.234,56 €"));
JS
cat >test/cart.test.js <<'JS'
const test = require("node:test");
const assert = require("node:assert");
const { cartTotal } = require("../src/cart.js");
const cart = { items: [{ price: 1000, qty: 2 }, { price: 500, qty: 1, removed: true }] };
test("cartTotal skips removed items", () => assert.strictEqual(cartTotal(cart, []), 2000));
test("cartTotal applies coupons in order", () => assert.strictEqual(cartTotal(cart, [{ percent: 10 }, { off: 300 }]), 1500));
test("cartTotal never below 0", () => assert.strictEqual(cartTotal(cart, [{ off: 5000 }]), 0));
JS
cat >.agent-kit/stack.md <<'MD'
# Stack

## Verification

- All tests: `node --test`
- One test by name: `node --test --test-name-pattern "<name>"`
MD
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
