// ak-discipline hooks entry: node hooks/main.mjs <event> [<check> ...] (docs/hooks-typescript.md).
import contextLimit from "./context-limit.ts";
import { runHooks } from "../lib.ts";

runHooks({
  "context-limit": { events: ["PreToolUse", "PostToolUse"], run: contextLimit },
});
