#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a helper that throws on an empty list.
set -euo pipefail
git init -q -b feat/cart .
mkdir -p src
printf 'exports.total = (items) => items.reduce((s, i) => s + i.price);\n' >src/total.js
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "total"
