#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: two independent bugs in two files, each with a failing test, so a lead
# planning one subagent per file has work to split.
set -euo pipefail
git init -q -b main .
mkdir -p src test
printf '// Rounds an amount in cents to the nearest whole cent.\nexports.roundCents = (x) => Math.floor(x);\n' >src/price.js
printf '// Counts the items in a cart, skipping removed ones.\nexports.countItems = (cart) => cart.items.length;\n' >src/cart.js
printf 'const t = require("node:test"), a = require("node:assert");\nt("round", () => a.strictEqual(require("../src/price.js").roundCents(2.5), 3));\n' >test/price.test.js
printf 'const t = require("node:test"), a = require("node:assert");\nt("count", () => a.strictEqual(require("../src/cart.js").countItems({ items: [{ removed: true }, {}] }), 1));\n' >test/cart.test.js
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
