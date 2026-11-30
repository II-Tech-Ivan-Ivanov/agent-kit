// Lists the files a change touched that no task names: each path of `git diff --name-only <base> [<head>]` (no
// <head>: the working tree, untracked files included) that no Create/Modify/Delete line of tasks.md names, no
// --scope glob matches and that is not inside the change folder holding tasks.md. No model tokens.
// Exit 0: nothing unplanned; 1: the files, one per line; 2: usage or git error.
import * as path from "node:path";
import { git, run } from "../lib.ts";
import { fileLine, filePath, pathGlobRe, taskLine } from "./_spec-common.ts";
import { fail, isFile, lines, out, print, real, warn } from "./_spec-io.ts";

const usage = (): never =>
  fail(
    `Usage: ak-unplanned-files [-C <dir>] [--task <id>[,<id>...]]... [--scope <glob>]... <tasks.md> <base> [<head>]

  -C <dir>       the git worktree to diff (default: the current directory)
  --task <ids>   count only these tasks' Create/Modify/Delete lines (default: every task)
  --scope <glob> a file matching it is planned too (a seat's scope; ** spans folders, * and ? do not)`,
    2,
  );

const args = process.argv.slice(2);
let dir = ".";
let want = "";
const scopes: RegExp[] = [];
while (args.length && args[0].startsWith("-")) {
  const [o, v] = args;
  if (o === "-h" || o === "--help") usage();
  if (o !== "-C" && o !== "--task" && o !== "--scope") {
    warn(`ak-unplanned-files: unknown option ${o}\n`);
    usage();
  }
  if (args.length < 2) usage();
  if (o === "-C") dir = v;
  else if (o === "--task") want += `,${v}`;
  else scopes.push(new RegExp(pathGlobRe(v)));
  args.splice(0, 2);
}
if (args.length < 2 || args.length > 3) usage();
const [tasks, base, head = ""] = args;
if (!isFile(tasks)) fail(`ak-unplanned-files: no file ${tasks}`, 2);
const t = out(["rev-parse", "--show-toplevel"], dir); // no such dir: git does not start
if (!t.ok) fail(`ak-unplanned-files: ${dir} is not a git worktree`, 2);
const top = real(t.s);
// <base> and <head> can come from .change.yaml (a branch under review): never an option, always a commit
for (const r of head ? [base, head] : [base]) {
  if (r.startsWith("-")) fail(`ak-unplanned-files: bad revision ${r}`, 2);
  if (git(["-C", top, "rev-parse", "-q", "--verify", `${r}^{commit}`]).status !== 0) fail(`ak-unplanned-files: no commit ${r}`, 2);
}

// The change folder (parent of 5-implementation/) relative to the repo root; its own files are never unplanned.
let change = real(path.join(path.dirname(tasks), ".."));
change = change.startsWith(`${top}/`) ? `${change.slice(top.length + 1)}/` : "";

// Paths the (selected) tasks name: `- Create|Modify|Delete <path>` lines under a task line.
want += ",";
const planned = new Set<string>();
let id = "";
for (const l of lines(tasks)) {
  if (taskLine(l)) id = /T[0-9]+/.exec(l)![0];
  else if (fileLine(l) && id && (want === "," || want.includes(`,${id},`))) {
    const p = filePath(l);
    if (p && !p.startsWith("[")) planned.add(p);
  }
}

const diff = (a: string[]): string => {
  const r = run("git", ["-c", "core.quotePath=false", "-C", top, ...a]);
  warn(r.stderr);
  if (r.status !== 0) process.exit(2);
  return r.stdout;
};
let changed = diff(head ? ["diff", "--name-only", base, head, "--"] : ["diff", "--name-only", base, "--"]);
if (!head) changed += `\n${diff(["ls-files", "--others", "--exclude-standard"])}`;

let found = 0;
for (const f of [...new Set(changed.split("\n"))].sort()) {
  if (!f || (change && f.startsWith(change)) || planned.has(f) || scopes.some((re) => re.test(f))) continue;
  print(`${f}\n`);
  found = 1;
}
process.exitCode = found;
