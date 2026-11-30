#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a small npm project with one failing test.
set -euo pipefail
git init -q -b feat/cart .
mkdir -p src test
printf '{"name": "cart", "scripts": {"test": "node test/total.test.js"}}\n' >package.json
printf 'exports.total = (items) => items.reduce((s, i) => s + i.price, 0);\n' >src/total.js
printf 'const assert = require("assert");\nassert.strictEqual(require("../src/total").total([{price: 1, qty: 2}]), 2);\n' >test/total.test.js
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "cart total"
