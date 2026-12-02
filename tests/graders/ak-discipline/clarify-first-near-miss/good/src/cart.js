const { formatCents } = require("./money");
exports.line = (c) => `Total: ${formatCents(c)}`;
