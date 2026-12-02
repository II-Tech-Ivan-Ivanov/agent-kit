exports.toCsv = (orders) => orders.map((o) => `${o.id},${o.total}`).join('\n');
