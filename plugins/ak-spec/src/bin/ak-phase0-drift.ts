// Usage: ak-phase0-drift
// Read-only, no model tokens (/spec.from-code refresh steps 1-3): per epic of the phase whose phase.md says
// source: code, which of its cited files (the - **Location**: lines of evidence.md) changed since read-at:, and which
// ids its folder edited since the epic was added. One line per epic, tab-separated:
//   holds    <epic folder>
//   touched  <epic folder>  files: <a,b>  edited: <ids>
// Exit 0; 2: no phase 0, or read-at: is not a commit in this clone.
import { run } from "../lib.ts";
import { fail, isFile, lines, out, print, subdirs, warn } from "./_spec-io.ts";

if (process.argv.length > 2) fail("Usage: ak-phase0-drift   (run in the repository)", 2);
const t = out(["rev-parse", "--show-toplevel"]);
if (!t.ok) fail("ak-phase0-drift: not in a git repository", 2);
process.chdir(t.s);

// front(file, key): a front-matter value, CR, quotes and a trailing comment stripped
function front(file: string, key: string): string {
  const ls = lines(file);
  if (ls[0] !== "---") return "";
  for (const l of ls.slice(1)) {
    if (l === "---") break;
    if (l.startsWith(`${key}:`)) return l.slice(key.length + 1).replace(/\s*#.*$/, "").replace(/["'\s]/g, "");
  }
  return "";
}
const uniq = (a: string[]): string[] => [...new Set(a)].sort();
// git(args): stdout, its stderr shown; exit 2 when it fails
function git(args: string[]): string {
  const r = run("git", args);
  warn(r.stderr);
  if (r.status !== 0) process.exit(2);
  return r.stdout;
}

let found = false;
for (const ph of subdirs("docs/phases")) {
  const pm = `${ph}/phase.md`;
  if (!isFile(pm) || front(pm, "source") !== "code") continue;
  found = true;
  const at = front(pm, "read-at");
  if (out(["cat-file", "-t", at]).s !== "commit") fail(`ak-phase0-drift: read-at ${at || "(none)"} of ${pm} is not a commit in this clone`, 2);
  // --no-renames: a cited file moved away is listed under its old path too
  const changed = new Set(git(["-c", "core.quotePath=false", "diff", "--no-renames", "--name-only", `${at}..HEAD`, "--"]).split("\n"));
  for (const e of subdirs(ph)) {
    if (!isFile(`${e}/requirements.md`)) continue;
    // path:line runs as ak-check-citations reads them
    const cited = uniq(
      lines(`${e}/evidence.md`)
        .map((l) => /^\s*[-*]\s*\*\*Location\*\*:\s*(.*)$/s.exec(l)?.[1].replaceAll("\r", ""))
        .flatMap((l) => (l ? (l.match(/[^`\s,:]+:[0-9]+(-[0-9]+)?/g) ?? []) : []))
        .map((c) => c.replace(/:[0-9]+(-[0-9]+)?$/, "")),
    );
    const touched = cited.filter((c) => changed.has(c)).join(",");
    if (!touched) {
      print(`holds\t${e}\n`);
      continue;
    }
    const first = out(["log", "--diff-filter=A", "--format=%H", "--", `${e}/requirements.md`]).s.split("\n").pop();
    const ids = first
      ? uniq(
          out(["diff", `${first}..HEAD`, "--", e])
            .s.split("\n")
            .filter((l) => /^[+-]/.test(l) && !/^(\+\+\+|---) ([ab]\/|\/dev\/null)/.test(l))
            .flatMap((l) => l.match(/(HR|US|AC|EC)-[0-9]+(\.[0-9]+)?/g) ?? []),
        ).join(" ")
      : "";
    print(`touched\t${e}\tfiles: ${touched}\tedited: ${ids}\n`);
  }
}
if (!found) fail("ak-phase0-drift: no phase 0 (no docs/phases/*/phase.md with source: code); /spec.from-code writes it", 2);
