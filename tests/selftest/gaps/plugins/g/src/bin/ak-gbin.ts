// Self-test toy bin registered from bin/ in hooks.json (as ak-git's SessionStart upkeep is); it fails closed (exit 4)
// on empty stdin, so the entry checks must reach bin/ hooks too.
import { readFileSync } from "node:fs";

if (!readFileSync(0, "utf8")) process.exit(4);
