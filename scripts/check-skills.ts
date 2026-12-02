// Gate: plugin skills and executables (logic in lib/check-skills.ts).
// Usage: node scripts/check-skills.ts [ROOT]
import { main } from "./lib/check-skills.ts";
import { kitRoot } from "./lib/harness.ts";

process.exitCode = main(process.argv.slice(2), kitRoot());
