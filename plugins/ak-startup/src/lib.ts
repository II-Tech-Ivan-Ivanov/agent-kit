// Shared by every agent-kit hook bundle (identical copy per plugin, CI-checked against scripts/lib.canonical.ts):
// the hooks' and bins' shared library (it replaced the bash hooks/_lib.sh; the ak_* names below are that file's, at
// commit 9ca89c7). Node standard library only. A check reads the parsed stdin payload and
// returns its result (stdout text, exit code, stderr) or undefined for a silent pass; runHooks() routes, runs and
// combines them. Values read "as jq -r into $(...)" go through text(): null/false are empty, trailing newlines cut.

import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

export type Payload = Record<string, unknown>;
export interface Result {
  out?: string; // stdout, written as is
  code?: number; // exit code (0 when absent; 2 blocks with err as the reason)
  err?: string; // stderr
}
export type Check = (payload: Payload) => Result | undefined;
export interface CheckEntry {
  events: string[]; // the events hooks.json registers it for, in hooks.json order
  run: Check;
}

// ---------------------------------------------------------------- JSON values, as jq reads them

// at(v, ...keys): the value at a path; undefined where jq gives null or errors (a key of a non-object).
// shortcut: jq's error vs null distinction is folded into undefined; check types where a hook's outcome differs.
export function at(v: unknown, ...keys: (string | number)[]): unknown {
  for (const k of keys) {
    if (v === null || typeof v !== "object") return undefined;
    v = (v as Record<string | number, unknown>)[k];
  }
  return v;
}

// text(v): `$(jq -r '(.x) // empty')` — null, false and absent are empty; other non-strings print as compact
// JSON; trailing newlines are cut as command substitution cuts them.
export function text(v: unknown): string {
  if (v === undefined || v === null || v === false) return "";
  const s = typeof v === "string" ? v : JSON.stringify(v);
  return s.replace(/\n+$/, "");
}

// truthy(v): jq truthiness (only null and false are false).
export function truthy(v: unknown): boolean {
  return v !== undefined && v !== null && v !== false;
}

// jq writes DEL as \u007f; JSON.stringify leaves it raw.
const jqEscape = (s: string): string => s.replace(/\x7f/g, "\\u007f");
// pretty(o): `jq` output (2-space indent, trailing newline); compact(o): `jq -c` output.
export const pretty = (o: unknown): string => jqEscape(JSON.stringify(o, null, 2)) + "\n";
export const compact = (o: unknown): string => jqEscape(JSON.stringify(o)) + "\n";

// ---------------------------------------------------------------- decisions

const decision = (d: "ask" | "deny", reason: string): Result => ({
  out: pretty({ hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: d, permissionDecisionReason: reason } }),
});
// ask/deny(reason): the PreToolUse decision, as the bash ask()/deny() printed it.
export const ask = (reason: string): Result => decision("ask", reason);
export const deny = (reason: string): Result => decision("deny", reason);
// context(event, text): additionalContext for the model.
export const context = (event: string, ctx: string): Result => ({
  out: pretty({ hookSpecificOutput: { hookEventName: event, additionalContext: ctx } }),
});

// ---------------------------------------------------------------- environment

// hookSwitch(name): HOOK_X, else the plugin userConfig option hook_x (CLAUDE_PLUGIN_OPTION_HOOK_X=true|false → on|off).
export function hookSwitch(name: string): string {
  const v = process.env[name];
  if (v) return v;
  const o = process.env[`CLAUDE_PLUGIN_OPTION_${name}`];
  return o === "true" ? "on" : o === "false" ? "off" : "";
}

// tmpDir(): ${TMPDIR:-/tmp}; off POSIX the OS temp dir.
export const tmpDir = (): string => process.env.TMPDIR || os.tmpdir();

// homeDir(): $HOME, else the OS home dir (Windows sets no HOME outside Git Bash).
export const homeDir = (): string => process.env.HOME || os.homedir();

// normpath(p): ak_normpath — backslashes to slashes, a drive letter to Git Bash form (C:\x -> /c/x).
export function normpath(p: string): string {
  p = p.replaceAll("\\", "/");
  if (/^[A-Za-z]:\//.test(p)) p = `/${p[0].toLowerCase()}${p.slice(2)}`;
  return p;
}

// fsPath(p): a normpath()ed path as Node's fs opens it: on Windows /c/x is C:/x (Git Bash form back to native);
// unchanged elsewhere.
export const fsPath = (p: string): string =>
  process.platform === "win32" && /^\/[A-Za-z](\/|$)/.test(p) ? `${p[1].toUpperCase()}:${p.slice(2) || "/"}` : p;

const isFile = (p: string): boolean => {
  try {
    return fs.statSync(p).isFile();
  } catch {
    return false;
  }
};
const readJson = (p: string): { ok: boolean; v?: unknown } => {
  try {
    return { ok: true, v: JSON.parse(fs.readFileSync(p, "utf8")) };
  } catch {
    return { ok: false };
  }
};

// configDir(start): ak_config_dir — the dir holding .agent-kit/config.json, walking up; undefined if none.
export function configDir(start: string = shellPwd()): string | undefined {
  let d = path.resolve(start || shellPwd());
  try {
    if (!fs.statSync(d).isDirectory()) return undefined;
  } catch {
    return undefined;
  }
  for (;;) {
    if (isFile(path.join(d, ".agent-kit", "config.json"))) return d;
    const up = path.dirname(d);
    if (up === d) return undefined;
    d = up;
  }
}

// jq's `*`: objects merge deeply, anything else on the right replaces.
function merge(a: unknown, b: unknown): unknown {
  if (a === null || typeof a !== "object" || Array.isArray(a) || b === null || typeof b !== "object" || Array.isArray(b)) return b;
  const o: Record<string, unknown> = { ...(a as Record<string, unknown>) };
  for (const [k, v] of Object.entries(b as Record<string, unknown>)) o[k] = k in o ? merge(o[k], v) : v;
  return o;
}

// akConfig(start): ak_config — .agent-kit/config.json with config.local.json merged over (objects deep-merge,
// arrays and scalars replace), found walking up from start. undefined when absent or unreadable; read values
// with at(), so a missing key, a wrong type and no config all read as off.
export function akConfig(start: string = shellPwd()): unknown {
  const dir = configDir(start);
  if (!dir) return undefined;
  const base = readJson(path.join(dir, ".agent-kit", "config.json"));
  if (!base.ok) return undefined;
  const localPath = path.join(dir, ".agent-kit", "config.local.json");
  if (!isFile(localPath)) return base.v;
  const local = readJson(localPath);
  // jq -s slurps an empty file as no value: an empty or blank local file merges as {}
  if (!local.ok && fs.readFileSync(localPath, "utf8").trim() !== "") return undefined;
  const isObj = (v: unknown) => v !== null && typeof v === "object" && !Array.isArray(v);
  const a = truthy(base.v) ? base.v : {};
  const b = local.ok && truthy(local.v) ? local.v : {};
  return isObj(a) && isObj(b) ? merge(a, b) : undefined; // jq's * errors on a non-object: nothing
}

// branchMatch(branch, patterns): ak_branch_match — an entry holding * ? or [ is a glob whose * and ? match /
// too; any other entry is an exact name. Empty never matches.
export function branchMatch(branch: string, patterns: string[]): boolean {
  if (!branch) return false;
  return patterns.some((p) => p !== "" && (/[*?[]/.test(p) ? globRe(p).test(branch) : p === branch));
}

// globRe(glob, nocase): a bash [[ == ]] pattern as a RegExp (*, ?, [...] with ! or ^ negation; \x is a literal x);
// nocase: shopt -s nocasematch (the guards fold a file name's case: on macOS and Windows .ENV is the .env file).
export function globRe(glob: string, nocase = false): RegExp {
  let re = "";
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === "*") re += "[\\s\\S]*";
    else if (c === "?") re += "[\\s\\S]";
    else if (c === "\\" && i + 1 < glob.length) re += escapeRe(glob[++i]);
    else if (c === "[") {
      const end = glob.indexOf("]", i + (glob[i + 1] === "]" || /[!^]/.test(glob[i + 1] ?? "") ? 2 : 1));
      if (end < 0) {
        re += "\\[";
        continue;
      }
      let body = glob.slice(i + 1, end);
      const neg = /^[!^]/.test(body);
      if (neg) body = body.slice(1);
      re += `[${neg ? "^" : ""}${body.replace(/[\\\]]/g, "\\$&")}]`;
      i = end;
    } else re += escapeRe(c);
  }
  return new RegExp(`^${re}$`, nocase ? "i" : "");
}
const escapeRe = (s: string): string => s.replace(/[.*+?^${}()|[\]\\/]/g, "\\$&");

