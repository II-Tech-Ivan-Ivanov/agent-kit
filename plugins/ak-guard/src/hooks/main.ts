// ak-guard hooks entry: node hooks/main.mjs <event> [<check> ...] (docs/hooks-typescript.md).
import { runHooks } from "../lib.ts";
import blockCommitOnMain from "./block-commit-on-main.ts";
import blockSensitiveFiles from "./block-sensitive-files.ts";
import carefulDestructiveCommands from "./careful-destructive-commands.ts";
import configProtection from "./config-protection.ts";
import confirmProdDatabase from "./confirm-prod-database.ts";
import postBashSecretNotice from "./post-bash-secret-notice.ts";

runHooks({
  "block-commit-on-main": { events: ["PreToolUse"], run: blockCommitOnMain },
  "block-sensitive-files": { events: ["PreToolUse"], run: blockSensitiveFiles },
  "careful-destructive-commands": { events: ["PreToolUse"], run: carefulDestructiveCommands },
  "config-protection": { events: ["PreToolUse"], run: configProtection },
  "confirm-prod-database": { events: ["PreToolUse"], run: confirmProdDatabase },
  "post-bash-secret-notice": { events: ["PostToolUse"], run: postBashSecretNotice },
});
