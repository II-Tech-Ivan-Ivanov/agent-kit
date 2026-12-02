// Usage: ak-startup-reviews [--today YYYY-MM-DD] [--root DIR]
// The /startup.checkin scan, read only: every `Review on:` line under docs/decisions/, docs/business/ideas/ and
// docs/business/launches/ that is due (open, dated today or earlier), every one whose date is unknown (a decision
// counts only when named *-board-* / *-decide-* or holding a Kill criteria: or Review on: line), and
// the last earlier check-in's assignment and today's check-in file, if any. One JSON object on stdout, exit 0; bad input exits 2 with one
// "ak-startup-reviews: <reason>" line on stderr.
import * as fs from "node:fs";
import * as path from "node:path";
import { pretty } from "../lib.ts";

const bad = (m: string): never => {
  fs.writeSync(2, `ak-startup-reviews: ${m}\n`);
  process.exit(2);
};
const args = process.argv.slice(2);
let today = "";
let root = ".";
while (args.length) {
  if (args[0] !== "--today" && args[0] !== "--root") bad(`unexpected argument '${args[0]}' (usage: ak-startup-reviews [--today YYYY-MM-DD] [--root DIR])`);
  if (!args[1]) bad(`${args[0]} needs a value`);
  if (args[0] === "--today") today = args[1];
  else root = args[1];
  args.splice(0, 2);
}
const two = (n: number): string => String(n).padStart(2, "0");
const now = new Date();
today ||= `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`;
if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(today)) bad(`--today must be YYYY-MM-DD, got '${today}'`);
if (!fs.statSync(root, { throwIfNoEntry: false })?.isDirectory()) bad(`--root is not a directory: ${root}`);
const at = (rel: string): string => path.join(root, rel);
const read = (rel: string): string => fs.readFileSync(at(rel), "utf8");
const isFile = (rel: string): boolean => fs.statSync(at(rel), { throwIfNoEntry: false })?.isFile() ?? false;

// real(d): a YYYY-MM-DD that is a calendar day (UTC: no DST shift).
const real = (d: string): boolean => {
  const [y, m, day] = d.split("-").map(Number);
  const t = new Date(0).setUTCFullYear(y, m - 1, day);
  return !Number.isNaN(t) && new Date(t).toISOString().slice(0, 10) === d;
};
if (!real(today)) bad(`--today is not a real date: ${today}`);

// The record files (regular *.md files, any depth); an empty file still counts (it has no Review on: line).
const files: { file: string; lines: string[] }[] = [];
const walk = (rel: string): void => {
  for (const e of fs.readdirSync(at(rel), { withFileTypes: true })) {
    const f = `${rel}/${e.name}`;
    if (e.isDirectory()) walk(f);
    else if (e.isFile() && e.name.endsWith(".md")) {
      const text = read(f).replace(/\r?\n$/, "");
      files.push({ file: f, lines: text === "" ? [] : text.split(/\r?\n/) }); // CRLF: a Windows checkout
    }
  }
};
try {
  for (const d of ["docs/decisions", "docs/business/ideas", "docs/business/launches"]) {
    if (fs.statSync(at(d), { throwIfNoEntry: false })?.isDirectory()) walk(d);
  }
} catch {
  bad("cannot read the record files");
}
files.sort((a, b) => (a.file < b.file ? -1 : a.file > b.file ? 1 : 0));

const value = (lines: string[], p: string): string | null => lines.find((l) => l.startsWith(p))?.slice(p.length) ?? null;
const base = (f: string): string => f.slice(f.lastIndexOf("/") + 1);

let last = "";
let checkins: string[] = [];
try {
  checkins = fs.readdirSync(at("docs/business/checkins"));
} catch {
  // no check-ins yet
}
for (const name of checkins) {
  const f = `docs/business/checkins/${name}`;
  if (name.endsWith(".md") && !name.startsWith(".") && isFile(f) && name.slice(0, -3) < today && f > last) last = f;
}
let checkin: { file: string; assignment: string | null } | null = null;
if (last) {
  try {
    checkin = { file: last, assignment: value(read(last).split(/\r?\n/), "Assignment: ") };
  } catch {
    bad(`cannot read ${last}`);
  }
}
const tc = isFile(`docs/business/checkins/${today}.md`) ? `docs/business/checkins/${today}.md` : null;

