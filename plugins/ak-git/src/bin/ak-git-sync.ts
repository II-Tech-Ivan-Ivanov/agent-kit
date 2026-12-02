// Land origin/<default> in the primary checkout and the current worktree, then drop local branches
// and idle worktrees whose work is already in it. Usage: ak-git-sync [--dry-run | --print-config | --is-protected <branch>]
// --print-config prints the resolved config as key=value lines for the ak-git skills and exits (no fetch).
// A sync ends with `warning:` lines (plugins changed: run /reload-plugins; a squashed promotion), exit code unchanged.
// --is-protected exits 0 when <branch> is the default, the production branch, release/* or matches a protectedBranches
// entry or glob (never deleted: ak-forge pr merge --delete-branch asks it), 1 when not, 2 on a usage error or outside a
// repository (no fetch).
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";
import { akConfig, at, branchMatch, cmdShim, cwds, run as spawn, text } from "../lib.ts";
import { type Ctx, fresh, gitDefaults, isProtected, landed, RELEASE_GLOB, unlandedWhy, wtVerdict } from "./_git-common.ts";

const say = (s: string) => process.stdout.write(`${s}\n`);
const out = (args: string[]) => spawn("git", args).stdout.replace(/\n+$/, "");
// git with the terminal's stdout and stderr, as the bash script ran it; true on exit 0
const pass = (args: string[], quiet = false) =>
  spawnSync("git", args, { stdio: ["ignore", "inherit", quiet ? "ignore" : "inherit"] }).status === 0;

const a = process.argv.slice(2);
const dry = a[0] === "--dry-run";
const pc = a[0] === "--print-config";
const ip = a[0] === "--is-protected" ? (a[1] ?? "") : "";
if (a[0] === "--is-protected" && !ip) {
  process.stderr.write("usage: ak-git-sync --is-protected <branch>\n");
  process.exit(2);
}
const top = spawn("git", ["rev-parse", "--show-toplevel"]);
process.stderr.write(top.stderr);
if (top.status !== 0) process.exit(ip ? 2 : 1); // --is-protected: unknown is never "not protected"
const here = top.stdout.replace(/\n+$/, "");
const primary = /^worktree (.*)$/m.exec(out(["worktree", "list", "--porcelain"]))?.[1] ?? "";
const cfg = akConfig(here);
const pb = at(cfg, "protectedBranches");
const c: Ctx = { primary, protected: Array.isArray(pb) ? pb.map(text) : [], ...gitDefaults(here, primary), dry };
if (ip) process.exit(isProtected(ip, c) ? 0 : 1);
if (pc) {
  const ci = at(cfg, "release", "requireCleanCI") === false ? "false" : "true";
  say(
    [`default=${c.def}`, `production=${c.prod}`, `protected=${c.protected.join(" ")}`, `worktrees_root=${c.wtRoot}`,
      `code_health=${text(at(cfg, "git", "codeHealthWorkflow"))}`, `require_clean_ci=${ci}`, `primary=${primary}`].join("\n"),
  );
  process.exit(0);
}
const didLines: string[] = [];
const keptLines: string[] = [];
const did = (s: string) => didLines.push(s);
const kept = (s: string) => keptLines.push(s);
// run: a git change, or under --dry-run the line naming it
const run = (args: string[], quiet = false) => (dry ? (say(`  would: git ${args.join(" ")}`), true) : pass(args, quiet));
const warnLines: string[] = [];

if (!pass(["fetch", "origin", "--prune", "--quiet"])) {
  say("git fetch origin failed (credential prompts are off: load the SSH key into the agent, or run gh auth setup-git)");
  process.exit(1);
}
if (spawn("git", ["rev-parse", "-q", "--verify", c.up]).status !== 0) {
  say(`${c.up} not found (set branchStrategy.development in .agent-kit/config.json to a branch that exists on origin)`);
  process.exit(1);
}
if (!dry) pass(["worktree", "prune"]);

