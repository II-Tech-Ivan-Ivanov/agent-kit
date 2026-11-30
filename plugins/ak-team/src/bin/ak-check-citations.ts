// Mechanical check of architect findings files (the teams/architect-team/architect-findings.md shape), run before
// anyone reads them: each `### Finding` under `## Findings` cites `path:line` or `path:start-end` in its Location
// line, every cited path exists under the root, every line is inside the file, and the Evidence snippet (the first
// `…` span of its line, or a ``…`` span holding a backtick, whitespace-normalized) is found in a cited file. Headings
// inside a code fence do not count; an unclosed fence fails, and so do `### Finding` headings in a file with no
// `## Findings` section. No model tokens.
// `--list` checks nothing: it prints one tab-separated row per finding (findings file, heading line, title, Location,
// Severity lower-cased, normalized Evidence, the `{#…}` anchor or empty), the rows /tech.audit's fix queue is built from.
// `--dups` checks nothing: per pair of findings whose first cited path is the same and where one lower-cased Evidence
// contains the other, it prints `<fileA>\t<lineA>\t<fileB>\t<lineB>` (/tech.audit's dedup candidates).
// Exit 0: every citation holds (with --list/--dups: every file reads); 1: one FAIL line per broken citation; 2: usage.
import * as fs from "node:fs";

const say = (fd: number, s: string): void => void fs.writeSync(fd, s);
const usage = (): never => {
  say(2, "Usage: ak-check-citations [--root <repo root>] [--list | --dups] <findings.md>...\n");
  process.exit(2);
};
const args = process.argv.slice(2);
let root = ".";
let list = false;
let dups = false;
for (;;) {
  if (args[0] === "--root") {
    if (args.length < 2) usage();
    root = args[1];
    args.splice(0, 2);
  } else if (args[0] === "--list") {
    list = true;
    args.shift();
  } else if (args[0] === "--dups") {
    list = dups = true;
    args.shift();
  } else break;
}
if (args.length < 1) usage();
if (!fs.statSync(root, { throwIfNoEntry: false })?.isDirectory()) {
  say(2, `ak-check-citations: no folder ${root}\n`);
  process.exit(2);
}