const kind = (f: string): string =>
  f.startsWith("docs/decisions/") ? "decision" : f.startsWith("docs/business/ideas/") ? "idea" : "launch";
// The bullets under "## Side-effect checks", up to the next heading or plain line.
const sideEffects = (lines: string[]): string[] => {
  const i = lines.indexOf("## Side-effect checks");
  if (i < 0) return [];
  const out: string[] = [];
  for (const l of lines.slice(i + 1).filter((l) => !/^\s*$/.test(l))) {
    if (!l.startsWith("- ")) break;
    out.push(l.slice(2));
  }
  return out;
};
// A review line: open (due when dated today or earlier), done, none, or anything else (date unknown).
const review = (l: string): { state: string; date?: string } => {
  if (/^Review on: [0-9]{4}-[0-9]{2}-[0-9]{2} · open\s*$/.test(l)) {
    const d = l.slice(11, 21);
    return real(d) ? { state: "open", date: d } : { state: "unknown" };
  }
  if (/^Review on: [0-9]{4}-[0-9]{2}-[0-9]{2} · done [0-9]{4}-[0-9]{2}-[0-9]{2}\s*$/.test(l) || /^Review on: none · [0-9]{4}-[0-9]{2}-[0-9]{2}\s*$/.test(l))
    return { state: "closed" };
  return { state: "unknown" };
};

const supersedes = files.flatMap((r) => {
  const names = value(r.lines, "> **Supersedes**: ");
  return names === null ? [] : [{ file: r.file, names }];
});
const recs = files.map((r) => {
  const k = kind(r.file);
  const rev = r.lines.flatMap((l, i) => (l.startsWith("Review on:") ? [{ key: i, value: l }] : []));
  // a decision is a board or decide record by name or by its lines, so an engineering ADR is skipped
  const checked =
    k === "launch" ||
    (k === "idea" && r.lines.some((l) => /^Verdict: NEEDS EVIDENCE/.test(l))) ||
    (k === "decision" && (/-(board|decide)-/.test(base(r.file)) || r.lines.some((l) => l.startsWith("Kill criteria:") || l.startsWith("Review on:"))));
  return { ...r, kind: k, rev, checked };
});

const due = recs
  .flatMap((r) =>
    r.rev.flatMap((e, nth) => {
      const rv = review(e.value);
      if (rv.state !== "open" || (rv.date as string) > today) return [];
      const row: Record<string, unknown> = {
        file: r.file,
        line: e.key + 1,
        kind: r.kind,
        date: rv.date,
        title: value(r.lines, "# "),
        superseded_by: supersedes.filter((s) => s.file !== r.file && s.names.includes(base(r.file))).map((s) => s.file),
      };
      if (r.kind === "decision") row.kill_criteria = value(r.lines, "Kill criteria: ");
      else if (r.kind === "idea") row.next = r.lines.slice(0, e.key).filter((l) => l.startsWith("Next: ")).map((l) => l.slice(6)).pop() ?? null;
      else
        row.launch = {
          success_metric: value(r.lines, "Success metric: "),
          side_effects: sideEffects(r.lines),
          stop_threshold: value(r.lines, "Stop threshold: "),
          retention_check: value(r.lines, "Retention check: "),
          judges: nth === 0 ? "success_metric" : "retention_check",
        };
      return [row];
    }),
  )
  .sort((a, b) => {
    for (const k of ["date", "file", "line"]) {
      const [x, y] = [a[k] as string | number, b[k] as string | number];
      if (x !== y) return x < y ? -1 : 1;
    }
    return 0;
  });
const unknown = recs
  .filter((r) => r.checked)
  .flatMap((r): { file: string; line: number | null }[] =>
    r.rev.length === 0
      ? [{ file: r.file, line: null }]
      : r.rev.filter((e) => review(e.value).state === "unknown").map((e) => ({ file: r.file, line: e.key + 1 })),
  );
fs.writeSync(1, pretty({ today, due, unknown, last_checkin: checkin, today_checkin: tc }));
