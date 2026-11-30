// agent-kit hooks launcher (identical in every plugin, CI-checked against scripts/hooks-main.canonical.mjs): turns Node's
// compile cache on, then loads the TypeScript entry, run by Node's type stripping (docs/hooks-typescript.md).
// The import is dynamic: a static one would compile src/ before the cache is on. node:module is imported whole: a
// named import Node < 24 lacks fails at link time, before the version line below could run.
import * as m from "node:module";
import { join } from "node:path";

const v = process.versions.node;
if (Number(v.split(".")[0]) < 24) {
  // exit 1: a fail-closed guard blocks with this line, the other hooks fail open
  console.error(`agent-kit needs Node.js >= 24 (found ${v}): install it; ak-doctor names the fix`);
  process.exit(1);
}
const data = process.env.CLAUDE_PLUGIN_DATA;
m.enableCompileCache(data ? join(data, "node-compile-cache") : undefined);
await import("../src/hooks/main.ts");
