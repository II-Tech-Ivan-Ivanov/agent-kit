// The ak-roadmap engine (bin/ak-roadmap runs it; ak-archive calls it in-process): the id graph of docs/phases/,
// docs/changes/ and docs/archive/, built fresh on every call, and the status, check, find, trace and next-id readers
// over it. roadmap(argv) returns what the bin prints and its exit code; nothing is written.
import * as fs from "node:fs";
import * as path from "node:path";
import { git, shellPwd } from "../lib.ts";
import { closed, devBranch, kitString, taskLine } from "./_spec-common.ts";

export const USAGE = `Usage: ak-roadmap <command>

  status            phases -> epics -> changes, each open, built (its merged: commit in .change.yaml, else the
                    commit that merged its pr: a GitHub PR n or #n, subject ending in (#n); a GitLab MR !n,
                    subject ending in (!n) or body saying See merge request <path>!n; is in the development
                    branch), shipped (that commit is in the production branch) or archived; an epic of a
                    phase whose phase.md says source: code (phase 0, written from the code) is documented @ <read-at sha>;
                    a docs/changes/ folder only on a feat/* branch or in its worktree is in progress (branch <name>)
  status --tsv      one "<kind><TAB><key><TAB><state><TAB><pr>" line per change (key: its slug) and epic (key: its
                    docs/phases/<phase>/<epic> folder; pr: as written) instead (the ak-archive gate)
  check --links [<scope>]
                    structure only (CI): orphans, unknown and duplicate ids; exit 1 when any is found
  check [<scope>]   completeness (the ak-archive gate): the --links findings plus GAPs (an AC or EC no test case covers
                    or marks untestable:) and open work (none in a
                    source: code phase: it records the code, it plans nothing); exit 1 when any
  check --cover [<scope>]
                    the completeness findings plus, in a folder with tasks, each open AC or EC no open or done
                    task covers (uncovered; ak-check-tasks, the plan gate)
                    scope: <phase>, <phase>/<epic>, EP-n, <change slug> or a docs/... folder; none = all
  find <id>         current path of an id (archive included): EP-n, HR-n, CR-n, <phase>, <phase>/<epic>,
                    <slug>, <EP-n|slug>:US-n|AC-n.x|EC-n|TC-n|T<NNN>, or a bare US-n ... (every match)
  trace <id>        the id, what it belongs to (up) and what belongs to it (down)
  next-id <kind>    next free HR, EP or CR number across every local and remote branch and worktree

Id format: templates/README.md (section Ids). A project without docs/phases/ gets no phase or epic rules.
`;

// Exit: a bin's exit with its code, thrown so the output written so far is kept (and flushed) by the caller.
export class Exit extends Error {
  code: number;
  constructor(code: number) {
    super(`exit ${code}`);
    this.code = code;
  }
}

// The graph: records in file order.
//   N: { kind, key, loc, arch, folder, f7, f8, f9 }  kinds: phase epic change HR US AC EC TC T XC
//      phase: f7 status, f8 source, f9 read-at; epic and change: f7 status, f8 merged, f9 pr; the rest: f7 extra
//   E: { child, rel, parent, loc }  rels: in of tests does passes covers lists untestable
// Keys: phase = folder name; epic = EP-n (else <phase>/<folder>); change = slug; HR-n; change-scoped ids are
// <EP-n|slug>:<id>. Folder locs end in /, line locs are file:line.
export interface Node {
  t: "N";
  kind: string;
  key: string;
  loc: string;
  arch: boolean;
  folder: string;
  f7: string;
  f8: string;
  f9: string;
}
export interface Edge {
  t: "E";
  child: string;
  rel: string;
  parent: string;
  loc: string;
}
export type Rec = Node | Edge;

const SPEC_FILES = new Set(["phase.md", "requirements.md", ".change.yaml", "scope.md", "user-stories.md", "edge-cases.md", "test-cases.md", "tasks.md"]);

// specFiles(): find docs/phases docs/changes docs/archive/{phases,changes} -type f -name <spec file>, byte-sorted
function specFiles(): string[] {
  const out: string[] = [];
  const walk = (d: string) => {
    let ents: fs.Dirent[];
    try {
      ents = fs.readdirSync(d, { withFileTypes: true });
    } catch {
      return;
    }
    for (const e of ents) {
      const p = `${d}/${e.name}`;
      if (e.isDirectory()) walk(p);
      else if (e.isFile() && SPEC_FILES.has(e.name)) out.push(p);
    }
  };
  for (const d of ["docs/phases", "docs/changes", "docs/archive/phases", "docs/archive/changes"]) walk(d);
  return out.sort(byteCmp);
}
const byteCmp = (a: string, b: string): number => Buffer.compare(Buffer.from(a), Buffer.from(b));