const isFile = (p: string): boolean => fs.statSync(p, { throwIfNoEntry: false })?.isFile() ?? false;
// norm(s): each line's whitespace runs squeezed to one space, the line trimmed (sed, line by line).
const norm = (s: string): string => s.split("\n").map((l) => l.replace(/\s+/g, " ").replace(/^ /, "").replace(/ $/, "")).join("\n");
// unwrap(cite): the cite's path: a link, parenthesis or bold around a cite is dropped; a real (group)/ path exists as written.
function unwrap(cite: string): string {
  let p = cite.slice(0, cite.lastIndexOf(":"));
  while (!isFile(`${root}/${p}`) && /^[[(*"'<]/.test(p)) p = p.slice(1);
  return p;
}
// Any run without backtick, space, comma or colon before :line, so `pages/[id].vue:5` and `app/(g)/p.ts:2` count.
const CITE = /[^`\s,:]+:[0-9]+(-[0-9]+)?/g;

interface Rec { at: string; title: string; loc: string; ev: string; sev: string; flag: string; anc: string }
// records(text): one record per finding (heading line, title, Location line, Evidence, Severity, anchor); a record with
// a flag (fence, nosec) is a file-level failure, not a finding.
function records(text: string): Rec[] {
  const lines = text.split("\n");
  if (lines[lines.length - 1] === "") lines.pop();
  const out: Rec[] = [];
  let cur: Rec | undefined;
  let fence = false;
  let fch = "";
  let flen = 0;
  let fstart = 0;
  let inf = false;
  let seenF = false;
  let orphan = 0;
  const flush = (): void => {
    if (cur) out.push(cur);
    cur = undefined;
  };
  const run = (s: string, c: string): number => {
    let k = 0;
    while (s[k] === c) k++;
    return k;
  };
  lines.forEach((line, i) => {
    // A fence opens on ``` or ~~~ and closes only on a line that is a run of the same character at least as long.
    if (!fence && /^\s*(```|~~~)/.test(line)) {
      const m = line.replace(/^\s*/, "");
      fch = m[0];
      flen = run(m, fch);
      fence = true;
      fstart = i + 1;
      return;
    }
    if (fence) {
      const m = line.trim();
      const k = run(m, fch);
      if (k >= flen && k === m.length) fence = false;
      return;
    }
    if (line.startsWith("## ")) {
      flush();
      inf = line.startsWith("## Findings");
      if (inf) seenF = true;
      return;
    }
    if (inf && line.startsWith("### ")) {
      flush();
      let title = line.replace(/^### */, "");
      const a = /\{#[^}]*\}/.exec(title);
      title = title.replace(/ *\{#.*\}$/, "");
      cur = { at: String(i + 1), title, loc: "", ev: "", sev: "", flag: "", anc: a ? a[0].slice(2, -1) : "" };
      return;
    }
    if (line.startsWith("### Finding")) orphan++;
    if (!cur) return;
    const value = (): string => line.replace(/^[^:]*:\s*/, "");
    if (/^\s*- \*\*Severity\*\*:/.test(line)) cur.sev = value().replace(/\s+$/, "").toLowerCase();
    if (/^\s*- \*\*Location\*\*:/.test(line)) cur.loc = line;
    if (/^\s*- \*\*Evidence\*\*:/.test(line)) {
      const s = value();
      if (s.startsWith("``")) {
        const i = s.indexOf("``", 2);
        if (i >= 0) cur.ev = s.slice(2, i).replace(/^ /, "").replace(/ $/, "");
      } else {
        const m = /`[^`]+`/.exec(s);
        if (m) cur.ev = m[0].slice(1, -1);
      }
    }
  });
  flush();
  const flagged = (at: string, title: string, flag: string): Rec => ({ at, title, loc: "", ev: "", sev: "", flag, anc: "" });
  if (fence) out.push(flagged(String(fstart), "unclosed code fence", "fence"));
  if (!seenF && orphan) out.push(flagged("", `${orphan} ### Finding heading(s) but no ## Findings section`, "nosec"));
  return out;
}

let bad = 0;
let n = 0;
const fd = list ? 2 : 1; // --list keeps stdout for the rows
const dup: { file: string; line: string; path: string; ev: string }[] = [];
let rows = "";
for (const doc of args) {
  if (!isFile(doc)) {
    say(fd, `FAIL ${doc}: no such file\n`);
    bad++;
    continue;
  }
  for (const { at, title, loc, ev, sev, flag, anc } of records(fs.readFileSync(doc, "utf8"))) {
    if (flag) {
      say(fd, `FAIL ${doc}${at ? `:${at}` : ""}: ${title}\n`);
      bad++;
      continue;
    }
    n++;
    if (dups) {
      const first = loc.match(CITE)?.[0] ?? "";
      dup.push({ file: doc, line: at, path: first ? unwrap(first) : "", ev: norm(ev).toLowerCase() });
      continue;
    }
    if (list) {
      const k = loc.indexOf("**Location**:");
      rows += [doc, at, title, norm(k < 0 ? loc : loc.slice(k + 13)), sev, norm(ev), anc].join("\t") + "\n";
      continue;
    }
    const where = `${doc}:${at} ${title}`;
    const fail = (why: string): void => {
      say(1, `FAIL ${where}: ${why}\n`);
      bad++;
    };
    const cites = loc.match(CITE) ?? [];
    if (cites.length === 0) {
      fail("no path:line in Location");
      continue;
    }
    const files: string[] = [];
    for (const c of cites) {
      const p = unwrap(c);
      const range = c.slice(c.lastIndexOf(":") + 1);
      const dash = range.lastIndexOf("-");
      const from = Number(dash < 0 ? range : range.slice(0, dash));
      const to = Number(dash < 0 ? range : range.slice(dash + 1));
      if (/^\/|^\.\.\/|\/\.\.\//.test(p)) {
        fail(`${c} is not a path inside the repository`);
        continue;
      }
      if (!isFile(`${root}/${p}`)) {
        fail(`${p} does not exist`);
        continue;
      }
      files.push(`${root}/${p}`);
      const text = fs.readFileSync(`${root}/${p}`, "utf8");
      const count = text === "" ? 0 : text.split("\n").length - (text.endsWith("\n") ? 1 : 0);
      if (from < 1 || to < from || to > count) fail(`${c} is outside the file (${count} lines)`);
    }
    if (files.length === 0) continue;
    const snip = norm(ev);
    if (!snip) fail("no Evidence snippet");
    else if (!norm(files.map((f) => fs.readFileSync(f, "utf8")).join("")).split("\n").some((l) => l.includes(snip)))
      fail(`Evidence snippet not found in ${cites.join(" ")}`);
  }
}
for (let i = 0; i < dup.length; i++) {
  for (let j = i + 1; j < dup.length; j++) {
    const [a, b] = [dup[i].ev, dup[j].ev];
    if (!dup[i].path || dup[i].path !== dup[j].path || !a || !b) continue;
    if (a.includes(b) || b.includes(a)) rows += `${dup[i].file}\t${dup[i].line}\t${dup[j].file}\t${dup[j].line}\n`;
  }
}
say(1, rows);
if (list) process.exit(bad === 0 ? 0 : 1);
say(1, `ak-check-citations: ${n} finding(s), ${bad} broken citation(s)\n`);
process.exit(bad === 0 ? 0 : 1);
