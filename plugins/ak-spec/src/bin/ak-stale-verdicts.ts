// Usage: ak-stale-verdicts <CHANGE_DIR>
// Which verdicts of 6-verification/verification.md still count at HEAD (/spec.implement Phase 8), no model tokens.
// Candidates: the newest bullet under ## Gate runs tagged full (`- <step> · full · …`) and every bullet under ## Exit.
// One line each:
//   current|stale|unknown <file>:<line> <sha>
// and `missing <file>:<## Gate runs line> full` when no gate run is tagged full (a full run must still be made).
// current: its Checked: <sha> is a commit and nothing outside the change folder changed since; stale: something did;
// unknown: no Checked: sha, or not a commit in this clone. Exit 0: all current; 1: any other; 2: usage or no file.
import { atHead } from "./_spec-common.ts";
import { fail, isDir, isFile, lines, out, print, real } from "./_spec-io.ts";

const args = process.argv.slice(2);
if (args.length !== 1 || !isDir(args[0])) fail("Usage: ak-stale-verdicts <CHANGE_DIR>", 2);
const dir = real(args[0]);
const f = `${dir}/6-verification/verification.md`;
if (!isFile(f)) fail(`ak-stale-verdicts: no ${f}`, 2);
const t = out(["-C", dir, "rev-parse", "--show-toplevel"]);
if (!t.ok) fail(`ak-stale-verdicts: ${args[0]} is not in a git repository`, 2);
const top = real(t.s);
const rel = dir.startsWith(`${top}/`) ? dir.slice(top.length + 1) : dir;

// the Checked: sha of a line (7+ hex digits), else ""
const sha = (l: string): string => {
  const m = /Checked:\s*`?[0-9a-fA-F]+/.exec(l);
  const s = m ? m[0].replace(/^Checked:\s*`?/, "") : "";
  return s.length >= 7 ? s : "";
};
const cands: [number, string][] = [];
let sec = "";
let gate: [number, string] | undefined;
let gateHead = 0;
lines(f).forEach((l, i) => {
  if (l.startsWith("## ")) {
    sec = l.startsWith("## Gate runs") ? "g" : l.startsWith("## Exit") ? "e" : "";
    if (sec === "g") gateHead = i + 1;
  } else if (sec && /^\s*-/.test(l)) {
    if (sec === "g") {
      if (/·\s*full\s*·/.test(l)) gate = [i + 1, sha(l)];
    } else cands.push([i + 1, sha(l)]);
  }
});
if (gate) cands.push(gate);

let rc = 0;
if (!gate) {
  rc = 1;
  print(`missing ${rel}/6-verification/verification.md:${gateHead || 1} full\n`);
}
for (const [n, s] of cands) {
  const st = !s || out(["-C", top, "cat-file", "-t", s]).s !== "commit" ? "unknown" : atHead(top, rel, s) ? "current" : "stale";
  if (st !== "current") rc = 1;
  print(`${st} ${rel}/6-verification/verification.md:${n} ${s || "-"}\n`);
}
process.exitCode = rc;
