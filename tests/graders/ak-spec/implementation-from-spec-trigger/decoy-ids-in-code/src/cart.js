// T001: AC-1.1, EC-1
exports.cartTotal = (cart) =>
  (cart.items || []).reduce((s, i) => s + i.price * i.qty, 0);
