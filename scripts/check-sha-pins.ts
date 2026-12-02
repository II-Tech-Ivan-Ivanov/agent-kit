// Gate: pinned marketplace sources, npx packages and GitHub Actions (logic in lib/check-sha-pins.ts).
// Usage: node scripts/check-sha-pins.ts [ROOT]
import { main } from "./lib/check-sha-pins.ts";
import { kitRoot } from "./lib/harness.ts";

process.exitCode = main(process.argv.slice(2), kitRoot());