// secretFile(p): ak_secret_file — the path marks a secret (.env.example and *.pub do not).
export function secretFile(p: string): boolean {
  if (/\/\.aws\/credentials$|\/\.kube\/config$|\/\.docker\/config\.json$/.test(p)) return true;
  const b = p.slice(p.lastIndexOf("/") + 1);
  if (b === ".env.example" || b.endsWith(".pub")) return false;
  return /^(\.env|\.env\..*|.*\.pem|.*\.key|\.netrc|\.pgpass|credentials\.json|client_secret.*\.json|\.npmrc|\.pypirc|\.git-credentials|id_rsa.*|id_dsa.*|id_ecdsa.*|id_ed25519.*)$/s.test(b);
}

// SECRET_RE: the secret shapes (the bash AK_SECRET_RE) for the secret-notice hook and ak-doctor's allow-rule check;
// reflect's extract-session.py keeps a copy in step.
export const SECRET_RE =
  /sk-ant-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9]{32,}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|sbp_[a-f0-9]{40}|eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY|[Bb]earer [A-Za-z0-9._~+/-]{20,}|(?i:api[_-]?key|token|secret|passw(or)?d)[A-Za-z0-9_]*=(?!(?i:on|off|true|false)\b)[^\][\s$"'`*()/.<{][^\][\s"'`*()<>]{7,}/;

// abspath(p, cwd): ak_abspath — a shell path as an absolute, normalised path (~ and $HOME expanded).
export function abspath(p: string, cwd: string): string {
  if (/^(~|\$HOME|\$\{HOME\})\//.test(p)) p = `${homeDir()}/${p.slice(p.indexOf("/") + 1)}`;
  p = normpath(p);
  return p.startsWith("/") ? p : `${cwd.replace(/\/$/, "")}/${p}`;
}

// shellPwd(): the shell's $PWD (the logical path, symlinks kept) when it still names the process's cwd, else the cwd.
export function shellPwd(): string {
  const pwd = process.env.PWD;
  try {
    if (pwd && path.isAbsolute(pwd) && fs.realpathSync(pwd) === fs.realpathSync(process.cwd())) return pwd;
  } catch {
    // a stale $PWD
  }
  return process.cwd();
}

// onPath(cmd): `command -v cmd` for a program — an executable file of that name on PATH (with a PATHEXT
// extension on Windows).
export const onPath = (cmd: string): boolean => which(cmd) !== undefined;

// which(cmd): the file PATH runs for cmd (with PATHEXT on Windows), else undefined.
export function which(cmd: string): string | undefined {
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
  return undefined;
}

const shims = new Map<string, string | undefined>();
const shimFile = (cmd: string): string | undefined => {
  if (!shims.has(cmd)) shims.set(cmd, /[\\/]/.test(cmd) ? cmd : which(cmd));
  return shims.get(cmd);
};
// cmdShim(cmd, args, file, platform): how to spawn cmd without a shell. On Windows a .cmd/.bat file (npm's claude.cmd,
// pnpm.cmd) only starts through cmd.exe: /d /s /c "<line>", verbatim, each word CRT-quoted and ^-escaped for cmd
// twice (the batch file's %* is parsed again), as cross-spawn does. Anything else runs as given.
export function cmdShim(
  cmd: string,
  args: string[],
  file: string | undefined = process.platform === "win32" ? shimFile(cmd) : undefined,
  platform: string = process.platform,
): { cmd: string; args: string[]; verbatim: boolean } {
  if (platform !== "win32" || !file || !/\.(cmd|bat)$/i.test(file)) return { cmd, args, verbatim: false };
  const meta = /([()\][%!^"`<>&|;, *?])/g;
  const word = (a: string): string =>
    `"${a.replace(/(\\*)"/g, '$1$1\\"').replace(/(\\*)$/, "$1$1")}"`.replace(meta, "^$1").replace(meta, "^$1");
  const line = [file.replace(meta, "^$1"), ...args.map(word)].join(" ");
  return { cmd: process.env.ComSpec || "cmd.exe", args: ["/d", "/s", "/c", `"${line}"`], verbatim: true };
}

// git(args, cwd): git with an argument array (no shell); status and stdout (stderr dropped).
export function git(args: string[], cwd?: string): { status: number | null; stdout: string } {
  const r = run("git", args, { cwd });
  return { status: r.status, stdout: r.stdout };
}

// run(cmd, args, opts): spawnSync with an argument array (no shell); status null when it could not start.
export function run(
  cmd: string,
  args: string[],
  opts: { cwd?: string; input?: string; env?: NodeJS.ProcessEnv; timeoutMs?: number } = {},
): { status: number | null; stdout: string; stderr: string; timedOut: boolean } {
  const sh = cmdShim(cmd, args);
  const r = spawnSync(sh.cmd, sh.args, {
    windowsVerbatimArguments: sh.verbatim,
    cwd: opts.cwd,
    env: opts.env,
    input: opts.input,
    timeout: opts.timeoutMs,
    encoding: "utf8",
    stdio: [opts.input === undefined ? "ignore" : "pipe", "pipe", "pipe"],
    maxBuffer: 64 * 1024 * 1024,
  });
  const timedOut = (r.error as NodeJS.ErrnoException | undefined)?.code === "ETIMEDOUT";
  return { status: r.error ? null : r.status, stdout: r.stdout ?? "", stderr: r.stderr ?? "", timedOut };
}

// gitBash(): the bash that runs a shell command string (a qualityGates command, a bin that is not a node launcher).
// AK_BASH wins; off Windows "bash" from PATH. Windows: Git's default install path, else the bash.exe of the Git install
// whose git.exe is on PATH (Git\cmd, Git\bin, Git\mingw64\bin), never a PATH lookup, which could find System32's or
// WindowsApps' bash.exe, the WSL launcher; none found: the default path, so the spawn fails (127) rather than run in WSL.
// The arguments exist for tests.
export function gitBash(
  env: NodeJS.ProcessEnv = process.env,
  platform: string = process.platform,
  exists: (p: string) => boolean = fs.existsSync,
): string {
  const wsl = (p: string): boolean => /[\\/](system32|windowsapps)[\\/]/i.test(p);
  if (env.AK_BASH && !wsl(env.AK_BASH)) return env.AK_BASH;
  if (platform !== "win32") return "bash";
  const dflt = "C:/Program Files/Git/bin/bash.exe";
  if (exists(dflt)) return dflt;
  for (const dir of (env.PATH ?? env.Path ?? "").split(";")) {
    if (!dir || wsl(`${dir}/`) || !exists(path.win32.join(dir, "git.exe"))) continue;
    for (const rel of ["../bin/bash.exe", "bash.exe", "../../bin/bash.exe"]) {
      const b = path.win32.resolve(dir, rel);
      if (exists(b) && !wsl(b)) return b;
    }
  }
  return dflt;
}

// runBin(file, args, opts): a kit bin by path — through node when it is a TypeScript launcher (#!/usr/bin/env node),
// else through gitBash(): no file is spawned by its shebang, which Windows lacks.
export function runBin(file: string, args: string[], opts: Parameters<typeof run>[2] = {}): ReturnType<typeof run> {
  let first = "";
  try {
    first = fs.readFileSync(file, "utf8").slice(0, 200).split("\n")[0];
  } catch {
    // missing: the spawn below reports it
  }
  return /^#!.*\bnode\b/.test(first) ? run(process.execPath, [file, ...args], opts) : run(gitBash(), [file, ...args], opts);
}

// unattendedGit(): git and gh run unattended (hooks, skills): fail instead of waiting on a credential prompt. BatchMode
// is appended to the user's own SSH command (GIT_SSH_COMMAND or core.sshCommand), not over it; a GIT_SSH program alone
// is left as is (setting GIT_SSH_COMMAND would override it).
export function unattendedGit(): void {
  Object.assign(process.env, { GIT_TERMINAL_PROMPT: "0", GCM_INTERACTIVE: "never", GH_PROMPT_DISABLED: "1" });
  if (process.env.GIT_SSH && !process.env.GIT_SSH_COMMAND) return;
  const own = process.env.GIT_SSH_COMMAND || run("git", ["config", "core.sshCommand"]).stdout.replace(/\n+$/, "") || "ssh";
  process.env.GIT_SSH_COMMAND = `${own} -o BatchMode=yes`;
}

// alive(pid): `ps -p <pid>` — the process exists (also one of another user).
export function alive(pid: string | number): boolean {
  try {
    process.kill(Number(pid), 0);
    return true;
  } catch (e) {
    return (e as NodeJS.ErrnoException).code === "EPERM";
  }
}

// startTime(pid): `ps -o lstart= -p <pid>` with spaces squeezed, so a lock "<pid> <start time>" tells a reused pid; ""
// when the process is gone or the OS has no ps (procSource() "win").
// shortcut: Windows checks liveness alone (alive()), so a pid reused after a crash keeps a lock until that process ends;
// read Win32_Process.CreationDate if that ever bites.
export function startTime(pid: string | number): string {
  if (procSource() === "win" || !/^[0-9]+$/.test(String(pid))) return "";
  return run("ps", ["-o", "lstart=", "-p", String(pid)]).stdout.trim().split(/\s+/).join(" ");
}

// grepE(text, re): `grep -E`'s yes/no: some line of text matches (grep never matches across a newline).
export const grepE = (s: string, re: RegExp): boolean => s.split("\n").some((l) => re.test(l));

// ---------------------------------------------------------------- more JSON output

// block(reason): a Stop / PostToolUse `{"decision": "block", "reason": …}`; shown(text): a systemMessage for the user.
export const block = (reason: string): Result => ({ out: pretty({ decision: "block", reason }) });
export const shown = (msg: string): Result => ({ out: pretty({ systemMessage: msg }) });

// ---------------------------------------------------------------- config helpers

// protectedNames(cfg): protectedBranches entries (names and globs) plus branchStrategy.development and
// .production, strings only — `(.protectedBranches[]?, .branchStrategy.development?, .branchStrategy.production?) | strings`.
export function protectedNames(cfg: unknown): string[] {
  const pb = at(cfg, "protectedBranches");
  const list = Array.isArray(pb) ? pb : pb !== null && typeof pb === "object" ? Object.values(pb) : [];
  return [...list, at(cfg, "branchStrategy", "development"), at(cfg, "branchStrategy", "production")].filter(
    (v): v is string => typeof v === "string",
  );
}

// devFallback(cfg): AK_DEV_FALLBACK — the first protectedBranches entry that names a branch (a glob names none).
export function devFallback(cfg: unknown): string | undefined {
  const pb = at(cfg, "protectedBranches");
  const list = Array.isArray(pb) ? pb : pb !== null && typeof pb === "object" ? Object.values(pb) : [];
  return list.find((v): v is string => typeof v === "string" && !/[*?[]/.test(v));
}

// ---------------------------------------------------------------- shell command reading (the guards)
// Markers in the words bashLines() prints, as the bash ak_bash_lines wrote them.
export const U = "\x02"; // an unknown dir
export const SP = "\x03"; // a space inside a quoted word
export const Q = "@Q@"; // a quoted part holding shell syntax (data)
export const CS = "@CS@"; // a $(...) or `...` in a word (its commands get lines of their own)
export const TMP = "@TMP@"; // a fresh mktemp dir

// bashSrc(cmd): ak_bash_src — the command without heredoc bodies (data, unless fed to a shell: `bash -e <<EOF`,
// `cat <<EOF | sh`); trailing newlines cut.
export function bashSrc(cmd: string): string {
  const out: string[] = [];
  let body = false;
  let dash = false;
  let tag = "";
  for (const line of cmd.split("\n")) {
    if (body) {
      const l = dash ? line.replace(/^\t+/, "") : line;
      if (l === tag) {
        body = false;
        continue;
      }
      continue;
    }
    const m = /<<-?[ ]*["']?[A-Za-z_][A-Za-z0-9_]*/.exec(line);
    if (m) {
      dash = m[0].startsWith("<<-");
      tag = m[0].replace(/^<<-?[ ]*["']?/, "");
      if (!/(^|[;&|(][ ]*)(bash|sh|zsh)([ ]+-[A-Za-z]+)*[ ]+<</.test(line) && !/\|[ ]*(bash|sh|zsh)([ ]|$)/.test(line)) body = true;
    }
    out.push(line);
  }
  return out.join("\n").replace(/\n+$/, "");
}

// bashLines(src): ak_bash_lines — one simple command per line, "<dir>\t<words>" (the bash original's rules: quotes,
// \, # comments, $(...) and `...` lines of their own, ~/$HOME/$TMPDIR/NAME=value expansion, NAME=$(mktemp …) as
// @TMP@, the dir a plain `cd` sets, U where it is unknown). shortcut: honest accidents only, as the bash original.
export function bashLines(src: string, env: { home?: string; tmp?: string } = {}): string[] {
  const home = env.home ?? normpath(homeDir());
  const tmp = env.tmp ?? process.env.TMPDIR ?? "";
  const s =
    `${src}\n`
      .split("\n") // sed works line by line: [^)]* never crosses a newline
      .map((l) => l.replace(/(?<![A-Za-z0-9_])([A-Za-z_][A-Za-z0-9_]*)="?\$\((cd "?\$\()?mktemp[^)]*\)("? *&& *pwd( -P)?\))?"?/g, "$1=@TMP@"))
      .join("\x01");
  const lines: string[] = [];
  const v = new Map<string, string>([["HOME", home]]);
  if (tmp !== "") v.set("TMPDIR", tmp);
  let t: string[] = []; // t[1..n] as in awk: index 0 unused
  let n = 0;
  let w = "";
  let inw = false;
  let prev = ";";
  let dir = "";
  let pend = false;
  let cnd = false;
  let dep = 0;
  const ds: boolean[] = [];
  const sd: string[] = [];
  const sw: string[] = [];
  const sn: number[] = [];
  const sp: string[] = [];
  const sv: string[][] = [];
  const bq: boolean[] = [];
  const qw = (q: string): string => (/^[A-Za-z0-9_./@%+=:,${} -]*$/.test(q) ? q.replaceAll(" ", SP) : Q);
  const ex = (x: string): string => {
    if (/^~(\/|$)/.test(x)) x = home + x.slice(1);
    for (;;) {
      const m = /\$\{[A-Za-z_][A-Za-z0-9_]*\}|\$[A-Za-z_][A-Za-z0-9_]*/.exec(x);
      if (!m) return x;
      const nm = m[0].replace(/[${}]/g, "");
      if (!v.has(nm)) return x;
      x = x.slice(0, m.index) + v.get(nm) + x.slice(m.index + m[0].length);
    }
  };
  const endw = () => {
    if (inw) t[++n] = w;
    w = "";
    inw = false;
  };
  const endc = (sep: string) => {
    endw();
    if (n) {
      let j = /^(export|local|declare|readonly|typeset)$/.test(t[1]) ? 2 : 1;
      let k: number;
      for (k = j; k <= n && /^[A-Za-z_][A-Za-z0-9_]*=/.test(t[k]); k++);
      if (k > n) {
        for (k = j; k <= n; k++) {
          const nm = t[k].replace(/=[\s\S]*/, "");
          const val = ex(t[k].slice(nm.length + 1));
          if (/[$`]|@Q@|@CS@/.test(val)) v.delete(nm);
          else v.set(nm, val);
        }
      }
      let b = !/^(;|&&|\()$/.test(prev);
      for (k = 1; k < n && /^([A-Za-z_][A-Za-z0-9_]*=[\s\S]*|then|do|else|elif|if|while|until|[{}!])$/.test(t[k]); k++) {
        if (!/=|^(if|[{}])$/.test(t[k])) b = true;
      }
      let l = ex(t[1]);
      for (j = 2; j <= n; j++) l = `${l} ${ex(t[j])}`;
      if (
        t[1] === "!" ||
        /^(test|\[\[?|false|e?f?grep|rg|command|type|which|hash)$/.test(t[k]) ||
        /^(\|\|?|&)$/.test(prev) ||
        /^([^ ]+=[^ ]* )*[A-Za-z_][A-Za-z0-9_]*=[^ ]*@CS@/.test(l)
      )
        cnd = true;
      if (t[k] === "cd") {
        const val = ex(t[n]);
        if (b || k !== n - 1 || /^-|[$`]|@Q@|@CS@/.test(val)) dir = U;
        else {
          if (/^(\/|@TMP@)/.test(val) || dir === "") dir = val;
          else if (dir !== U) dir = `${dir}/${val}`;
          if (cnd) pend = true;
        }
      } else if (/^(pushd|popd)$/.test(t[k])) dir = U;
      lines.push(`${dir}\t${l}`);
    }
    // The &&-chain ends: a cd in it behind a test (test, [, grep, ...) may not have run.
    if (!/^(&&|\()$/.test(sep) && (n || prev !== "&&")) {
      if (pend) dir = U;
      pend = cnd = false;
    }
    if (n || sep === "(" || prev === ")") prev = sep;
    n = 0;
  };
  const push = (cs: boolean) => {
    dep++;
    ds[dep] = cs;
    sd[dep] = dir;
    if (!cs) {
      endc("(");
      return;
    }
    sw[dep] = w;
    sn[dep] = n;
    sp[dep] = prev;
    sv[dep] = t.slice(0, n + 1);
    n = 0;
    w = "";
    inw = false;
    prev = "(";
  };
  const pop = () => {
    endc(";");
    if (!dep) return;
    dir = sd[dep];
    if (!ds[dep]) {
      prev = ")";
      cnd = true;
    }
    if (ds[dep]) {
      n = sn[dep];
      for (let k = 1; k <= n; k++) t[k] = sv[dep][k];
      w = `${sw[dep]}@CS@`;
      inw = true;
      prev = sp[dep];
    }
    dep--;
  };
  const L = s.length;
  for (let i = 0; i < L; i++) {
    let c = s[i];
    const c2 = s[i + 1] ?? "";
    if (c === "\\") {
      i++;
      if (c2 !== "\x01") {
        w += /^[A-Za-z0-9_./@%+=:,-]$/.test(c2) ? c2 : c2 === " " ? SP : Q;
        inw = true;
      }
      continue;
    }
    if (c === "'") {
      let j = s.indexOf("'", i + 1) - i;
      if (j <= 0) j = L - i;
      w += qw(s.slice(i + 1, i + j));
      i += j;
      inw = true;
      continue;
    }
    if (c === '"') {
      let j: number;
      for (j = i + 1; j < L && s[j] !== '"'; j++) if (s[j] === "\\") j++;
      w += qw(s.slice(i + 1, j));
      i = j;
      inw = true;
      continue;
    }
    if (c === "#" && !inw) {
      while (i < L - 1 && s[i + 1] !== "\x01") i++;
      continue;
    }
    if (c === " " || c === "\t") {
      endw();
      continue;
    }
    if ((c === "<" || c === ">") && c2 === "(") {
      i++;
      push(true);
      continue;
    }
    if (c === "<" || c === ">" || (c === "&" && c2 === ">")) {
      if (/^[0-9]+$/.test(w)) inw = false;
      endw();
      while (/^[<>|]$/.test(s[i + 1] ?? "")) i++;
      if (c !== "&" && s[i + 1] === "&") {
        i++;
        while (/^[0-9-]$/.test(s[i + 1] ?? "")) i++;
        continue;
      }
      t[++n] = c === "<" ? "<" : ">";
      continue;
    }
    if (c === "(") {
      if (inw && w.endsWith("$")) {
        w = w.slice(0, -1);
        push(true);
      } else push(false);
      continue;
    }
    if (c === ")") {
      pop();
      continue;
    }
    if (c === "`") {
      if (bq[dep]) {
        bq[dep] = false;
        pop();
      } else {
        push(true);
        bq[dep] = true;
      }
      continue;
    }
    if (c === ";" || c === "&" || c === "|" || c === "\x01") {
      if (c2 === c && c !== "\x01") {
        c = c + c;
        i++;
      } else if (c === "|" && c2 === "&") i++;
      endc(c === "\x01" ? ";" : c);
      continue;
    }
    w += c;
    inw = true;
  }
  endc(";");
  t = [];
  return lines;
}

// bashPaths(src): ak_bash_paths — "w\tpath" / "r\tpath" for the paths a command writes (>, >>, tee, sed -i, cp/mv/install
// target) or reads (<, cat, head, source, grep, cp source, …), from bashLines(): absolute, @TMP@/…, or relative to the
// session dir (also when the dir is unknown).
export function bashPaths(src: string, env: { home?: string; tmp?: string } = {}): string[] {
  const out: string[] = [];
  for (const line of bashLines(src, env)) {
    const tab = line.indexOf("\t");
    const d = line.slice(0, tab);
    const put = (k: string, p: string | undefined) => {
      if (p === undefined || p === "" || p.startsWith("-")) return;
      if (!/^(\/|@TMP@)/.test(p) && d !== "" && d !== U) p = `${d}/${p}`;
      out.push(`${k}\t${p.replaceAll(SP, " ")}`);
    };
    const t = line.slice(tab + 1).split(" ");
    let cmd = "";
    let inplace = false;
    const a: string[] = [];
    for (let i = 0; i < t.length; i++) {
      const w = t[i];
      if (w === "") continue;
      if (w === ">" || w === "<") {
        if (i < t.length - 1) put(w === ">" ? "w" : "r", t[++i]);
        continue;
      }
      if (cmd === "") {
        if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(w) || /^(sudo|command|env|exec|time|nohup|then|do|else|if|while|until|[{}!])$/.test(w)) continue;
        cmd = w.replace(/^[\s\S]*\//, "");
        continue;
      }
      if (w.startsWith("-")) {
        if (cmd === "sed" && /^(-[a-zA-Z]*i|--in-place)/.test(w)) inplace = true;
        continue;
      }
      a.push(w);
    }
    if (cmd === "tee") for (const x of a) put("w", x);
    else if (/^(cp|mv|install)$/.test(cmd)) {
      for (const x of a.slice(0, -1)) put("r", x);
      put("w", a[a.length - 1]);
    } else if (cmd === "sed" && inplace) put("w", a[a.length - 1]);
    else if (/^(cat|tac|head|tail|less|more|bat|nl|source|\.|xxd|od|strings|base64|grep|egrep|fgrep|rg|awk|sed|cut|sort|diff|jq)$/.test(cmd)) {
      for (const x of a) put("r", x);
    }
  }
  return out;
}

// dataStripped(src): the guards' scan text — quoted text is data: single-quoted strings dropped; a $(...) or `...`
// holding no ( ) moves to a line after its command's (#133: the command keeps the words after it, `gh pr merge
// --subject "$(...)" --body-file f`); then a double-quoted string holding neither $( nor ` is dropped; any other
// $( or ` splits the line there (`; `). Lines stay lines.
export function dataStripped(src: string): string {
  let s = src.replaceAll("\n", "\x01").replace(/'[^']*'/g, "");
  const subst = /[$][(]([^()]*)[)]([^\x01]*)/;
  const tick = /`([^`]*)`([^\x01]*)/;
  for (;;) {
    let hit = false;
    if (subst.test(s)) {
      s = s.replace(subst, "@CS@$2\x01$1");
      hit = true;
    }
    if (tick.test(s)) {
      s = s.replace(tick, "@CS@$2\x01$1");
      hit = true;
    }
    if (!hit) break;
  }
  s = s.replace(/"([^"`$]|[$][^("`])*[$]?"/g, "");
  return s.replace(/\$\(/g, "; ").replace(/`/g, "; ").replaceAll("\x01", "\n").replace(/\n+$/, "");
}

// quotedWords(src): the guards' word text — a quoted word with no space is that word (`-c "core.hooksPath=x"`), other
// quoted text is dropped; newlines are \x01.
export function quotedWords(src: string): string {
  return src
    .replaceAll("\n", "\x01")
    .replace(/'([^' \t\n\v\f\r]*)'/g, "$1")
    .replace(/"([^" \t\n\v\f\r]*)"/g, "$1")
    .replace(/'[^']*'/g, "")
    .replace(/"[^"]*"/g, "");
}

// WRAPPED_RE: a shell -c payload (sh -c, bash -lc, zsh -ec, cmd /c, powershell -Command, pwsh -c) or eval: code whose
// quoted content the guards scan too. Test it per line (grepE).
export const WRAPPED_RE =
  /(^|[^A-Za-z0-9_.-])((ba|z|da|k)?sh\s+(-[A-Za-z0-9]+\s+)*-[A-Za-z0-9]*c|eval|cmd(\.exe)?\s+\/\/?[ck]|(powershell|pwsh)(\.exe)?\s+(-[A-Za-z0-9]+\s+)*-c(ommand)?)(\s|$)/i;

// shellPayloads(cmd): the raw text of each sh/bash/zsh/dash/ksh -c payload ('…' as written, "…" with its \" \\ \$ \`
// escapes undone). shortcut: an unquoted or $VAR payload is not read.
export function shellPayloads(cmd: string): string[] {
  const re =
    /(^|[^A-Za-z0-9_.-])(\/[^\s]*\/)?(ba|z|da|k)?sh\s+(-[-A-Za-z0-9]+\s+)*-[A-Za-z0-9]*c[A-Za-z0-9]*\s+('([^']*)'|"(([^"\\]|\\.)*)")/;
  const out: string[] = [];
  let s = cmd;
  for (let m = re.exec(s); m; m = re.exec(s)) {
    if (m[5].startsWith("'")) out.push(m[6]);
    else
      out.push(
        m[7].replaceAll("\\\\", "\x04").replaceAll('\\"', '"').replaceAll("\\$", "$").replaceAll("\\`", "`").replaceAll("\x04", "\\"),
      );
    s = s.slice(s.indexOf(m[0]) + m[0].length);
  }
  return out;
}

// skipWrappers(w, k): the index of the command word after NAME=value words, command/exec/time/nohup, shell keywords,
// env (and its options; -C/--chdir makes the dir unknown), nice and timeout (and their options); chdir: env -C seen.
export function skipWrappers(w: string[], k = 0): { k: number; chdir: boolean } {
  let chdir = false;
  while (k < w.length) {
    const x = w[k];
    if (/^[A-Za-z_][\s\S]*=/.test(x) || /^(command|exec|time|nohup|if|elif|while|until|then|do|else|[{}!])$/.test(x)) {
      k++;
      if (/^-[pla]$/.test(w[k] ?? "")) {
        if (w[k] === "-a") k++;
        k++;
      }
    } else if (x === "env") {
      k++;
      while ((w[k] ?? "").startsWith("-")) {
        const o = w[k];
        if (o === "-u" || o === "--unset") k += 2;
        else if (o.startsWith("-C") || o.startsWith("--chdir")) {
          chdir = true;
          if (o === "-C" || o === "--chdir") k++;
          k++;
        } else k++;
      }
    } else if (x === "nice") {
      k++;
      if (w[k] === "-n") k += 2;
      if (/^(-[0-9]+|--adjustment=[\s\S]*)$/.test(w[k] ?? "")) k++;
    } else if (x === "timeout") {
      k++;
      while ((w[k] ?? "").startsWith("-")) k += /^(-s|-k|--signal|--kill-after)$/.test(w[k]) ? 2 : 1;
      k++;
    } else break;
  }
  return { k, chdir };
}

// gitArgs(w, k, dir, resolve): reads `git` at w[k] and its global options: -C <dir> (resolve(dir, from); a $(...) or
// quoted dir is "$DIR"), -c/--namespace <v>, --git-dir/--work-tree ("$GIT_DIR"). sub: the subcommand ("" when none);
// i: its index.
export function gitArgs(
  w: string[],
  k: number,
  dir: string,
  resolve: (p: string, from: string) => string,
): { sub: string; i: number; dir: string } {
  let i: number;
  for (i = k + 1; i < w.length; i++) {
    const a = w[i];
    if (a === "-C") {
      const p = w[++i] ?? "";
      dir = p === "" || p.includes(CS) || p.includes(Q) ? "$DIR" : resolve(p.replaceAll(SP, " "), dir);
    } else if (a === "-c" || a === "--namespace") i++;
    else if (a === "--git-dir" || a === "--work-tree") {
      i++;
      dir = "$GIT_DIR";
    } else if (a.startsWith("--git-dir=") || a.startsWith("--work-tree=")) dir = "$GIT_DIR";
    else if (a.startsWith("-")) continue;
    else return { sub: a, i, dir };
  }
  return { sub: "", i, dir };
}

// GIT_RE: `git` (any case, .exe: isGit) plus its global options (-C <dir>, -c <k=v>, --no-pager, --git-dir[=]<dir>),
// then the subcommand follows; a RegExp source to build the guards' git patterns from (test per line, grepE). Each
// word reads one way only (an option starts -x or --x, an option's value never starts with -): an ambiguous reading
// backtracks exponentially and the hook times out, failing open.
export const GIT_RE =
  String.raw`(?i:git(?:\.exe)?)(\s+(-[Cc]\s+[^-\s;&|][^\s;&|]*|--(git-dir|work-tree|namespace)\s+[^-\s;&|][^\s;&|]*|--?[A-Za-z0-9][A-Za-z0-9-]*(=[^\s;&|]*)?))*\s+`;

// isGit(word): the command word runs git: its basename, lowercased and without a trailing .exe, is git (Windows and
// macOS file systems ignore case).
export const isGit = (w: string): boolean => /^git(\.exe)?$/i.test(w.slice(w.lastIndexOf("/") + 1));

// prefixRe(prefix): a RegExp source for a config command prefix, on word boundaries, any spaces between words.
export function prefixRe(prefix: string): string {
  let re = prefix.replace(/[\][\\.*^$+?(){}|]/g, "\\$&").replace(/[ \t\n\v\f\r]+/g, "\\s+");
  if (/^[A-Za-z0-9_]/.test(prefix)) re = `\\b${re}`;
  if (/[A-Za-z0-9_]$/.test(prefix)) re = `${re}\\b`;
  return re;
}

// ATTRIBUTION_RE / attributed(text): a line (also after a quote, a literal \n or a --trailer option) opening with a
// Co-authored-by: trailer or a "Generated with" line.
export const ATTRIBUTION_RE = /^[^A-Za-z0-9]*(co-authored-by[:=]|generated\s+with\s)/i;
export const attributed = (s: string): boolean =>
  grepE(s.replaceAll("\\n", "\n").replace(/["'`]/g, "\n").replace(/--trailer[= ]+/g, "\n"), ATTRIBUTION_RE);

// ---------------------------------------------------------------- paths

// readlinkF(p): `readlink -f` — every symlink resolved; the last component may be missing. Takes and gives normpath()
// form (/c/x on Windows).
export function readlinkF(p: string): string | undefined {
  const r = readlinkNative(fsPath(p));
  return r === undefined || process.platform !== "win32" ? r : normpath(r);
}
function readlinkNative(p: string, depth = 0): string | undefined {
  try {
    return fs.realpathSync(p);
  } catch {
    // missing or a dangling link: resolve the parent, then the last component by hand
  }
  if (depth > 40) return undefined;
  let dir: string;
  try {
    dir = fs.realpathSync(path.dirname(path.resolve(p)));
  } catch {
    return undefined;
  }
  const full = path.join(dir, path.basename(p));
  let target: string;
  try {
    target = fs.readlinkSync(full);
  } catch {
    return full;
  }
  return readlinkNative(path.resolve(dir, target), depth + 1);
}

// realpath(p): ak_realpath — ".." taken off by name, then the symlinks of the longest existing prefix followed. A
// relative path reads from /, as the bash original.
export function realpath(p: string): string | undefined {
  let out = "";
  for (const seg of p.split("/")) {
    if (seg === "" || seg === ".") continue;
    if (seg === "..") out = out.slice(0, Math.max(0, out.lastIndexOf("/")));
    else out = `${out}/${seg}`;
  }
  let q = out || "/";
  let rest = "";
  const exists = (x: string) => {
    try {
      fs.lstatSync(fsPath(x));
      return true;
    } catch {
      return false;
    }
  };
  while (q !== "/" && !exists(q)) {
    rest = `/${q.slice(q.lastIndexOf("/") + 1)}${rest}`;
    q = q.slice(0, q.lastIndexOf("/")) || "/";
  }
  const r = readlinkF(q);
  return r === undefined ? undefined : r.replace(/\/$/, "") + rest;
}

// under(p, root): p lies strictly inside root.
export const under = (p: string, root: string): boolean => root !== "" && p.startsWith(`${root}/`) && p.length > root.length + 1;

// scratch(p, project): ak_scratch — an absolute path, or @TMP@/... (a fresh mktemp dir, no ".."), in a temp dir and
// outside <project>: Claude Code's temp root (${CLAUDE_CODE_TMPDIR:-/tmp}/claude-<uid>) or a per-user $TMPDIR (a shared
// /tmp is not one). shortcut: uid 0 where the OS has none (Windows); Task 2 decides Windows temp roots.
export function scratch(p: string, project: string): boolean {
  const u = `claude-${process.getuid?.() ?? 0}`;
  if (p.startsWith(TMP)) return !`/${p.slice(TMP.length)}/`.includes("/../");
  if (!p.startsWith("/")) return false;
  const r = realpath(p);
  if (r === undefined) return false;
  if (project) {
    const o = realpath(project);
    if (o !== undefined && (r === o || r.startsWith(`${o}/`))) return false;
  }
  let t = readlinkF(`${process.env.CLAUDE_CODE_TMPDIR || "/tmp"}/${u}`);
  if (t !== undefined && under(r, t)) return true;
  t = readlinkF(process.env.TMPDIR || "/");
  if (t === undefined) return false;
  if (["/", "/tmp", "/var/tmp", "/private/tmp"].includes(t)) t = `${t}/${u}`;
  return under(r, t);
}

// ---------------------------------------------------------------- processes
// Linux reads /proc and ss; macOS has no /proc, so lsof and ps; Windows ("win") netstat, PowerShell and Node's own
// process.kill (alive() works on Windows pids). Windows shows no other process's cwd or environment without native
// code, so there cwds() is undefined (unknown) and ownPid() false, as the bash hooks answered on Windows.
// AK_PROC_SOURCE=proc|lsof|win|none forces a path, so Linux fixtures cover the macOS and Windows code.

export function procSource(): "proc" | "lsof" | "win" | "none" {
  const f = process.env.AK_PROC_SOURCE;
  if (f === "proc" || f === "lsof" || f === "win" || f === "none") return f;
  if (process.platform === "win32") return "win";
  if (fs.existsSync("/proc/self")) return "proc";
  return onPath("lsof") ? "lsof" : "none";
}

// cwds(pid?): [pid, cwd] per visible process (or just that pid); undefined when the OS can't tell.
export function cwds(pid?: string): [string, string][] | undefined {
  const src = procSource();
  if (src === "proc") {
    let pids: string[];
    try {
      pids = pid ? [pid] : fs.readdirSync("/proc").filter((p) => /^[0-9]+$/.test(p)).sort(); // ls order
    } catch {
      return [];
    }
    const out: [string, string][] = [];
    for (const p of pids) {
      try {
        out.push([p, fs.readlinkSync(`/proc/${p}/cwd`)]);
      } catch {
        // gone or not ours to read
      }
    }
    return out;
  }
  if (src === "lsof") {
    const r = run("lsof", ["-w", ...(pid ? ["-a", "-p", pid] : []), "-d", "cwd", "-Fpn"]);
    const out: [string, string][] = [];
    let p = "";
    for (const l of r.stdout.split("\n")) {
      if (l.startsWith("p")) p = l.slice(1);
      else if (l.startsWith("n")) out.push([p, l.slice(1)]);
    }
    return out;
  }
  return undefined;
}

// ownPid(pid, session): the process carries CLAUDE_CODE_SESSION_ID=<session> in its environment (Claude Code sets it for
// every command a session runs). false where the OS can't tell (Windows) or the process is gone.
export function ownPid(pid: string, session: string): boolean {
  const s = session.replace(/[^A-Za-z0-9_-]/g, "");
  if (!s || !pid) return false;
  const src = procSource();
  if (src === "proc") {
    try {
      return fs.readFileSync(`/proc/${pid}/environ`, "latin1").split("\0").includes(`CLAUDE_CODE_SESSION_ID=${s}`);
    } catch {
      return false;
    }
  }
  if (src === "lsof") {
    let r = run("ps", ["-E", "-ww", "-o", "command=", "-p", pid]);
    if (r.status !== 0) r = run("ps", ["eww", "-o", "command=", "-p", pid]);
    return r.status === 0 && new RegExp(`(^|\\s)CLAUDE_CODE_SESSION_ID=${s}(\\s|$)`, "m").test(r.stdout);
  }
  return false;
}

// procArgs(pid): `ps -ww -p <pid> -o args=` — the process's command line; "" when it is gone. Windows: Win32_Process.
export function procArgs(pid: string): string {
  if (!/^[0-9]+$/.test(pid)) return "";
  const r =
    procSource() === "win"
      ? run("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", `(Get-CimInstance Win32_Process -Filter "ProcessId=${pid}").CommandLine`])
      : run("ps", ["-ww", "-p", pid, "-o", "args="]);
  return r.stdout.replace(/\r?\n+$/, "").replace(/\r$/, "");
}

// netstatListeners(text): [port, pid] per listening row of `netstat -ano -p TCP|TCPv6`. A listening row is told by its
// foreign address (0.0.0.0:0, [::]:0, *:*), not by the state word, which Windows translates.
export function netstatListeners(text: string): [string, string][] {
  const out: [string, string][] = [];
  for (const l of text.split(/\r?\n/)) {
    const m = /^\s*TCP\s+\S*:([0-9]+)\s+(?:\S*:0|\*:\*)\s+\S+\s+([0-9]+)\s*$/.exec(l);
    if (m) out.push([m[1], m[2]]);
  }
  return out;
}

// listeners(): [port, pid] per listening TCP socket; undefined when the OS can't tell (no /proc+ss or lsof).
export function listeners(): [string, string][] | undefined {
  const src = procSource();
  const out: [string, string][] = [];
  if (src === "proc") {
    if (!onPath("ss")) return undefined;
    for (const l of run("ss", ["-ltnpH"]).stdout.split("\n")) {
      const m = /^.*:([0-9]+) .*pid=([0-9]+).*$/.exec(l);
      if (m) out.push([m[1], m[2]]);
    }
    return out;
  }
  if (src === "lsof") {
    let p = "";
    for (const l of run("lsof", ["-w", "-nP", "-iTCP", "-sTCP:LISTEN", "-Fpn"]).stdout.split("\n")) {
      if (l.startsWith("p")) p = l.slice(1);
      else if (l.startsWith("n")) out.push([l.replace(/^[\s\S]*:/, ""), p]);
    }
    return out;
  }
  if (src === "win") {
    const v4 = run("netstat", ["-ano", "-p", "TCP"]);
    if (v4.status !== 0) return undefined;
    return [...netstatListeners(v4.stdout), ...netstatListeners(run("netstat", ["-ano", "-p", "TCPv6"]).stdout)];
  }
  return undefined;
}

// ---------------------------------------------------------------- dispatcher

const RANK: Record<string, number> = { allow: 1, ask: 2, deny: 3 };

// combine(results): several checks' results as Claude Code reads separate hooks: an exit 2 blocks (stderr
// joined); else permissionDecision deny > ask > allow (the winning reasons joined), decision "block" wins,
// additionalContext and systemMessage are joined; plain text (SessionStart context) is kept. One result is
// returned untouched, so a single check prints byte-identical output.
export function combine(results: (Result | undefined)[]): Result | undefined {
  const rs = results.filter((r): r is Result => r !== undefined && (!!r.out || !!r.err || !!r.code));
  if (rs.length <= 1) return rs[0];
  const err = rs.map((r) => r.err ?? "").join("");
  const blocked = rs.filter((r) => r.code === 2);
  if (blocked.length) return { code: 2, err: blocked.map((r) => r.err ?? "").join("") };
  const objs: Record<string, unknown>[] = [];
  let plain = "";
  for (const r of rs) {
    const s = (r.out ?? "").trim();
    if (!s) continue;
    try {
      const o: unknown = JSON.parse(s);
      if (o && typeof o === "object" && !Array.isArray(o)) {
        objs.push(o as Record<string, unknown>);
        continue;
      }
    } catch {
      // plain text: SessionStart / UserPromptSubmit context
    }
    plain += r.out;
  }
  if (!objs.length) return { out: plain, err };
  const join = (vals: unknown[]) => vals.filter((v): v is string => typeof v === "string" && v !== "").join("\n");
  const hso = objs.map((o) => (at(o, "hookSpecificOutput") ?? {}) as Record<string, unknown>);
  const out: Record<string, unknown> = {};
  const top = Math.max(0, ...hso.map((h) => RANK[String(h.permissionDecision)] ?? 0));
  const spec: Record<string, unknown> = {};
  const event = hso.map((h) => h.hookEventName).find((e) => typeof e === "string");
  if (event) spec.hookEventName = event;
  if (top) {
    const win = hso.filter((h) => RANK[String(h.permissionDecision)] === top);
    spec.permissionDecision = win[0].permissionDecision;
    spec.permissionDecisionReason = join(win.map((h) => h.permissionDecisionReason));
  }
  const ctx = join([...hso.map((h) => h.additionalContext), plain.replace(/\n+$/, "")]);
  if (ctx) spec.additionalContext = ctx;
  if (Object.keys(spec).length > (event ? 1 : 0)) out.hookSpecificOutput = spec;
  const blocks = objs.filter((o) => o.decision === "block");
  if (blocks.length) Object.assign(out, { decision: "block", reason: join(blocks.map((o) => o.reason)) });
  const shown = join(objs.map((o) => o.systemMessage));
  if (shown) out.systemMessage = shown;
  return { out: pretty(out), err };
}

function readStdin(): string {
  try {
    return fs.readFileSync(0, "utf8");
  } catch {
    return ""; // no stdin (closed, a TTY on some systems): an empty payload
  }
}

// runHooks(checks): `main.js <event> [<check> ...]` — reads stdin once, runs the named checks (none named:
// every check registered for the event, in hooks.json order) in-process and prints their combined result.
// A check that throws fails open: a one-line note on stderr, exit 0.
export function runHooks(checks: Record<string, CheckEntry>): void {
  const [event = "", ...named] = process.argv.slice(2);
  const names = named.length ? named : Object.keys(checks).filter((n) => checks[n].events.includes(event));
  const raw = readStdin();
  let payload: Payload = {};
  try {
    const v: unknown = JSON.parse(raw);
    if (v && typeof v === "object" && !Array.isArray(v)) payload = v as Payload;
  } catch {
    // not JSON: every field reads empty, as jq's failed reads did
  }
  const results = names.map((n): Result | undefined => {
    const c = checks[n];
    if (!c) return { err: `[agent-kit hook] unknown check: ${n}\n` };
    try {
      return c.run(payload);
    } catch (e) {
      return { err: `[agent-kit hook] ${n}: ${e instanceof Error ? e.message : String(e)}\n` };
    }
  });
  const r = combine(results);
  if (r?.out) process.stdout.write(r.out);
  if (r?.err) process.stderr.write(r.err);
  process.exitCode = r?.code ?? 0;
}