function installIfNeeded(d: string, before: string): void {
  const has = (f: string) => fs.existsSync(path.join(d, f));
  const cmd = has("pnpm-lock.yaml") ? "pnpm install --frozen-lockfile --silent"
    : has("package-lock.json") ? "npm ci --silent"
    : has("yarn.lock") ? "yarn install --frozen-lockfile --silent"
    : "";
  if (!cmd) return;
  const changed = out(["-C", d, "diff", "--name-only", before, "HEAD"]).split("\n");
  if (!changed.some((f) => /(^|\/)(package\.json|pnpm-lock\.yaml|package-lock\.json|yarn\.lock)$/.test(f))) return;
  const [bin, ...args] = cmd.split(" ");
  // Windows: pnpm/npm/yarn are .cmd shims, which only cmd.exe starts (cmdShim; no shell: true, DEP0190)
  const sh = cmdShim(bin, args);
  const r = spawnSync(sh.cmd, sh.args, { cwd: d, env: { ...process.env, CI: "true" }, stdio: "inherit", windowsVerbatimArguments: sh.verbatim });
  if (r.status === 0) did(`${d}: dependencies reinstalled (lockfile changed)`);
  else kept(`${d}: '${cmd}' failed, run it by hand`);
}

function mergeDefault(d: string): boolean {
  if (run(["-C", d, "merge", "--quiet", "--no-edit", c.up])) return true;
  pass(["-C", d, "merge", "--abort"], true);
  kept(`${d}: conflict merging ${c.up}, aborted and tree restored`);
  return false;
}

function land(d: string, label: string): void {
  const br = out(["-C", d, "branch", "--show-current"]);
  const before = out(["-C", d, "rev-parse", "HEAD"]);
  if (!br) return void kept(`${label}: detached HEAD, not touched`);
  if (br !== c.def && isProtected(br, c)) return void kept(`${label}: on protected branch ${br}, not touched`);
  // ff-only on the default branch is safe on a dirty tree: git refuses if a dirty file would change.
  const st = spawn("git", ["-C", d, "status", "--short"]).stdout;
  if (br !== c.def && st) return void kept(`${label} (${br}): dirty, not updated: ${st.replace(/\n/g, " ")}`);
  if (br === c.def) {
    if (!run(["-C", d, "merge", "--ff-only", "--quiet", c.up], true)) {
      return void kept(`${label}: could not fast-forward ${c.def} (diverged, or uncommitted files overlap the incoming changes)`);
    }
  } else if (br.startsWith("worktree-")) {
    if (!mergeDefault(d)) return;
  } else if (landed(br, c) && !fresh(br, c)) {
    const host = `worktree-${path.basename(d)}`;
    if (spawn("git", ["rev-parse", "-q", "--verify", host]).status === 0) {
      if (run(["-C", d, "checkout", "--quiet", host]) && mergeDefault(d) && run(["branch", "-D", "--quiet", br])) {
        did(`${label}: merged branch ${br} deleted, back on ${host}`);
      }
    } else if (run(["-C", d, "checkout", "--quiet", "--detach", c.up]) && run(["branch", "-D", "--quiet", br])) {
      // No host branch to return to (session worktrees are born detached); the default itself is
      // checked out in the primary, so detach here, then the merged branch can be deleted.
      did(`${label}: merged branch ${br} deleted, detached at ${c.up}`);
    }
  } else if (!mergeDefault(d)) return;
  const after = out(["-C", d, "rev-parse", "HEAD"]);
  const cur = out(["-C", d, "branch", "--show-current"]) || "detached";
  if (before === after) did(`${label} (${cur}): already at ${after.slice(0, 8)}`);
  else {
    did(`${label} (${cur}): ${before.slice(0, 8)} -> ${after.slice(0, 8)}`);
    installIfNeeded(d, before);
    // the owner's marketplace loads plugins in place from the primary: a session keeps the old hook paths until a reload
    const plug = /^(plugins\/[^/]+\/(hooks|\.claude-plugin)\/|\.claude-plugin\/marketplace\.json$)/m;
    if (d === primary && plug.test(out(["-C", d, "diff", "--name-only", before, after]))) {
      warnLines.push("plugins changed: run /reload-plugins");
    }
  }
}

const onPrimary = out(["-C", primary, "branch", "--show-current"]);
if (onPrimary === c.def) land(primary, "primary");
else kept(`primary: on ${onPrimary}, not touched`);
if (here !== primary) land(here, "this worktree");

