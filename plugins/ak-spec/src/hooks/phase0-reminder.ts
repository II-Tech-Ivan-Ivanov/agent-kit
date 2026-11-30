// ak-spec hook check phase0-reminder (hooks/main.mjs SessionStart phase0-reminder)
// event: SessionStart matcher: startup decisions: none fails: open
// writes: none network: none switch: spec.fromCodeReminder (config key; false silences it)
// A kit project with commits and no docs/phases/ (live or archived) gets one systemMessage line naming /spec.from-code.

import * as fs from "node:fs";
import * as path from "node:path";
import { shellPwd, akConfig, at, configDir, git, text, type Payload, type Result } from "../lib.ts";

export default function phase0Reminder(p: Payload): Result | undefined {
  const root = configDir(text(p.cwd) || shellPwd());
  if (!root) return;
  if (git(["-C", root, "rev-parse", "-q", "--verify", "HEAD"]).status !== 0) return; // no commits: no code to read
  if (fs.existsSync(path.join(root, "docs/phases")) || fs.existsSync(path.join(root, "docs/archive/phases"))) return;
  const key = at(akConfig(root), "spec", "fromCodeReminder");
  if (key === false || key === "false") return;
  // AK_SPEC_NOTICES=module: the ak-spec hooks module draws a band from this tag and strips it before the model reads it.
  if (process.env.AK_SPEC_NOTICES === "module") {
    return { out: '{"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "<ak-spec-notices>phase0</ak-spec-notices>"}}\n' };
  }
  // systemMessage only: shown to the user, never added to the model's context
  return {
    out: '{"systemMessage": "ak-spec: no docs/phases/ here. /spec.from-code writes phase 0 (how the system works today) from the code. Off: \\"spec\\": {\\"fromCodeReminder\\": false} in .agent-kit/config.json"}\n',
  };
}
