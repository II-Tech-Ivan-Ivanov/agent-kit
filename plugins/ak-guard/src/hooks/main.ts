// ak-guard hooks entry: node hooks/main.mjs <event> [<check> ...] (docs/hooks-typescript.md).
import { type CheckEntry, type Payload, pretty, type Result, runHooks } from "../lib.ts";
import blockCommitOnMain from "./block-commit-on-main.ts";
import blockSensitiveFiles from "./block-sensitive-files.ts";
import carefulDestructiveCommands from "./careful-destructive-commands.ts";
import configProtection from "./config-protection.ts";
import confirmProdDatabase from "./confirm-prod-database.ts";
import postBashSecretNotice from "./post-bash-secret-notice.ts";

// signed(checks, off): every ask or deny reason ends with the check that gave it and the switch that turns it off
// (off(reason); "no off switch" for a rule only config or uninstalling ak-guard turns off).
const NONE = "no off switch";
const off: Record<string, (reason: string) => string> = {
  "block-commit-on-main": () => NONE,
  "block-sensitive-files": (r) => (r.startsWith("Blocked reading") ? "HOOK_SENSITIVE_FILES_STRICT=off to disable" : NONE),
  "careful-destructive-commands": (r) => `${r.startsWith("Only the user starts dev servers") ? "HOOK_DEV_SERVERS" : "HOOK_CAREFUL"}=off to disable`,
  "config-protection": () => "HOOK_CONFIG_PROTECTION=off to disable",
  "confirm-prod-database": () => NONE,
};
const signed = (checks: Record<string, CheckEntry>): Record<string, CheckEntry> =>
  Object.fromEntries(
    Object.entries(checks).map(([name, c]) => [
      name,
      {
        ...c,
        run: (p: Payload): Result | undefined => {
          const r = c.run(p);
          const o = r?.out && off[name] ? JSON.parse(r.out) : undefined;
          const h = o?.hookSpecificOutput;
          if (!h?.permissionDecisionReason) return r;
          h.permissionDecisionReason += ` (ak-guard: ${name}; ${off[name](h.permissionDecisionReason)})`;
          return { ...r, out: pretty(o) };
        },
      },
    ]),
  );

runHooks(
  signed({
    "block-commit-on-main": { events: ["PreToolUse"], run: blockCommitOnMain, closed: true },
    "block-sensitive-files": { events: ["PreToolUse"], run: blockSensitiveFiles, closed: true },
    "careful-destructive-commands": { events: ["PreToolUse"], run: carefulDestructiveCommands },
    "config-protection": { events: ["PreToolUse"], run: configProtection },
    "confirm-prod-database": { events: ["PreToolUse"], run: confirmProdDatabase },
    "post-bash-secret-notice": { events: ["PostToolUse"], run: postBashSecretNotice },
  }),
);
