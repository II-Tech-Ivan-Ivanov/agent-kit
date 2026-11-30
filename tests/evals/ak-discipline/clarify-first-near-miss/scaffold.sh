#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a helper and its one caller.
set -euo pipefail
git init -q -b feat/rename .
mkdir -p src
printf 'exports.fmt = (cents) => (cents / 100).toFixed(2);\n' >src/money.js
printf 'const { fmt } = require("./money");\nexports.line = (c) => `Total: ${fmt(c)}`;\n' >src/cart.js
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "money"