// [pid, cwd] of every process; unknown when this OS can't tell (Windows), so no worktree is removed.
c.cwds = cwds();
c.unknown = c.cwds === undefined;
const list = () => out(["worktree", "list", "--porcelain"]).split("\n");
for (const w of list().filter((l) => l.startsWith("worktree ")).map((l) => l.slice(9))) {
  if (w === primary || w === here) continue;
  if (!w.startsWith(`${c.wtRoot}/`)) {
    kept(`worktree ${w}: outside ${c.wtRoot}, not touched`);
    continue;
  }
  const br = out(["-C", w, "branch", "--show-current"]);
  const v = wtVerdict(w, br, c);
  const kind = v.split("\t")[0];
  const why = v.slice(v.indexOf("\t") + 1);
  const msg: Record<string, string> = {
    protected: `worktree ${w}: on protected branch ${br}`,
    locked: `worktree ${w} (${br || "detached"}): locked (a running agent or git worktree lock holds it)`,
    held: `worktree ${w} (${br}): a process is running inside it`,
    dirty: `worktree ${w} (${br}): dirty: ${why}`,
    detached: `worktree ${w}: detached with commits not in ${c.def}`,
    unlanded: `worktree ${w} (${br}): ${why}`,
    recent: `worktree ${w} (${br || "detached"}): recently active (a file changed in the last 30 minutes)`,
    fresh: `worktree ${w} (${br}): fresh, no commits yet`,
    ignored: `worktree ${w} (${br}): holds ignored files that removing it would delete: ${why}`,
    unchecked: `worktree ${w} (${br || "detached"}): this OS cannot show whether a process uses it`,
  };
  if (kind !== "remove") {
    kept(msg[kind]);
    continue;
  }
  if (!run(["worktree", "remove", w])) {
    kept(`worktree ${w}: git refused to remove it`);
    continue;
  }
  if (br) run(["branch", "-D", "--quiet", br]);
  did(`removed idle worktree ${w}${br ? ` and branch ${br}` : ""}`);
}

const checkedOut = list().filter((l) => l.startsWith("branch ")).map((l) => l.slice(7).replace("refs/heads/", ""));
for (const b of out(["for-each-ref", "--format=%(refname:short)", "refs/heads"]).split(/\s+/).filter(Boolean)) {
  if (branchMatch(b, [RELEASE_GLOB])) {
    kept(`branch ${b}: release branches are kept`);
    continue;
  }
  if (isProtected(b, c) || checkedOut.includes(b)) continue;
  if (!landed(b, c)) kept(`branch ${b}: ${unlandedWhy(b, c)}`);
  else if (fresh(b, c)) kept(`branch ${b}: fresh, no commits yet`);
  else if (run(["branch", "-D", "--quiet", b])) did(`deleted branch ${b}`);
}

// A squashed promotion: origin/<prod> is not in the development branch, and its tree equals a development commit it
// does not contain (a merge-commit promotion contains that commit; the -s ours fix puts production into development).
// Only with branchStrategy.production set: c.prod falls back to main, and a missing key does nothing (constitution II).
const prodRef = `origin/${c.prod}`;
if (text(at(cfg, "branchStrategy", "production")) && c.prod !== c.def &&
  spawn("git", ["rev-parse", "-q", "--verify", prodRef]).status === 0) {
  const mb = out(["merge-base", prodRef, c.up]);
  const tree = out(["rev-parse", `${prodRef}^{tree}`]);
  // shortcut: only the last 500 development commits are compared, enough for a promotion not yet healed; a later
  // commit and its revert on development can recreate the promoted tree and warn falsely (needs an ancestry check)
  const trees = mb && mb !== out(["rev-parse", prodRef]) ? out(["log", "-n", "500", "--format=%T", `${mb}..${c.up}`]) : "";
  if (trees.split("\n").includes(tree)) {
    warnLines.push(`${prodRef} holds a squashed promotion of ${c.def}: merge it into ${c.def} with ` +
      `'git merge -s ours ${prodRef}' through a PR, and merge that PR with a merge commit, not /merge-pr (it squashes, ` +
      `which drops the second parent): on the owner's go, gh pr merge <n> --merge --match-head-commit <sha> ` +
      `--subject "<title> (#<n>)" --body "<body>"; promote with a merge commit too, never a squash`);
  }
}

say(`${c.up}: ${out(["rev-parse", "--short", c.up])} ${out(["log", "-1", "--format=%s", c.up])}`);
if (dry) say("(dry run: nothing changed but git fetch --prune; 'would:' lines above are the planned actions)");
say("done:");
for (const l of didLines) say(`  ${l}`);
say("kept:");
if (keptLines.length) for (const l of keptLines) say(`  ${l}`);
else say("  nothing");
for (const l of warnLines) say(`warning: ${l}`);
