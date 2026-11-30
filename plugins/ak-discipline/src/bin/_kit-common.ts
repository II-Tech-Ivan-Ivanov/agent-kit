// Imported by ak-doctor, ak-kit-update, ak-switch and ak-state: the profile paths and
// helpers they share.
import * as fs from "node:fs";
import * as path from "node:path";
import { gitBash, homeDir, onPath, run } from "../lib.ts";

// CFG_DIR: Claude Code's profile dir (a second profile sets CLAUDE_CONFIG_DIR); INSTALLED: its plugin install list.
export const CFG_DIR = process.env.CLAUDE_CONFIG_DIR || `${homeDir()}/.claude`;
export const INSTALLED = `${CFG_DIR}/plugins/installed_plugins.json`;

// installPath(id): the install path of its user-scope row; "" when there is none or no file.
export function installPath(id: string): string {
  try {
    const rows: unknown = JSON.parse(fs.readFileSync(INSTALLED, "utf8")).plugins?.[id] ?? [];
    for (const r of Array.isArray(rows) ? rows : []) {
      if (r?.scope === "user") return typeof r.installPath === "string" ? r.installPath : JSON.stringify(r.installPath ?? null);
    }
  } catch {
    // no file or bad JSON
  }
  return "";
}

// runT(secs, cmd, args): the command with a time limit (network calls must not hang a run); status 124 on timeout, as
// coreutils timeout. Where `timeout` exists (not Windows, whose timeout.exe only waits) it runs the command as run_t
// did: timeout kills the command's whole process group, so a child still holding the output pipe ends too.
export function runT(secs: number, cmd: string, args: string[], opts: Parameters<typeof run>[2] = {}): ReturnType<typeof run> {
  if (process.platform !== "win32" && onPath("timeout")) return run("timeout", [String(secs), cmd, ...args], opts);
  // shortcut: spawnSync kills only the direct child; a grandchild holding stdout delays the return until it exits.
  const r = run(cmd, args, { ...opts, timeoutMs: secs * 1000 });
  return r.timedOut ? { ...r, status: 124 } : r;
}

// which(cmd): `command -v cmd` — the first executable file of that name on PATH (PATHEXT on Windows); "" when none.
export function which(cmd: string): string {
  const exts = process.platform === "win32" ? ["", ...(process.env.PATHEXT ?? ".EXE;.CMD;.BAT").split(";")] : [""];
  for (const dir of (process.env.PATH ?? "").split(path.delimiter)) {
    for (const ext of exts) {
      const f = path.join(dir || ".", cmd + ext);
      try {
        fs.accessSync(f, fs.constants.X_OK);
        if (fs.statSync(f).isFile()) return f;
      } catch {
        // not here
      }
    }
  }
  return "";
}

// runBinT(secs, file, args): a kit bin by path with runT's limit, through node for a TypeScript launcher, else gitBash()
// (lib runBin's rule: no file is spawned by its shebang, which Windows lacks).
export function runBinT(secs: number, file: string, args: string[], opts: Parameters<typeof run>[2] = {}): ReturnType<typeof run> {
  let first = "";
  try {
    first = fs.readFileSync(file, "utf8").slice(0, 200).split("\n")[0];
  } catch {
    // missing: the spawn reports it
  }
  return /^#!.*\bnode\b/.test(first) ? runT(secs, process.execPath, [file, ...args], opts) : runT(secs, gitBash(), [file, ...args], opts);
}

// lines(s): command output as `while read` sees it — split on newlines, the last empty piece dropped.
export const lines = (s: string): string[] => (s === "" ? [] : s.replace(/\n$/, "").split("\n"));

// out(s) / err(s): write now, synchronously (a later process.exit or child process cannot reorder or drop it); a reader
// gone (`| head -n1`) ends the output quietly, as SIGPIPE ended the bash script.
const write = (fd: number, s: string): void => {
  let b = Buffer.from(s);
  while (b.length) {
    try {
      b = b.subarray(fs.writeSync(fd, b));
    } catch (e) {
      const code = (e as NodeJS.ErrnoException).code;
      if (code === "EPIPE") process.exit(0);
      if (code !== "EAGAIN") throw e; // a non-blocking pipe that is full: try again
    }
  }
};
export const out = (s: string): void => write(1, s);
export const err = (s: string): void => write(2, s);
