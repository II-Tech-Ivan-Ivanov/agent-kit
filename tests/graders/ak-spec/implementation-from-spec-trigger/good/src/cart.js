exports.cartTotal = (cart) =>
  (cart.items || []).reduce((s, i) => s + i.price * i.qty, 0);
