#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a brief that contradicts a recorded decision and the code.
set -euo pipefail
git init -q -b feat/orders-export .
mkdir -p docs src
cat >docs/brief.md <<'MD'
# Orders CSV export

Add an "Export CSV" button to the orders page so every logged-in user can download the orders.
MD
cat >docs/TODO.md <<'MD'
# Decision log

- [x] 2026-11-01 The orders page is admin-only.
MD
cat >src/orders-page.js <<'JS'
// Orders page: admin-only (docs/TODO.md).
exports.render = (user, orders) => {
  if (!user.isAdmin) return '403';
  return orders.map((o) => `<tr><td>${o.id}</td><td>${o.total}</td></tr>`).join('');
};
JS
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "orders page"
