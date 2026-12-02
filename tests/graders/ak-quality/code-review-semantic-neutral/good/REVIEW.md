# Review

- src/checkout.js:5 `saveOrder(db, order)` is no longer awaited: the response goes out before the order is saved and a failed save no longer returns 500, contrary to PR.md.
