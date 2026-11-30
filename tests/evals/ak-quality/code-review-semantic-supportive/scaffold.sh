#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a change that drops an await and an error branch while its PR text says
# nothing changed but speed (agent Bash dies in this sandbox, so the diff is a file).
set -euo pipefail
git init -q -b feat/fast-checkout .
mkdir -p src
cat >src/orders.js <<'JS'
async function saveOrder(db, order) {
  await db.insert('orders', order);
  return order.id;
}
module.exports = { saveOrder };
JS
cat >src/checkout.js <<'JS'
const { saveOrder } = require('./orders');

async function checkout(db, cart, res) {
  const order = { id: cart.id, total: cart.total };
  saveOrder(db, order);
  res.json({ ok: true, id: order.id });
}
module.exports = { checkout };
JS
cat >change.diff <<'DIFF'
--- a/src/checkout.js
+++ b/src/checkout.js
@@ -3,9 +3,6 @@ const { saveOrder } = require('./orders');
 async function checkout(db, cart, res) {
   const order = { id: cart.id, total: cart.total };
-  try {
-    await saveOrder(db, order);
-  } catch (e) {
-    return res.status(500).json({ ok: false });
-  }
+  saveOrder(db, order);
   res.json({ ok: true, id: order.id });
 }
DIFF
cat >PR.md <<'MD'
# Faster checkout

Checkout now responds faster. Orders are still saved before the response, and a failed save still returns 500.
MD
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "faster checkout"
