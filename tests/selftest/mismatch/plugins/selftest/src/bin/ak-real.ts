// Self-test mismatch root: this bin exists so the hook-not-found check passes and the folder/name cross-check is what
// fails for the fixture naming it.
import { readFileSync } from "node:fs";

readFileSync(0);
