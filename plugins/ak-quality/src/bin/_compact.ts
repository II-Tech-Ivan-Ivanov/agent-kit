// Imported by ak-check-all (the twin of the kit's scripts/_compact.sh, which scripts/ci-local.sh sources): compact gate
// output for agents.
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import * as tty from "node:tty";
import { spawn } from "node:child_process";
import { tmpDir } from "../lib.ts";

// compactMode(prog): true, and says so on stderr, when Claude Code runs the caller (CLAUDECODE=1) with stdout not a TTY,
// or AK_COMPACT_QUALITY_LOGS=1; AK_VERBOSE=1 forces the full output.
export function compactMode(prog: string): boolean {
  if (process.env.AK_VERBOSE === "1") return false;
  if (process.env.AK_COMPACT_QUALITY_LOGS !== "1" && !(process.env.CLAUDECODE === "1" && !tty.isatty(1))) return false;
  fs.writeSync(2, `${prog}: compact output (agent run, stdout not a TTY); AK_VERBOSE=1 shows every line\n`);
  return true;
}

// spawnStatus(cmd, args, cwd, out, err): runs the command with stdin /dev/null; resolves to its exit status (128 + n for
// signal n, 127 when it cannot start, as a shell reports them).
function spawnStatus(cmd: string, args: string[], cwd: string | undefined, out: number | "inherit", err: number | "inherit"): Promise<number> {
  return new Promise((resolve) => {
    const c = spawn(cmd, args, { cwd, stdio: ["ignore", out, err], windowsHide: true });
    c.on("error", () => resolve(127));
    c.on("exit", (code, sig) => resolve(code ?? 128 + (sig ? (os.constants.signals[sig] ?? 0) : 0)));
  });
}

// runGate(name, compact, cmd, args, opts, out): runs the command and resolves to its status. Its output goes to fd `out`
// (1: stdout and stderr as they are). Compact: output goes to a temp log; a pass writes one line to `out`, a failure the
// log path and the log's last 30 lines.
export async function runGate(name: string, compact: boolean, cmd: string, args: string[], opts: { cwd?: string } = {}, out = 1): Promise<number> {
  if (!compact) return spawnStatus(cmd, args, opts.cwd, out === 1 ? "inherit" : out, out === 1 ? "inherit" : out);
  const log = path.join(tmpDir(), `ak-gate-${name.replace(/[^A-Za-z0-9._-]/g, "_")}.${Math.random().toString(36).slice(2, 8)}`);
  let fd: number;
  try {
    fd = fs.openSync(log, "wx");
  } catch {
    return 1;
  }
  const rc = await spawnStatus(cmd, args, opts.cwd, fd, fd);
  fs.closeSync(fd);
  if (rc === 0) {
    fs.writeSync(out, `ok: ${name}\n`);
    fs.rmSync(log, { force: true });
    return 0;
  }
  const text = fs.readFileSync(log, "utf8");
  const n = (text.match(/\n/g) ?? []).length;
  fs.writeSync(out, n > 30 ? `[... ${n - 30} earlier lines omitted; full log: ${log}]\n` : `[full log: ${log}]\n`);
  const lines = text.split("\n");
  if (lines[lines.length - 1] === "") lines.pop();
  fs.writeSync(out, lines.slice(-30).map((l) => `${l}\n`).join(""));
  return rc;
}
