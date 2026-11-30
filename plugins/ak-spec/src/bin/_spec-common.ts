// Imported by the ak-spec bins: kit config, .change.yaml keys, the worktrees root, the
// development branch, local config links, path globs and the tasks.md line readers.
import * as fs from "node:fs";
import * as path from "node:path";
import { at, devFallback, git, unattendedGit } from "../lib.ts";

unattendedGit(); // git runs unattended here (skills): fail instead of waiting on a credential prompt

// kitConfig(root): config.json with config.local.json merged over it (objects deep-merge, arrays and scalars replace);
// either file alone counts. undefined: no file or bad JSON.
export function kitConfig(root: string): unknown {
  let merged: unknown = {};
  let any = false;
  for (const f of [".agent-kit/config.json", ".agent-kit/config.local.json"]) {
    const p = path.join(root, f);
    let v: unknown;
    try {
      if (!fs.statSync(p).isFile()) continue;
      v = JSON.parse(fs.readFileSync(p, "utf8"));
    } catch (e) {
      if ((e as NodeJS.ErrnoException).code === "ENOENT") continue;
      return undefined;
    }
    any = true;
    v = v ?? {};
    if (!isObj(v) || !isObj(merged)) return undefined; // jq's * errors on a non-object
    merged = deepMerge(merged, v);
  }
  return any ? merged : undefined;
}
const isObj = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v);
function deepMerge(a: unknown, b: unknown): unknown {
  if (!isObj(a) || !isObj(b)) return b;
  const o: Record<string, unknown> = { ...a };
  for (const [k, v] of Object.entries(b)) o[k] = k in o ? deepMerge(o[k], v) : v;
  return o;
}

// kitString(root, ...keys): kit_config <root> '.<keys> // empty | strings' — a string value, else "".
export function kitString(root: string, ...keys: string[]): string {
  const v = at(kitConfig(root), ...keys);
  return typeof v === "string" ? v : "";
}

// changeKey(dir, key): a top-level .change.yaml value; quotes, a space-led # comment, CR and trailing spaces stripped.
export function changeKey(dir: string, key: string): string {
  let text: string;
  try {
    text = fs.readFileSync(path.join(dir, ".change.yaml"), "utf8");
  } catch {
    return "";
  }
  const re = new RegExp(`^${key}:[ \\t\\n\\v\\f\\r]*`);
  const line = text.split("\n").find((l) => re.test(l));
  if (line === undefined) return "";
  return line
    .replace(re, "")
    .replace(/[ \t\v\f\r]+#.*$/s, "") // s: sed's . matches a CR too
    .replace(/["'\r]/g, "")
    .replace(/[ \t\v\f\r]*$/, "");
}

// worktreesRoot(root): worktrees.root from the kit config (default .claude/worktrees), absolute.
export function worktreesRoot(root: string): string {
  const v = kitString(root, "worktrees", "root") || ".claude/worktrees";
  return path.isAbsolute(v) ? v : `${root}/${v}`;
}

// devBranch(root): branchStrategy.development, else origin/HEAD, else the first protectedBranches name (a glob names
// no branch), else main (as ak-git reads it).
export function devBranch(root: string): string {
  let d = kitString(root, "branchStrategy", "development");
  if (!d) d = git(["-C", root, "symbolic-ref", "--short", "-q", "refs/remotes/origin/HEAD"]).stdout.replace(/\n+$/, "");
  if (!d) d = devFallback(kitConfig(root)) ?? "";
  d = d.replace(/^origin\//, "");
  return d || "main";
}

// linkLocalConfig(primary, wt): symlink the primary checkout's gitignored local config files into a new worktree; a path
// the worktree already has (file or link) or does not ignore is left alone.
export function linkLocalConfig(primary: string, wt: string): void {
  for (const f of [".claude/settings.local.json", ".agent-kit/config.local.json"]) {
    let skip = false;
    try {
      skip = !fs.statSync(path.join(primary, f)).isFile();
    } catch {
      skip = true;
    }
    if (skip || fs.existsSync(path.join(wt, f)) || isLink(path.join(wt, f))) continue;
    if (git(["-C", wt, "check-ignore", "-q", f]).status !== 0) continue;
    try {
      fs.mkdirSync(path.dirname(path.join(wt, f)), { recursive: true });
      fs.symlinkSync(path.join(primary, f), path.join(wt, f));
    } catch {
      process.stderr.write(`warn: could not link ${f} into ${wt}\n`);
    }
  }
}
const isLink = (p: string): boolean => {
  try {
    return fs.lstatSync(p).isSymbolicLink();
  } catch {
    return false;
  }
};

// atHead(top, rel, sha): sha is a commit and nothing outside rel (the change folder) changed since.
export function atHead(top: string, rel: string, sha: string): boolean {
  return (
    git(["-C", top, "cat-file", "-t", sha]).stdout.trim() === "commit" &&
    git(["-C", top, "diff", "--quiet", sha, "HEAD", "--", ".", `:(exclude)${rel}`]).status === 0
  );
}

// pathGlobRe(glob): glob_re — an anchored regex source for a repo-relative path (** spans folders, * and ? do not).
export function pathGlobRe(g: string): string {
  let re = "";
  for (let i = 0; i < g.length; i++) {
    const c = g[i];
    if (c === "*") {
      if (g[i + 1] !== "*") re += "[^/]*";
      else if (g[i + 2] === "/") {
        re += "(.*/)?";
        i += 2;
      } else {
        re += ".*";
        i += 1;
      }
    } else if (c === "?") re += "[^/]";
    else if (".[]\\^$+(){}|".includes(c)) re += `\\${c}`;
    else re += c;
  }
  return `^${re}$`;
}

// tasks.md readers (TASKS_LIB): closed() a struck line that says dropped or moved to; taskLine() a `- [ ] T<NNN>` line
// (also `*`, ticked or struck ~~T<NNN>); fileLine() a Create/Modify/Delete line; filePath() its path (backticked, else
// the first word).
export const closed = (l: string): boolean => /~~[^~]+~~/.test(l) && /(^|[^A-Za-z])([Dd]ropped|[Mm]oved to)([^A-Za-z]|$)/.test(l);
export const taskLine = (l: string): boolean => /^\s*[-*]\s+\[[ xX]\]\s+(~~)?T[0-9]+([^A-Za-z0-9]|$)/.test(l);
export const fileLine = (l: string): boolean => /^\s*[-*]\s+(Create|Modify|Delete)[\s:]/.test(l);
export function filePath(line: string): string {
  const m = /`[^`]+`/.exec(line);
  const p = m ? m[0].slice(1, -1) : line.replace(/^\s*[-*]\s+[A-Za-z]+[\s:]+/, "").split(/\s+/)[0];
  return p.replace(/^\.\//, "").replace(/[.,;]$/, "");
}
