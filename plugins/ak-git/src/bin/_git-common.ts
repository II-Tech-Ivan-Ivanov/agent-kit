// Imported by ak-git-sync and ak-cleanup-worktrees: config, default branch, landed and
// removal tests; ak-pr-wait and ak-forge's GitHub merge use deleteRemoteHead. git runs in process.cwd() (the primary
// checkout) unless a function names a dir. The caller's globals of the bash file are the Ctx fields.
import * as fs from "node:fs";
import * as path from "node:path";
import { fileURLToPath } from "node:url";
import { akConfig, alive, at, branchMatch, devFallback, procSource, run, runBin, text, unattendedGit } from "../lib.ts";

unattendedGit(); // git and gh run unattended here (hooks, skills): fail instead of waiting on a credential prompt

export interface Ctx {
  primary: string; // the primary checkout
  def: string; // the default (development) branch
  up: string; // origin/<def>
  prod: string; // branchStrategy.production, else main
  wtRoot: string; // worktrees.root, absolute
  protected: string[]; // protectedBranches entries
  dry?: boolean; // --dry-run: change nothing
  offline?: boolean; // no forge calls
  cwds?: [string, string][]; // [pid, cwd] of running processes (lib cwds())
  unknown?: boolean; // this OS cannot list processes: nothing is removed
}

const g = (args: string[], cwd?: string) => run("git", args, { cwd });
const out = (args: string[], cwd?: string) => g(args, cwd).stdout.replace(/\n+$/, "");
const ok = (args: string[], cwd?: string) => g(args, cwd).status === 0;

