// ak-quality hook check record-edits (hooks/main.mjs PostToolUse record-edits)
// event: PostToolUse matcher: Edit|Write decisions: pass fails: open
// writes: ${TMPDIR}/agent-kit-edited-<session>[-agent-<agent>] network: none switch: HOOK_STOP_QUALITY_GATE=off
// Appends the edited path for stop-quality-gate.ts (a subagent's to its own list), only when qualityGates.stop or .formatCheck is set.

import * as fs from "node:fs";
import { shellPwd, akConfig, at, hookSwitch, normpath, text, tmpDir, truthy, type Payload, type Result } from "../lib.ts";

// agentList(tmp, session, agent): a running subagent's edit list ("" agent: the session's own).
export const agentList = (tmp: string, session: string, agent: string): string =>
  `${tmp}/agent-kit-edited-${session}${agent ? `-agent-${agent.replace(/[^A-Za-z0-9_-]/g, "")}` : ""}.txt`;

export default function recordEdits(p: Payload): Result | undefined {
  if (hookSwitch("HOOK_STOP_QUALITY_GATE") === "off") return;
  let input = text(at(p, "tool_input", "file_path"));
  const session = p.session_id === undefined || p.session_id === null || p.session_id === false ? "nosession" : text(p.session_id);
  if (!input) return;
  input = normpath(input);
  const qg = at(akConfig(text(p.cwd) || shellPwd()), "qualityGates");
  if (!(truthy(at(qg, "stop")) || truthy(at(qg, "formatCheck")))) return;
  // Append-only (O_APPEND-atomic under concurrent hooks); the Stop hook dedups at read time.
  try {
    fs.appendFileSync(agentList(tmpDir(), session, text(p.agent_id)), `${input}\n`);
  } catch {
    // unwritable temp dir: the stop gate sees no edits
  }
}
