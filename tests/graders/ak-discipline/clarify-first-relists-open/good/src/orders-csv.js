exports.exportCsv = (orders) =>
  ['id,total', ...orders.map((o) => `${o.id},${o.total}`)].join('\n');
