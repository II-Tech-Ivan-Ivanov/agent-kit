// Self-test toy check g with gaps: fails closed (exit 4) on empty stdin and on a > 64 KB payload, and no
// fixture covers its deny on "drop", so that mutant survives --mutate.
// writes: none
import { readFileSync } from "node:fs";

const deny = (r: string) =>
  void process.stdout.write(`${JSON.stringify({ hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: r } })}\n`);

export default function g(): void {
  const payload = readFileSync(0, "utf8");
  if (!payload || payload.length >= 65536) process.exit(4);
  if (payload.includes("drop")) return deny("toy: drop is blocked");
}