// gitDefaults(dir, primary): def, up, prod and wtRoot; a relative worktrees.root resolves under primary.
export function gitDefaults(dir: string, primary: string): Pick<Ctx, "def" | "up" | "prod" | "wtRoot"> {
  const cfg = akConfig(dir);
  let def = text(at(cfg, "branchStrategy", "development"));
  if (!def) def = out(["-C", dir, "symbolic-ref", "--short", "-q", "refs/remotes/origin/HEAD"]);
  if (!def) def = devFallback(cfg) ?? "";
  def = def.replace(/^origin\//, "") || "main";
  const prod = text(at(cfg, "branchStrategy", "production")) || "main";
  // "./wt/" names the same folder as "wt": git lists worktree paths without either, and they are matched by prefix
  let wtRoot = (text(at(cfg, "worktrees", "root")) || ".claude/worktrees").replace(/^(\.\/)+|\/+$/g, "");
  if (!path.isAbsolute(wtRoot)) wtRoot = `${primary}/${wtRoot}`;
  return { def, up: `origin/${def}`, prod, wtRoot };
}

// RELEASE_GLOB: always protected here, config or not; a protectedBranches entry adds to it.
export const RELEASE_GLOB = "release/*";
// isProtected(b): the default, the production branch, a protectedBranches entry or glob, or a release/* branch; such a
// branch and its worktree are never removed or deleted.
export const isProtected = (b: string, c: Ctx): boolean => branchMatch(b, [RELEASE_GLOB, c.def, c.prod, ...c.protected]);

// prTip(b): the head commit of its latest merged PR; "" when none, offline or the forge call fails.
export function prTip(b: string, c: Ctx): string {
  if (c.offline) return "";
  const forge = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../bin/ak-forge");
  try {
    return text(at(JSON.parse(runBin(forge, ["pr", "list", "--state", "merged", "--head", b]).stdout), 0, "headSha"));
  } catch {
    return "";
  }
}

// landed(b): the default branch contains it, its tree equals a recent default tree, or its remote is gone after a merged
// PR whose head is the tip (squash merges); feat/<slug>-<role> lands when the merged feature PR's tip has it. An
// ancestor with no commits of its own is not landed work: every caller also checks fresh().
export function landed(b: string, c: Ctx): boolean {
  if (ok(["merge-base", "--is-ancestor", b, c.up])) return true;
  // Its tree is the default's tip or a recent one's: squash-merged after the default was merged into it, found offline.
  // shortcut: a branch that only reverts the default's last commits matches too; rare.
  const tree = out(["rev-parse", "-q", "--verify", `${b}^{tree}`]);
  if (tree && out(["log", "-100", "--format=%T", c.up]).split("\n").includes(tree)) return true;
  if (out(["for-each-ref", "--format=%(upstream:track)", `refs/heads/${b}`]) === "[gone]") {
    const tip = prTip(b, c);
    if (tip === out(["rev-parse", b])) return true;
    // The forge rebased it before merging (GitLab ff/rebase_merge): new shas, but merging it into the default changes
    // nothing. A git without merge-tree --write-tree (before 2.38) fails it, so the branch is kept.
    if (tip) {
      const m = g(["merge-tree", "--write-tree", c.up, b]);
      if (m.status === 0 && m.stdout.split("\n")[0] === out(["rev-parse", "-q", "--verify", `${c.up}^{tree}`])) return true;
    }
  }
  let pre = b;
  while (/\/[\s\S]*-/.test(pre)) {
    pre = pre.slice(0, pre.lastIndexOf("-"));
    const tip = prTip(pre, c);
    if (tip && ok(["cat-file", "-e", `${tip}^{commit}`]) && ok(["merge-base", "--is-ancestor", b, tip])) return true;
  }
  return false;
}

// REGEN_DIRS: ignored output a build or install recreates, so worktree removal may drop it. Every other ignored file
// (.env.local, local config, notes) keeps the worktree: git worktree remove deletes it silently.
export const REGEN_DIRS = String.raw`node_modules|\.venv|venv|dist|build|\.next|target|__pycache__|\.turbo|coverage`;

// ignoredLocal(wt): the first five ignored paths outside REGEN_DIRS and links to the primary copy (cleanup makes them),
// each followed by a space; "" = safe to remove.
export function ignoredLocal(wt: string, c: Ctx): string {
  const regen = new RegExp(`(^|/)(${REGEN_DIRS})/`);
  const paths = g(["-C", wt, "status", "--porcelain", "--ignored=matching", "--untracked-files=all"])
    .stdout.split("\n")
    .filter((l) => l.startsWith("!! "))
    .map((l) => l.slice(3))
    .filter((p) => !regen.test(p))
    .filter((p) => {
      try {
        return fs.readlinkSync(`${wt}/${p}`) !== `${c.primary}/${p}`;
      } catch {
        return true;
      }
    });
  return paths
    .slice(0, 5)
    .map((p) => `${p} `)
    .join("");
}

// recent(wt): a file changed in the last 30 minutes (node_modules and .git skipped); a new checkout counts as changed.
export function recent(wt: string): boolean {
  const since = Date.now() - 30 * 60 * 1000;
  const walk = (p: string): boolean => {
    let st: fs.Stats;
    try {
      st = fs.lstatSync(p);
    } catch {
      return false;
    }
    if (st.mtimeMs > since) return true;
    if (!st.isDirectory()) return false;
    let names: string[] = [];
    try {
      names = fs.readdirSync(p);
    } catch {
      return false;
    }
    return names.some((n) => n !== "node_modules" && n !== ".git" && walk(path.join(p, n)));
  };
  return walk(wt);
}

// fresh(b): it has no commits of its own: it never moved since it was created (one reflog entry, so a fast-forward-merged
// branch still counts as landed), no merged PR has it as head, and it is still the default tip or was created in the last
// 30 minutes. worktree-* session hosts are left to the live-process check.
export function fresh(b: string, c: Ctx): boolean {
  if (b.startsWith("worktree-")) return false;
  const log = out(["reflog", "show", "--date=unix", "--format=%gd", `refs/heads/${b}`, "--"]);
  if (log.split("\n").filter((l) => l !== "").length > 1) return false;
  const t = Number(log.slice(log.lastIndexOf("@{") + 2).replace(/\}$/, ""));
  const atTip = out(["rev-parse", "-q", "--verify", `${b}^{commit}`]) === out(["rev-parse", "-q", "--verify", `${c.up}^{commit}`]);
  if (!atTip && !(log.includes("@{") && Number.isInteger(t) && t > Date.now() / 1000 - 1800)) return false;
  return prTip(b, c) === "";
}

