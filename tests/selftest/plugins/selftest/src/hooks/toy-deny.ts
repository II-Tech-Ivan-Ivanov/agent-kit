// Self-test toy check toy-deny (PreToolUse Bash, no config): deny "rm -rf /", ask on "sudo", exit 3 on "crash", junk
// stdout on "junk"/"twice", writes on "homewrite"/"litter"/"note".
// writes: ${TMPDIR}/toy-note-<pid> switch: HOOK_TOY=off
import { writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { ask, deny, type Payload } from "../toy.ts";

export default function toyDeny(p: Payload): void {
  if (process.env.HOOK_TOY === "off") return;
  const cmd = String(p.tool_input?.command ?? "");
  if (cmd.includes("rm -rf /")) return deny("toy: recursive delete of / is blocked");
  if (cmd.includes("sudo")) return ask("toy: sudo needs confirmation");
  if (cmd.includes("crash")) {
    process.stderr.write("toy: crashing on purpose\n");
    process.exit(3);
  }
  if (cmd.includes("junk")) process.stdout.write("toy: stray debug line\n");
  else if (cmd.includes("twice")) process.stdout.write("{}\n{}\n");
  else if (cmd.includes("homewrite")) writeFileSync(join(process.env.HOME ?? homedir(), ".toyrc"), "");
  else if (cmd.includes("litter")) writeFileSync(join(tmpdir(), "litter"), "");
  else if (cmd.includes("note")) writeFileSync(join(tmpdir(), `toy-note-${process.pid}`), "");
}
