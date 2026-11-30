// Usage: ak-verify-inputs <CHANGE_DIR> <out dir>
// The acceptance check's inputs (/spec.verify, /spec.implement 7a and 7d), no model tokens. Writes into <out dir>:
// diff.patch (base..HEAD outside the change folder), freeze.patch (1-requirements/ and 4-alignment/, only when the base
// is the .change.yaml baseline:) and unplanned.txt (ak-unplanned-files, or "no tasks.md"). The base is baseline:,
// else the merge-base with origin/<development branch>. The check-all log is the newest ## Gate runs line of
// 6-verification/verification.md with a Checked: <sha> and a log: <path> that exists. Prints one JSON object:
// {head, base, base_source, freeze_checked, log, log_sha, log_counts_at_head, dirty}. Exit 2 on a usage or git error.
import * as fs from "node:fs";
import * as path from "node:path";
import { fileURLToPath } from "node:url";
import { compact, git, runBin } from "../lib.ts";
import { atHead, changeKey, devBranch } from "./_spec-common.ts";
import { fail, isDir, isFile, lines, loud, out, primaryRoot, print, real, warn } from "./_spec-io.ts";

const die = (m: string): never => fail(`ak-verify-inputs: ${m}`, 2);
const args = process.argv.slice(2);
if (args.length !== 2 || !isDir(args[0])) die("usage: ak-verify-inputs <CHANGE_DIR> <out dir>");
const dir = real(args[0]);
const t = out(["-C", dir, "rev-parse", "--show-toplevel"]);
if (!t.ok) die(`${args[0]} is not in a git repository`);
const top = real(t.s);
if (!dir.startsWith(`${top}/`)) die(`${args[0]} is the repository root, not a change folder`);
const rel = dir.slice(top.length + 1);
if (!isFile(`${dir}/1-requirements/user-stories.md`)) die(`no 1-requirements/user-stories.md in ${args[0]}: nothing to verify`);
try {
  fs.mkdirSync(args[1], { recursive: true });
} catch {
  die(`cannot create ${args[1]}`);
}
const o = real(args[1]);
const h = out(["-C", top, "rev-parse", "HEAD"]);
if (!h.ok) die("no commit at HEAD");

let base = changeKey(dir, "baseline");
let bs = "baseline";
if (base) {
  if (base.startsWith("-")) die(`bad baseline: ${base}`);
  if (git(["-C", top, "rev-parse", "-q", "--verify", `${base}^{commit}`]).status !== 0) die(`baseline: ${base} is not a commit in this clone`);
} else {
  bs = "merge-base";
  const dev = devBranch(primaryRoot(top));
  const m = out(["-C", top, "merge-base", `origin/${dev}`, "HEAD"]);
  if (!m.ok) die(`git merge-base origin/${dev} HEAD failed: no base`);
  base = m.s;
}

if (!loud(["-C", top, "diff", `${base}..HEAD`, "--", ".", `:(exclude)${rel}`], `${o}/diff.patch`)) die("git diff failed");
fs.rmSync(`${o}/freeze.patch`, { force: true });
const freeze = bs === "baseline"; // without a baseline the spec may have been written on this branch
if (freeze && !loud(["-C", top, "diff", `${base}..HEAD`, "--", `${rel}/1-requirements/`, `${rel}/4-alignment/`], `${o}/freeze.patch`))
  die("git diff failed");
const tasks = `${dir}/5-implementation/tasks.md`;
if (isFile(tasks)) {
  const bin = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../bin/ak-unplanned-files");
  const r = runBin(bin, ["-C", top, tasks, base, "HEAD"]);
  fs.writeFileSync(`${o}/unplanned.txt`, r.stdout);
  warn(r.stderr);
  if (r.status === null || r.status > 1) die("ak-unplanned-files failed");
} else fs.writeFileSync(`${o}/unplanned.txt`, "no tasks.md\n");

// the newest Gate runs line with a sha and a log that still exists (a relative log path is from the repository root)
let log = "";
let logSha = "";
let g = false;
for (const l of lines(`${dir}/6-verification/verification.md`)) {
  if (l.startsWith("## ")) {
    g = l.startsWith("## Gate runs");
    continue;
  }
  const m = /Checked:\s*`?[0-9a-fA-F]+/.exec(l);
  if (!g || !/^\s*-/.test(l) || !m) continue;
  const s = m[0].replace(/^Checked:\s*`?/, "");
  const lm = /log:\s*/.exec(l);
  if (s.length < 7 || !lm) continue;
  const p = l
    .slice(lm.index + lm[0].length)
    .replace(/\s+·.*$/, "")
    .replaceAll("`", "")
    .replace(/\s+$/, "");
  if (p && isFile(path.isAbsolute(p) ? p : `${top}/${p}`)) [log, logSha] = [p, s];
}
const counts = logSha !== "" && atHead(top, rel, logSha);
const dirty = out(["-C", top, "status", "--porcelain", "--", ".", `:(exclude)${rel}`]).s !== "";

print(
  compact({ head: h.s, base, base_source: bs, freeze_checked: freeze, log, log_sha: logSha, log_counts_at_head: counts, dirty }),
);
