// Self-test toy bin: fixtures may target plugins/<p>/bin/ entries (SessionStart-style), not only hooks; this one
// consumes the payload, prints a line and passes.
import { readFileSync } from "node:fs";

readFileSync(0);
process.stdout.write("toy-bin informational output\n");
