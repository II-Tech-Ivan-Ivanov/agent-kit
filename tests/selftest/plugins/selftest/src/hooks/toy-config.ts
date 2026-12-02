// Self-test toy check toy-config (PreToolUse Bash, config-driven): deny "git commit" while the payload cwd's branch is
// in .protectedBranches; absent config passes.
// writes: none switch: HOOK_TOY_CONFIG=off
import { spawnSync } from "node:child_process";
import { akConfig, deny, type Payload } from "../toy.ts";

export default function toyConfig(p: Payload): void {
  if (process.env.HOOK_TOY_CONFIG === "off") return;
  const dir = typeof p.cwd === "string" && p.cwd ? p.cwd : process.cwd();
  if (!String(p.tool_input?.command ?? "").includes("git commit")) return;
  const r = spawnSync("git", ["-C", dir, "symbolic-ref", "--short", "HEAD"], { encoding: "utf8" });
  const branch = r.status === 0 ? r.stdout.trim() : "";
  if (!branch) return;
  const prot = akConfig(dir).protectedBranches;
  if (Array.isArray(prot) && prot.includes(branch)) return deny(`toy: '${branch}' is a protected branch`);
}
