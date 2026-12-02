// CHANGELOG handling. The changelog-entry and commit-attribution gates (and ak-forge's copy of the rule in plugins/ak-git)
// use the attribution rule and the git helpers; the publish step parses "## Unreleased" into records, tells new entries
// from published ones (3-edit fuzzy match), renders and places them. A "record" is one bullet and its heading.
import { run } from "./harness.ts";

export type Rec = { h: string; e: string }; // h: the "### " heading it sits under ("" for none); e: the bullet, lines joined by \n

const SPACE = "[ \\t\\n\\r\\f\\v]";
const UNREL = new RegExp(`^## \\[?Unreleased\\]?(${SPACE}|$)`);

/** A line opening with a Co-authored-by: trailer or a "Generated with" line (ak-forge refuses it in a PR body). */
export const ATTRIBUTION_RE = /^[^A-Za-z0-9]*(co-authored-by:|generated\s+with\s)/i;

/** Trimmed-nothing stdout of `git args` in cwd, or null when git fails. */
export function gitOut(args: string[], cwd?: string): string | null {
  const r = run("git", args, { cwd });
  return r.code === 0 ? r.out : null;
}

/** Lines of a text the way awk reads them: a trailing newline ends the last line, it does not start another. */
export function lines(text: string): string[] {
  const l = text.split("\n");
  if (l[l.length - 1] === "") l.pop();
  return l;
}
const text = (l: string[]) => l.map((x) => `${x}\n`).join("");

/** The lines under "## Unreleased" (or "## [Unreleased]") of a CHANGELOG, up to the next "## " heading. */
export function unreleasedLines(md: string): string[] {
  let on = false;
  return lines(md).filter((l) => { if (l.startsWith("## ")) { on = UNREL.test(l); return false; } return on; });
}

/** The "## Unreleased" section as text (unreleasedLines, each line newline-terminated). */
export function unreleased(t: string): string {
  return text(unreleasedLines(t));
}

/** Everything but the "## Unreleased" section. */
export function stripUnreleased(t: string): string {
  let skip = false;
  return text(lines(t).filter((l) => { if (l.startsWith("## ")) skip = UNREL.test(l); return !skip; }));
}

/** Plugins with a file changed between base and head (pass the merge-base as base), sorted bytewise. */
export function changedPlugins(base: string, head: string): string[] {
  const out = gitOut(["diff", "--name-only", "-z", base, head, "--", "plugins/"]) ?? "";
  const names = new Set(out.split("\0").filter(Boolean).map((f) => f.split("/")[1]).filter(Boolean));
  return [...names].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
}

/** plugin.json "version" of a plugin at a ref; "" when the file, the JSON or the key is absent. */
export function pluginVersionAt(ref: string, plugin: string): string {
  const s = gitOut(["show", `${ref}:plugins/${plugin}/.claude-plugin/plugin.json`]);
  if (s === null) return "";
  try {
    const v = (JSON.parse(s) as { version?: unknown } | null)?.version;
    return v === undefined || v === null || v === false ? "" : String(v);
  } catch { return ""; }
}

/** One record per bullet: its "### " heading and its lines (continuation lines join with \n). */
export function records(t: string): Rec[] {
  const res: Rec[] = [];
  let h = "", e: string | null = null;
  const flush = () => { if (e !== null && e !== "") res.push({ h, e }); e = null; };
  for (const l of lines(t)) {
    if (l.startsWith("#")) { flush(); h = l.startsWith("### ") ? l : ""; continue; }
    if (new RegExp(`^${SPACE}*$`).test(l)) continue;
    if (/^[-*] /.test(l)) { flush(); e = l; continue; }
    e = e === null || e === "" ? l : `${e}\n${l}`;
  }
  flush();
  return res;
}

const norm = (x: string) => x.replace(/[^A-Za-z0-9]/g, "").toLowerCase(); // letters and digits only, case ignored
const firstLine = (r: Rec) => norm(r.e.split("\n")[0]!);

/** True when a and b are within k edits (insert, delete, substitute): a banded Levenshtein distance. */
export function near(a: string, b: string, k = 3): boolean {
  if (Math.abs(a.length - b.length) > k) return false;
  const INF = k + 1;
  let prev = new Map<number, number>();
  for (let j = 0; j <= b.length && j <= k; j++) prev.set(j, j);
  for (let i = 1; i <= a.length; i++) {
    const lo = Math.max(i - k, 1), hi = Math.min(i + k, b.length);
    const cur = new Map<number, number>();
    let best = INF;
    if (i <= k) { cur.set(0, i); best = i; }
    for (let j = lo; j <= hi; j++) {
      const c = Math.min(
        (prev.get(j - 1) ?? INF) + (a[i - 1] !== b[j - 1] ? 1 : 0),
        (prev.get(j) ?? INF) + 1,
        (cur.get(j - 1) ?? INF) + 1,
      );
      cur.set(j, c);
      if (c < best) best = c;
    }
    if (best > k) return false;
    prev = cur;
  }
  return (prev.get(b.length) ?? INF) <= k;
}

/** The new records that match no old one: the same first line, or the whole entry within 3 edits (a typo or wording
 *  fix is not new). shortcut: two distinct entries 3 edits apart count as one; widen the key if that bites. */
export function fresh(old: Rec[], next: Rec[]): Rec[] {
  const firsts = new Set(old.map(firstLine).filter((k) => k !== ""));
  const bodies = old.map((r) => norm(r.e));
  return next.filter((r) => {
    if (firsts.has(firstLine(r))) return false;
    const x = norm(r.e);
    return !bodies.some((b) => near(x, b));
  });
}

/** Records back to Markdown, grouped under their "### " headings in first-seen order. */
export function render(recs: Rec[]): string {
  const order: string[] = [], body = new Map<string, string>();
  for (const r of recs) {
    if (!body.has(r.h)) { order.push(r.h); body.set(r.h, ""); }
    body.set(r.h, body.get(r.h)! + `${r.e}\n`);
  }
  return order.map((k) => `${k !== "" ? `${k}\n\n` : ""}${body.get(k)}\n`).join("");
}

/** "## Unreleased" and the section, above the first "## " heading (at the end when there is none). */
export function putSection(file: string, sec: string): string {
  const add = `## Unreleased\n\n${text(lines(sec))}`;
  const l = lines(file);
  const at = l.findIndex((x) => x.startsWith("## "));
  if (at < 0) return `${text(l)}\n${add}`;
  return text(l.slice(0, at)) + add + text(l.slice(at));
}

/** A later "## <version>" section (internal history) merges into the first one by ### kind, the first section's entries
 *  first; the later section's loose bullets go under its own first ### (none: ### Changed). */
export function mergeVersion(file: string, version: string): string {
  const re = new RegExp(`^## \\[?v?${version.replace(/\./g, "\\.")}\\]?(${SPACE}|$)`);
  const head: string[] = [], b1: string[] = [], b2: string[] = [], rest: string[] = [];
  let cur = 0, n = 0;
  for (const l of lines(file)) {
    if (l.startsWith("## ")) { cur = re.test(l) ? ++n : 0; if (cur === 1) { head.push(l); continue; } if (cur === 2) continue; }
    if (cur === 1) b1.push(l); else if (cur === 2) b2.push(l); else if (n === 0) head.push(l); else rest.push(l);
  }
  if (!b2.length) return file;
  const second = records(text(b2));
  const first = second.find((r) => r.h !== "")?.h ?? "### Changed";
  const merged = [...records(text(b1)), ...second.map((r) => (r.h === "" ? { ...r, h: first } : r))];
  return `${text(head)}\n${render(merged)}${text(rest)}`;
}
