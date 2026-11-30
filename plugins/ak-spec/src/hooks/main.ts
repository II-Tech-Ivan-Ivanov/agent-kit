// ak-spec hooks entry: node hooks/main.mjs <event> [<check> ...] (docs/hooks-typescript.md).
import { runHooks } from "../lib.ts";
import phase0Reminder from "./phase0-reminder.ts";

runHooks({
  "phase0-reminder": { events: ["SessionStart"], run: phase0Reminder },
});
