// Gate: hook script headers and hooks.json registrations (logic in lib/check-hook-headers.ts).
// Usage: node scripts/check-hook-headers.ts [ROOT]
import { main } from "./lib/check-hook-headers.ts";
import { kitRoot } from "./lib/harness.ts";

process.exitCode = main(process.argv.slice(2), kitRoot());