// locked(wt): git worktree list marks it locked (Claude Code locks a running agent's). A lock naming "(pid N" whose
// process is gone is stale: released (kept under dry), false. Kept as locked where this OS can't list processes.
export function locked(wt: string, c: Ctx): boolean {
  let p = "";
  let why: string | undefined;
  for (const l of out(["worktree", "list", "--porcelain"]).split("\n")) {
    if (l.startsWith("worktree ")) p = l.slice(9);
    else if (l.startsWith("locked") && p === wt && why === undefined) why = `x${l.slice(6)}`;
  }
  if (why === undefined) return false;
  const m = /\(pid ([0-9]+)/.exec(why);
  if (m && procSource() !== "none" && !alive(m[1]) && (c.dry || ok(["worktree", "unlock", wt]))) return false;
  return true;
}

// unlandedWhy(b): why an unlanded branch is kept, for the reports.
export const unlandedWhy = (b: string, c: Ctx): string =>
  `${out(["rev-list", "--count", `${c.up}..${b}`])} commit(s) not in ${c.def}, last: ${out(["log", "-1", "--format=%s", b])}`;

// wtHolders(wt): pids in c.cwds working inside it that still run.
export const wtHolders = (wt: string, c: Ctx): string[] =>
  (c.cwds ?? []).filter(([, d]) => d === wt || d.startsWith(`${wt}/`)).map(([pid]) => pid).filter((pid) => alive(pid));

// wtVerdict(wt, br): the one removal ladder of ak-git-sync and ak-cleanup-worktrees: "remove", or "<kind>\t<reason>"
// (or "<kind>") for the first rule that keeps it: protected, locked, held (pids), dirty (first five status lines),
// detached (commits not in the default), unlanded, recent, fresh, ignored (paths), unchecked (c.unknown).
export function wtVerdict(wt: string, br: string, c: Ctx): string {
  if (br && isProtected(br, c)) return `protected\t${br}`;
  if (locked(wt, c)) return "locked";
  const held = wtHolders(wt, c).join(" ");
  if (held) return `held\t${held}`;
  const dirty = g(["-C", wt, "status", "--short"]).stdout.split("\n").filter((l) => l !== "").slice(0, 5).join(" ");
  if (dirty) return `dirty\t${dirty}`;
  if (!br) {
    if (!ok(["-C", wt, "merge-base", "--is-ancestor", "HEAD", c.up])) return "detached";
  } else if (!landed(br, c)) return `unlanded\t${unlandedWhy(br, c)}`;
  if (recent(wt)) return "recent";
  if (br && fresh(br, c)) return "fresh";
  const ign = ignoredLocal(wt, c).replace(/ $/, "");
  if (ign) return `ignored\t${ign}`;
  if (c.unknown) return "unchecked";
  return "remove";
}

// deleteRemoteHead(head, oid, crossRepo): after a merge, deletes origin's <head> unless it is a fork's, has shell
// characters, is already gone or its tip is no longer the merged sha. "deleted remote branch <head>" or "kept remote
// branch <head>: <why>". Protection is the caller's check; never touches a local branch or worktree.
export function deleteRemoteHead(head: string, oid: string, crossRepo: boolean): string {
  const kept = (why: string) => `kept remote branch ${head}: ${why}`;
  if (!/^[A-Za-z0-9._/-]+$/.test(head)) return kept("the name holds shell characters");
  if (crossRepo) return kept("the PR comes from a fork");
  const ls = g(["ls-remote", "origin", `refs/heads/${head}`]);
  if (ls.status !== 0) return kept(`git ls-remote failed: ${ls.stderr.split("\n")[0]}`);
  const tip = ls.stdout.split(/\s/)[0];
  if (!tip) return kept("already gone");
  if (tip !== oid) return kept(`its tip moved after the merge (${tip.slice(0, 7)})`);
  const p = g(["push", "-q", "origin", "--delete", head]);
  return p.status === 0 ? `deleted remote branch ${head}` : kept(`delete failed: ${p.stderr.split("\n")[0]}`);
}