// records(file): awk's records: no trailing empty one, none at all for an empty file
function records(file: string): string[] {
  let s: string;
  try {
    s = fs.readFileSync(file, "utf8");
  } catch {
    return [];
  }
  return s === "" ? [] : s.replace(/\n$/, "").split("\n");
}

// toks(s, re): ids matching re in s, not glued to a preceding letter or digit (a match right after the last one counts
// as at the start, as awk's cut-and-rematch loop reads it)
function toks(s: string, re: RegExp): string[] {
  const out: string[] = [];
  const g = new RegExp(re.source, "g");
  let last = 0;
  for (let m = g.exec(s); m; m = g.exec(s)) {
    const pre = m.index > last ? s[m.index - 1] : "";
    if (!/[A-Za-z0-9]/.test(pre)) out.push(m[0]);
    last = m.index + m[0].length;
  }
  return out;
}
const num = (s: string): string => String(Number(s)); // awk's s + 0 on digits

// yamlValue(line): the value after "<key>:", quotes gone, a trailing # comment and spaces cut
const cutComment = (v: string): string => v.replace(/\s*(#.*)?$/s, "");

// graph(): one pass over the spec files' facts (epic ids, statuses, listed changes), then the nodes and edges.
// closed() (TASKS_LIB): a struck line (~~...~~) that says dropped or moved to is a decision, not open work: a closed task,
// story, AC, EC or exit criterion is never open or a GAP, and an AC or EC of closed stories only is closed too
// (templates/README.md, Ids)
export function graph(): Rec[] {
  const files = specFiles();
  if (files.length === 0) return [];
  const epid = new Map<string, string>();
  const lists = new Map<string, string>();
  const lloc = new Map<string, string>();
  const pst = new Map<string, string>();
  const psrc = new Map<string, string>();
  const pat = new Map<string, string>();
  const cst = new Map<string, string>();
  const cmg = new Map<string, string>();
  const cpr = new Map<string, string>();
  const out: Rec[] = [];
  const seen = new Set<string>();

  for (const pass of [1, 2]) {
    for (const file of pass === 1 ? files.filter((f) => /\/(phase\.md|requirements\.md|\.change\.yaml)$/.test(f)) : files) {
      const lines = records(file);
      if (lines.length === 0) continue;
      // setup
      const arch = /^docs\/archive\//.test(file);
      const pre = arch ? "docs/archive/" : "docs/";
      const a = file.replace(/^docs\/(archive\/)?/, "").split("/");
      const n = a.length;
      const base = a[n - 1];
      let C = "";
      let P = "";
      let Q = "";
      let pdir = "";
      let ctype = "";
      let top = false;
      if (a[0] === "phases" && n >= 3) {
        P = a[1];
        pdir = `${pre}phases/${P}`;
        if (n >= 4) {
          C = `${pdir}/${a[2]}`;
          ctype = "epic";
          Q = epid.get(C) ?? `${P}/${a[2]}`;
          top = n === 4;
        } else {
          C = pdir;
          ctype = "phase";
          top = true;
        }
      } else if (a[0] === "changes" && n >= 3) {
        C = `${pre}changes/${a[1]}`;
        ctype = "change";
        Q = a[1];
        top = n === 3;
      }
      if (pass === 2 && ctype !== "") {
        // folders
        if (P !== "" && !seen.has(pdir)) {
          seen.add(pdir);
          out.push(nd("phase", P, `${pdir}/`, arch, pdir, pst.get(pdir) ?? "", psrc.get(pdir) ?? "", pat.get(pdir) ?? ""));
        }
        if (ctype !== "phase" && !seen.has(C)) {
          seen.add(C);
          out.push(nd(ctype, Q, `${C}/`, arch, C, cst.get(C) ?? "", cmg.get(C) ?? "", cpr.get(C) ?? ""));
          if (ctype === "epic") {
            out.push(ed(Q, "in", P, `${C}/`));
            for (const l of words(lists.get(C) ?? "")) out.push(ed(l, "lists", Q, lloc.get(C) ?? ""));
          }
        }
      }
      let fm = false;
      let inlist = false;
      let tc = "";
      const node = (kind: string, key: string, ln: number, extra = "") =>
        out.push(nd(kind, key, `${file}:${ln}`, arch, C, extra, "", ""));
      const edge = (child: string, rel: string, parent: string, ln: number) => out.push(ed(child, rel, parent, `${file}:${ln}`));

      for (let i = 0; i < lines.length; i++) {
        const l = lines[i].replace(/\r$/, "");
        const fnr = i + 1;
        if (fnr === 1 && l === "---" && base !== ".change.yaml") {
          fm = true;
          continue;
        }
        if (fm) {
          if (l === "---") fm = false;
          else if (pass === 1) {
            // front
            let frontDone = false;
            if (ctype === "epic" && top && base === "requirements.md") {
              if (/^id:\s*EP-[0-9]+/.test(l)) epid.set(C, l.replace(/^id:\s*/, "").replace(/[^A-Z0-9-].*$/s, ""));
              if (/^changes:/.test(l)) {
                lloc.set(C, `${file}:${fnr}`);
                const v = l.replace(/^changes:\s*/, "").replace(/[\][,"']/g, " ");
                lists.set(C, `${lists.get(C) ?? ""} ${v}`);
                inlist = true;
                frontDone = true;
              } else if (inlist && /^\s+-\s/.test(l)) {
                const v = l.replace(/^\s+-\s*/, "").replace(/["']/g, "");
                lists.set(C, `${lists.get(C) ?? ""} ${v}`);
                frontDone = true;
              } else inlist = false;
            }
            if (!frontDone && ctype === "phase" && base === "phase.md" && /^(status|source|read-at):/.test(l)) {
              const v = cutComment(l.replace(/^[a-z-]+:\s*/, "").replace(/["']/g, ""));
              (/^status:/.test(l) ? pst : /^source:/.test(l) ? psrc : pat).set(C, v);
            }
          }
          continue;
        }
        if (pass === 1) {
          if (base === ".change.yaml" && top && /^(status|merged|pr):/.test(l)) {
            let v = l.replace(/^[a-z]+:\s*/, "").replace(/["']/g, "");
            const pr = /^#[0-9]+/.exec(v);
            v = /^pr:/.test(l) && pr ? pr[0] : cutComment(v); // pr: #n is a PR, not a comment
            (/^status:/.test(l) ? cst : /^pr:/.test(l) ? cpr : cmg).set(C, v);
          }
          continue;
        }
        if (ctype === "") break;
        if (base === "requirements.md" && ctype === "epic" && top && /^\s*[-*]\s+\*\*HR-[0-9]+\*\*/.test(l)) {
          const t = toks(l, /HR-[0-9]+/)[0];
          node("HR", t, fnr);
          if (epid.has(C)) edge(t, "in", epid.get(C) as string, fnr);
          continue;
        }
        if (base === "phase.md" && ctype === "phase") {
          if (/^\s*[-*]\s+\*\*HR-[0-9]+\*\*/.test(l)) node("HR", toks(l, /HR-[0-9]+/)[0], fnr);
          else if (/^\s*[-*]\s+\[\s\]/.test(l) && !closed(l)) node("XC", `${P}:exit-${fnr}`, fnr);
          continue;
        }
        if (ctype === "phase") break;
        const shut = closed(l) ? "closed" : "";
        if (base === "user-stories.md" && /^#+\s+(~~)?US-[0-9]+/.test(l)) {
          const id = `${Q}:${toks(l, /US-[0-9]+/)[0]}`;
          node("US", id, fnr, shut);
          edge(id, "in", Q, fnr);
          continue;
        }
        if ((base === "user-stories.md" || base === "scope.md") && /^\s*[-*]\s+(~~)?\*\*AC-[0-9]+\.[0-9]+\*\*/.test(l)) {
          const t = toks(l, /AC-[0-9]+\.[0-9]+/)[0];
          const s = num(t.replace(/^AC-/, "").replace(/\..*$/, ""));
          node("AC", `${Q}:${t}`, fnr, shut);
          edge(`${Q}:${t}`, "of", s === "0" ? Q : `${Q}:US-${s}`, fnr);
          continue;
        }
        if (base === "edge-cases.md" && /^\s*[-*]\s+(~~)?\*\*EC-[0-9]+\*\*/.test(l)) {
          const id = `${Q}:${toks(l, /EC-[0-9]+/)[0]}`;
          node("EC", id, fnr, shut);
          const at = l.indexOf("Stories");
          if (at >= 0) for (const u of toks(l.slice(at), /US-[0-9]+/)) edge(id, "of", `${Q}:${u}`, fnr);
          continue;
        }
        if (base === "test-cases.md") {
          // an AC or EC no test can observe (untestable: <why>, spec.verify grades it by code) is no GAP
          if (l.includes("untestable:")) for (const x of toks(l, /(AC-[0-9]+\.[0-9]+|EC-[0-9]+)/)) edge(`${Q}:${x}`, "untestable", Q, fnr);
          if (/^#+\s+TC-[0-9]+/.test(l)) {
            tc = `${Q}:${toks(l, /TC-[0-9]+/)[0]}`;
            node("TC", tc, fnr);
            continue;
          }
          if (/^##\s/.test(l)) {
            tc = "";
            continue;
          }
          if (tc !== "" && l.includes("Acceptance Criteria Covered")) {
            for (const x of toks(l, /(AC-[0-9]+\.[0-9]+|EC-[0-9]+)/)) edge(tc, "tests", `${Q}:${x}`, fnr);
            continue;
          }
        }
        if (base === "tasks.md" && taskLine(l)) {
          const id = `${Q}:${toks(l, /T[0-9]+/)[0]}`;
          node("T", id, fnr, shut || (/^\s*[-*]\s+\[[xX]\]/.test(l) ? "done" : "open"));
          for (const u of toks(l, /\[US-?[0-9]+\]/)) edge(id, "does", `${Q}:US-${num(u.replace(/[^0-9]/g, ""))}`, fnr);
          if (l.includes("[shared]")) edge(id, "does", Q, fnr);
          for (const x of toks(l, /TC-[0-9]+/)) edge(id, "passes", `${Q}:${x}`, fnr);
          for (const x of toks(l, /(AC-[0-9]+\.[0-9]+|EC-[0-9]+)/)) edge(id, "covers", `${Q}:${x}`, fnr);
        }
      }
    }
  }
  return out;
}
const nd = (kind: string, key: string, loc: string, arch: boolean, folder: string, f7: string, f8: string, f9: string): Node => ({
  t: "N",
  kind,
  key,
  loc,
  arch,
  folder,
  f7,
  f8,
  f9,
});
const ed = (child: string, rel: string, parent: string, loc: string): Edge => ({ t: "E", child, rel, parent, loc });
const words = (s: string): string[] => s.split(/[ \t\n]+/).filter(Boolean);
const dirname = (f: string): string => f.replace(/\/[^/]*$/, "");
const basename = (f: string): string => f.replace(/.*\//, "");

// tip(branch): commit id of origin/<branch>, else of <branch>; empty when neither exists
function tip(b: string): string {
  for (const ref of [`refs/remotes/origin/${b}^{commit}`, `refs/heads/${b}^{commit}`]) {
    const r = git(["rev-parse", "-q", "--verify", ref]);
    if (r.status === 0) return r.stdout.trim();
  }
  return "";
}

// inFlight(root, known): docs/changes/<slug> folders with a .change.yaml that this tree lacks, on a feat/* branch (local or
// origin) or in the worktree of one (uncommitted too), each with its branch; the worktrees first, the first branch wins
function inFlight(root: string, known: Map<string, string>): Map<string, string> {
  const f = new Map<string, string>();
  const add = (slug: string, b: string) => {
    if (!known.has(slug) && !f.has(slug)) f.set(slug, b);
  };
  let wt = "";
  for (const l of git(["worktree", "list", "--porcelain"]).stdout.split("\n")) {
    if (l.startsWith("worktree ")) wt = l.slice(9);
    const b = l.startsWith("branch refs/heads/feat/") ? l.slice(18) : "";
    if (!b || path.resolve(wt) === path.resolve(root)) continue;
    let ents: fs.Dirent[] = [];
    try {
      ents = fs.readdirSync(path.join(wt, "docs/changes"), { withFileTypes: true });
    } catch {
      // no change folders there
    }
    for (const e of ents) if (e.isDirectory() && fs.existsSync(path.join(wt, "docs/changes", e.name, ".change.yaml"))) add(e.name, b);
  }
  const refs = git(["for-each-ref", "--format=%(refname:short)", "refs/heads/feat", "refs/remotes/origin/feat"]).stdout.split("\n").filter(Boolean);
  // one git grep per 200 refs (the Windows command line caps the length) lists every ref's .change.yaml files: -L of a
  // string no .change.yaml holds names each one, an empty file too; -z keeps a non-ASCII name unquoted
  const hits = new Map<string, string[]>();
  for (let i = 0; i < refs.length; i += 200)
    for (const l of git(["grep", "-L", "-z", "-F", "-e", "\x01", ...refs.slice(i, i + 200), "--", "docs/changes/*/.change.yaml"]).stdout.split("\0")) {
      const m = /^([^:]+):docs\/changes\/([^/]+)\/\.change\.yaml$/.exec(l); // a ref name holds no ':'
      if (m) hits.set(m[1], [...(hits.get(m[1]) ?? []), m[2]]);
    }
  for (const ref of refs) for (const slug of hits.get(ref) ?? []) add(slug, ref);
  return f;
}

// status(tsv): one delivery state per epic or change folder (the branches as ak-git reads them: development, else
// origin/HEAD, else the first protectedBranches name, else main; production, else main)
function status(root: string, tsv: boolean, o: string[]): void {
  const dev = devBranch(root);
  const prod = kitString(root, "branchStrategy", "production") || "main";
  const devc = tip(dev);
  const prodc = tip(prod);
  // squash(p): the newest commit of the development branch that merged p: for a GitHub PR (pr: n or #n) the subject
  // ends in (#n), the squash-merge subject; for a GitLab MR (pr: !n) the subject ends in (!n) (squash) or the body has
  // a line "See merge request <path>!n" (merge commit). The branch log is read once, offline.
  let sq: Map<string, string> | undefined;
  const squash = (p: string): string => {
    if (!sq) {
      sq = new Map();
      if (devc !== "") {
        let h = "";
        for (let l of git(["log", "--format=%x01%H%x09%s%n%b", devc]).stdout.split("\n")) {
          let k = "";
          if (l.startsWith("\x01")) {
            const tab = l.indexOf("\t");
            h = l.slice(1, tab);
            l = l.slice(tab + 1);
            const m = /\([#!][0-9]+\)$/.exec(l);
            if (m) k = m[0][1] + num(m[0].slice(2, -1));
          } else if (/^See merge request \S+![0-9]+\s*$/.test(l)) k = `!${num(l.trimEnd().replace(/.*!/, ""))}`;
          if (k !== "" && !sq.has(k)) sq.set(k, h);
        }
      }
    }
    return sq.get((p.startsWith("!") ? "!" : "#") + num(p.replace(/^[#!]/, ""))) ?? "";
  };
  const ancestor = (m: string, c: string) => git(["merge-base", "--is-ancestor", m, c]).status === 0;
  let nomerge = 0;
  const state = (a: boolean, m: string, p: string): string => {
    if (a) return "archived";
    if (m === "" && p !== "") {
      if (!/^[#!]?[0-9]+$/.test(p)) return `open (pr: ${p} is not a PR number (n, #n) or an MR number (!n))`;
      m = squash(p);
      const n = p.replace(/^[#!]/, "");
      if (m === "")
        return `open (pr: ${p} has no commit ending ${p.startsWith("!") ? `(!${n}) or saying See merge request <path>!${n}` : `(#${n})`} in ${dev}; a merged: <sha> line resolves it)`;
    }
    if (m === "") {
      nomerge++;
      return "open";
    }
    if (!/^[0-9a-fA-F]+$/.test(m) || m.length < 7) return `open (merged: ${m} is not a commit id)`;
    if (prodc !== "" && ancestor(m, prodc)) return "shipped";
    if (devc !== "" && ancestor(m, devc)) return "built";
    return `open (merged: ${m} is not in ${dev})`;
  };

  const po: string[] = [];
  const pst = new Map<string, string>();
  const rat = new Map<string, string>();
  const epics: { k: string; f: string; full: string; pr: string }[] = [];
  const changes: string[] = [];
  const st = new Map<string, string>();
  const ca = new Map<string, boolean>();
  const cpr = new Map<string, string>();
  const up = new Map<string, string>();
  const ns = new Map<string, number>();
  const lst = new Map<string, string[]>();
  const listed = new Set<string>();
  for (const r of graph()) {
    if (r.t === "N") {
      if (r.kind === "phase") {
        if (!pst.has(r.key)) {
          po.push(r.key);
          pst.set(r.key, "archived");
        }
        if (!r.arch) pst.set(r.key, r.f7 === "" ? "no status" : r.f7);
        if (r.f8 === "code") rat.set(r.folder, r.f9 === "" ? "no read-at" : r.f9.slice(0, 12));
      } else if (r.kind === "epic") {
        epics.push({ k: r.key, f: basename(r.folder), full: r.folder, pr: r.f9 });
        const f = dirname(r.folder);
        // phase 0 records the code; nothing to deliver
        st.set(r.key, !r.arch && rat.has(f) ? `documented @ ${rat.get(f)}` : state(r.arch, r.f8, r.f9));
      } else if (r.kind === "change") {
        changes.push(r.key);
        st.set(r.key, state(r.arch, r.f8, r.f9));
        ca.set(r.key, r.arch);
        cpr.set(r.key, r.f9);
      }
    } else {
      if (r.rel === "in") {
        up.set(r.child, r.parent);
        if (r.child.includes(":")) ns.set(r.parent, (ns.get(r.parent) ?? 0) + 1);
      }
      if (r.rel === "lists") {
        lst.set(r.parent, [...(lst.get(r.parent) ?? []), r.child]);
        listed.add(r.child);
      }
    }
  }
  if (tsv) {
    for (const c of changes) o.push(`change\t${c}\t${st.get(c)}\t${cpr.get(c)}`);
    for (const e of epics) o.push(`epic\t${e.full}\t${st.get(e.k)}\t${e.pr}`);
    return;
  }
  const fly = inFlight(root, st);
  const line = (k: string) => {
    const n = ns.get(k) ?? 0;
    if (fly.has(k)) return `in progress (branch ${fly.get(k)})`;
    return st.has(k) ? `${st.get(k)}, ${n} ${n === 1 ? "story" : "stories"}` : "no such change";
  };
  for (const p of po) {
    o.push(`${p} [${pst.get(p)}]`);
    for (const e of epics) {
      if (up.get(e.k) !== p) continue;
      o.push(`  ${e.k}${/^EP-/.test(e.k) ? ` ${e.f}` : ""}: ${line(e.k)}`);
      for (const c of lst.get(e.k) ?? []) o.push(`    ${c}: ${line(c)}`);
    }
  }
  let h = 0;
  for (const c of [...changes, ...fly.keys()]) {
    if (listed.has(c) || ca.get(c)) continue;
    if (!h++) o.push(po.length ? "changes without an epic" : "changes");
    o.push(`  ${c}: ${line(c)}`);
  }
  if (!po.length && !changes.length && !fly.size) {
    o.push("status: no docs/phases/ or docs/changes/ folders");
    return;
  }
  if (nomerge) o.push(`note: ${nomerge} folder(s) record neither merged: <commit> nor pr: <n> in .change.yaml (not merged, or not recorded); they count open`);
  if (devc === "") o.push(`note: development branch ${dev} not found (no origin/${dev} or ${dev}); nothing counts built`);
  if (prodc === "") o.push(`note: production branch ${prod} not found (no origin/${prod} or ${prod}); nothing counts shipped`);
}

// scopePrefix(scope): the docs/ folder prefix a check is limited to
function scopePrefix(scope: string, fail: (m: string) => never): string {
  const s = scope.replace(/\/$/, "");
  if (s.includes("..")) fail(`scope '${scope}' must not contain ..`);
  if (s === "") return "docs/";
  if (s.startsWith("docs/") && isDir(s)) return `${s}/`;
  if (/^EP-[0-9]+$/.test(s)) {
    const r = graph().find((x): x is Node => x.t === "N" && x.kind === "epic" && x.key === s && !x.arch);
    if (!r) fail(`no live epic ${s}`);
    return r.loc;
  }
  if (isDir(`docs/phases/${s}`)) return `docs/phases/${s}/`;
  if (isDir(`docs/changes/${s}`)) return `docs/changes/${s}/`;
  fail(`unknown scope '${scope}' (a phase, <phase>/<epic>, EP-n or a change slug under docs/)`);
}
const isDir = (p: string): boolean => {
  try {
    return fs.statSync(p).isDirectory();
  } catch {
    return false;
  }
};

// check(scope, links, cover): the findings of a mode; 1 when any
function check(scope: string, links: boolean, cover: boolean, o: string[]): number {
  const K: string[] = [];
  const key: string[] = [];
  const L: string[] = [];
  const X: string[] = [];
  const F: string[] = [];
  const R: boolean[] = [];
  const D: string[] = [];
  const Xk = new Map<string, string>();
  const has = new Set<string>();
  const kindof = new Map<string, string>();
  const hasT = new Set<string>();
  const code = new Set<string>();
  const dn = new Map<string, number>();
  const dl = new Map<string, string>();
  const edges: Edge[] = [];
  const cnt = (m: Map<string, number>, k: string) => m.get(k) ?? 0;
  const inc = (m: Map<string, number>, k: string) => m.set(k, cnt(m, k) + 1);
  const out = new Map<string, number>(); // child \0 rel
  const inn = new Map<string, number>(); // parent \0 rel
  const up = new Map<string, string>();
  let phases = false;
  for (const r of graph()) {
    if (r.t === "N") {
      K.push(r.kind);
      key.push(r.key);
      L.push(r.loc);
      X.push(r.f7);
      F.push(r.folder);
      Xk.set(r.key, r.f7);
      has.add(r.key);
      kindof.set(r.key, r.kind);
      if (r.kind === "T") hasT.add(r.folder);
      if (r.kind === "phase") {
        phases = true;
        if (r.f8 === "code") code.add(r.folder);
      }
      R.push(code.has(dirname(r.folder))); // a phase written from code is a record: no open work, no GAP
      let d = "";
      if (r.kind === "HR" || (r.kind === "epic" && /^EP-/.test(r.key))) d = r.key;
      else if (r.kind === "change") d = /^CR-[0-9]+/.exec(r.key)?.[0] ?? "";
      else if (r.kind !== "phase" && r.kind !== "XC") d = `${r.folder}\x1c${r.key}`;
      D.push(d);
      if (d !== "") {
        inc(dn, d);
        dl.set(d, `${dl.get(d) ?? ""} ${r.loc}`);
      }
    } else {
      edges.push(r);
      inc(out, `${r.child}\0${r.rel}`);
      inc(inn, `${r.parent}\0${r.rel}`);
      if (r.rel === "in") up.set(r.child, r.parent);
    }
  }
  const counts = new Map<string, number>();
  let total = 0;
  const emit = (t: string, k: string, l: string, m: string) => {
    if (!l.startsWith(scope) || /^docs\/archive\//.test(l)) return;
    if (links && t !== "orphan" && t !== "dup" && t !== "unknown") return; // a GAP is a missing test case: unfinished, not broken
    o.push(`${t.padEnd(7)} ${k}  ${l}  ${m}`);
    inc(counts, t);
    total++;
  };
  const live = new Map<string, number>();
  const nof = new Map<string, number>();
  const cof = new Map<string, number>();
  const cov = new Set<string>();
  for (const e of edges) {
    if (e.rel === "does" && Xk.get(e.child) !== "closed") inc(live, e.parent); // a closed task does not count as a task of the story
    if (e.rel === "of") {
      inc(nof, e.child);
      if (Xk.get(e.parent) === "closed") inc(cof, e.child);
    }
    if (e.rel === "covers" && Xk.get(e.child) !== "closed") cov.add(e.parent);
    const miss = e.rel === "lists" ? e.child : e.parent;
    if (!has.has(miss)) emit("unknown", e.rel === "lists" ? e.parent : e.child, e.loc, `${e.rel} ${miss}: no such id`);
  }
  const allClosed = (id: string) => cnt(nof, id) > 0 && cnt(cof, id) === cnt(nof, id);
  for (let i = 0; i < K.length; i++) {
    const k = K[i];
    const id = key[i];
    const o1 = (rel: string) => cnt(out, `${id}\0${rel}`) > 0;
    if (D[i] !== "" && cnt(dn, D[i]) > 1) emit("dup", id, L[i], `id defined more than once:${dl.get(D[i])}`);
    if (k === "HR" && !o1("in")) emit("orphan", id, L[i], "high-level requirement without an epic (no id: EP-n in its requirements.md)");
    if (k === "epic" && !/^EP-/.test(id)) emit("orphan", id, L[i], "epic folder without requirements.md front matter id: EP-n");
    if (k === "US") {
      const c = up.get(id) ?? "";
      if (phases && !/^EP-[0-9]+$/.test(c) && !(kindof.get(c) === "change" && cnt(out, `${c}\0lists`) > 0))
        emit("orphan", id, L[i], `story without an epic (no epic lists change ${c} in its changes:)`);
      if (!cnt(live, id) && !R[i] && X[i] !== "closed") emit("open", id, L[i], "story has no task");
    }
    const acec = k === "AC" || k === "EC";
    if (acec && !cnt(inn, `${id}\0tests`) && !o1("untestable") && !R[i] && X[i] !== "closed" && !allClosed(id))
      emit("gap", id, L[i], "GAP: no test case covers it");
    if (cover && acec && hasT.has(F[i]) && !cov.has(id) && !R[i] && X[i] !== "closed" && !allClosed(id)) emit("uncovered", id, L[i], "no task covers it");
    if (k === "TC" && !o1("tests")) emit("orphan", id, L[i], "test case covers no AC or EC");
    if (k === "T" && !o1("does")) emit("orphan", id, L[i], "task tagged neither [US-n] nor [shared]");
    if (k === "T" && X[i] === "open") emit("open", id, L[i], "task not done");
    if (k === "XC") emit("open", id, L[i], "exit criterion not ticked");
  }
  if (!total) {
    o.push(`${links ? "check --links: no structural finding in " : "check: nothing open in "}${scope}`);
    return 0;
  }
  o.push(`${links ? "check --links: " : "check: "}${total} finding(s) in ${scope}:${[...counts].map(([t, n]) => ` ${t} ${n}`).join("")}`);
  return 1;
}

// match(q, g): the nodes an id names (find and trace share it)
function match(q: string, g: Rec[]): Node[] {
  const bare = /^(US-|AC-|EC-|TC-|T[0-9])/.test(q);
  return g.filter(
    (r): r is Node =>
      r.t === "N" &&
      (r.key === q ||
        (bare && r.key.endsWith(`:${q}`)) ||
        (r.kind === "change" && /^CR-[0-9]+$/.test(q) && r.key.startsWith(`${q}-`)) ||
        (r.kind === "epic" && q.includes("/") && r.folder.endsWith(`/${q}`))),
  );
}

function trace(roots: string[], g: Rec[], o: string[]): void {
  const loc = new Map<string, string>();
  const par = new Map<string, string[]>();
  const kid = new Map<string, string[]>();
  for (const r of g) {
    if (r.t === "N") {
      if (!loc.has(r.key) || !r.arch) loc.set(r.key, r.loc);
    } else {
      par.set(r.child, [...(par.get(r.child) ?? []), r.parent]);
      kid.set(r.parent, [...(kid.get(r.parent) ?? []), r.child]);
    }
  }
  const walk = (map: Map<string, string[]>, title: string) => {
    const seen = new Set(roots);
    const q = [...seen];
    let n = 0;
    o.push(title);
    for (let h = 0; h < q.length; h++) {
      for (const a of map.get(q[h]) ?? []) {
        if (seen.has(a)) continue;
        seen.add(a);
        q.push(a);
        o.push(`  ${a}  ${loc.get(a) ?? ""}`);
        n++;
      }
    }
    if (!n) o.push("  (none)");
  };
  for (const x of new Set(roots)) o.push(`${x}  ${loc.get(x) ?? ""}`);
  walk(par, "up:");
  walk(kid, "down:");
}

// nextId(kind): next free HR, EP or CR number across every local and remote branch and worktree
function nextId(kind: string, root: string, fail: (m: string) => never): string {
  if (!/^(HR|EP|CR)$/.test(kind)) fail("next-id takes HR, EP or CR");
  const dirs = ["docs/phases", "docs/changes", "docs/archive"];
  const text: string[] = [];
  const refs = git(["for-each-ref", "--format=%(refname:short)", "refs/heads", "refs/remotes"]).stdout.split("\n").filter(Boolean);
  for (const ref of refs) {
    text.push(git(["ls-tree", "-r", "--name-only", ref, "--", ...dirs]).stdout);
    text.push(git(["grep", "-h", "-I", "-o", "-w", "-E", `${kind}-[0-9]+`, ref, "--", ...dirs]).stdout);
    text.push(ref);
  }
  const wts = new Set(
    git(["worktree", "list", "--porcelain"])
      .stdout.split("\n")
      .filter((l) => l.startsWith("worktree "))
      .map((l) => l.slice(9)),
  );
  wts.add(root);
  const walk = (p: string) => {
    text.push(p);
    let ents: fs.Dirent[];
    try {
      ents = fs.readdirSync(p, { withFileTypes: true });
    } catch {
      return;
    }
    for (const e of ents) {
      const c = `${p}/${e.name}`;
      if (e.isDirectory()) walk(c);
      else {
        text.push(c);
        if (!e.isFile()) continue;
        try {
          const s = fs.readFileSync(c, "utf8");
          if (!s.includes("\0")) text.push(s); // grep -I: a binary file has no ids
        } catch {
          // unreadable: grep skips it too
        }
      }
    }
  };
  for (const wt of [...wts].sort(byteCmp)) for (const d of dirs) if (isDir(path.join(wt, d))) walk(`${wt}/${d}`);
  let max = 0n;
  const re = new RegExp(`(?<![A-Za-z0-9_])${kind}-([0-9]+)(?![A-Za-z0-9_])`, "g");
  for (const t of text) for (const m of t.matchAll(re)) if (BigInt(m[1]) > max) max = BigInt(m[1]);
  return `${kind}-${max + 1n}`;
}

// roadmap(argv): ak-roadmap run in the current directory's checkout: { out, err, code }. The cwd moves to its root.
export function roadmap(argv: string[]): { out: string; err: string; code: number } {
  const o: string[] = [];
  const e: string[] = [];
  const fail = (m: string): never => {
    e.push(`Error: ${m}`);
    throw new Exit(2);
  };
  let code = 0;
  try {
    const top = git(["rev-parse", "--show-toplevel"]);
    const root = top.status === 0 ? top.stdout.replace(/\n+$/, "") : shellPwd();
    try {
      process.chdir(root);
    } catch {
      fail(`cannot enter ${root}`);
    }
    const [cmd = "", a1 = "", a2 = ""] = argv;
    switch (cmd) {
      case "status":
        status(root, a1 === "--tsv", o);
        break;
      case "check": {
        const links = a1 === "--links";
        const cover = a1 === "--cover";
        const prefix = scopePrefix(links || cover ? a2 : a1, fail);
        if (!isDir("docs/phases") && !isDir("docs/changes") && !isDir("docs/archive")) {
          o.push("check: no docs/phases/ or docs/changes/ folders; nothing to check");
          break;
        }
        code = check(prefix, links, cover, o);
        break;
      }
      case "find":
      case "trace": {
        if (!a1) fail(`${cmd} needs an id`);
        const g = graph();
        const hits = match(a1, g);
        if (!hits.length) {
          e.push(`${cmd}: no ${a1} under docs/`);
          throw new Exit(1);
        }
        if (cmd === "find") for (const h of hits) o.push(`${h.key}\t${h.loc}`);
        else trace(hits.map((h) => h.key), g, o);
        break;
      }
      case "next-id":
        o.push(nextId(a1, root, fail));
        break;
      case "-h":
      case "--help":
      case "help":
        return { out: USAGE, err: "", code: 0 };
      default:
        return { out: "", err: USAGE, code: 2 };
    }
  } catch (x) {
    if (!(x instanceof Exit)) throw x;
    code = x.code;
  }
  const lines = (a: string[]) => a.map((l) => `${l}\n`).join("");
  return { out: lines(o), err: lines(e), code };
}
