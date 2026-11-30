// ak-guard hook check block-commit-on-main (hooks/main.mjs PreToolUse block-commit-on-main)
// event: PreToolUse matcher: Bash decisions: deny|pass fails: open
// writes: none network: none switch: none
// Protected branches (protectedBranches names or globs, branchStrategy development/production) change only via PR/MR: denies `git commit` (also detached HEAD or a `$VAR` dir; behind env/nice/timeout/..., in sh -c), pushes to them and local merge, pull, rebase, cherry-pick, revert, am on them.

import {
  abspath,
  at,
  akConfig,
  bashLines,
  bashSrc,
  branchMatch,
  CS,
  deny,
  fsPath,
  git,
  grepE,
  homeDir,
  protectedNames,
  Q,
  type Payload,
  type Result,
  shellPayloads,
  shellPwd,
  skipWrappers,
  SP,
  text,
  U,
  gitArgs,
  isGit,
} from "../lib.ts";

// A decision ends the check at once, as the bash hook's deny() exited.
class Exit {
  r: Result | undefined;
  constructor(r: Result | undefined) {
    this.r = r;
  }
}
const stop = (r: Result | undefined): never => {
  throw new Exit(r);
};

const out = (r: { status: number | null; stdout: string }): string => (r.status === 0 ? r.stdout.replace(/\n+$/, "") : "");
const gitIn = (dir: string, ...args: string[]) => git(["-C", fsPath(dir), ...args]);

export default function blockCommitOnMain(p: Payload): Result | undefined {
  const command = text(at(p, "tool_input", "command"));
  const cwd = text(at(p, "cwd"));
  // quotes and case aside (g''it, "git", GIT, git.exe are git too)
  if (!/git/i.test(command.replace(/['"\\]/g, ""))) return;
  try {
    guard(command, cwd);
  } catch (e) {
    if (e instanceof Exit) return e.r;
    throw e;
  }
}

function guard(command: string, cwd: string): void {
  const session = cwd || shellPwd();
  const moved = new Map<string, string>();
  const genv = grepE(command.replace(/["']/g, ""), /(^|[;&|()\s])GIT_(DIR|WORK_TREE)=/);

  // abs <path> <dir>: <path> from <dir>; a bare ~ or $HOME is the home dir.
  const abs = (p: string, dir: string): string => abspath(["~", "$HOME", "${HOME}"].includes(p) ? homeDir() : p, dir);
  // protectedIn(dir): the protected names and globs; an unresolved `$VAR` dir has no config of its own, so the
  // session cwd's config decides.
  const protectedIn = (from: string): string[] => protectedNames(akConfig(fsPath(from.includes("$") ? session : from)));
  const symref = (dir: string): string => out(gitIn(dir, "symbolic-ref", "--short", "-q", "HEAD"));

  // check(dir, branch): deny a commit in dir when its branch (else the checked-out one) is protected, detached or
  // unresolved.
  const check = (dir: string, branch: string): void => {
    const prot = protectedIn(dir);
    if (!prot.length) return;
    if (dir.includes("$"))
      stop(deny(`Blocked git commit: cannot resolve the target repo (${dir}). Use a literal absolute path in \`git -C /abs/path commit\`.`));
    // symbolic-ref names unborn branches too (rev-parse prints HEAD there); empty = detached or non-repo.
    if (!branch) branch = symref(dir);
    if (!branch)
      stop(deny(`Blocked git commit in detached HEAD or a non-repo (${dir}). Checkout a branch first: \`git checkout -b feat/your-feature\`.`));
    if (branchMatch(branch, prot))
      stop(
        deny(
          `Blocked git commit on protected branch '${branch}' (${dir}). Work must happen on a feature branch. Work parked on '${branch}' ships with /commit-pr; otherwise create one: \`git checkout -b feat/your-feature\`.`,
        ),
      );
  };

  // refuse(dir, branch): deny when branch is protected for dir.
  const refuse = (dir: string, b: string): void => {
    if (b && branchMatch(b, protectedIn(dir)))
      stop(deny(`Protected branch ${b} changes only through a PR/MR: work on a branch in your own worktree (/commit-pr moves work there).`));
  };

  // here(dir, sub): the branch git <sub> works on in dir: a checkout/switch earlier on the line, else HEAD's; empty
  // when detached. An unresolved dir denies once any branch is protected.
  const here = (dir: string, sub: string): string => {
    if (dir.includes("$")) {
      if (protectedIn(dir).length)
        stop(deny(`Blocked git ${sub}: cannot resolve the target repo (${dir}). Use a literal absolute path in \`git -C /abs/path ${sub}\`.`));
      return "";
    }
    return moved.get(dir) || symref(dir);
  };

  // guardPush(dir, args): deny a push whose destination is a protected branch: a refspec's <dst> (or its name, HEAD =
  // the current branch, also with --delete), the current branch's push target without a refspec, and every local
  // branch for --all, --branches, --mirror or a * refspec.
  const guardPush = (d: string, args: string[]): void => {
    let all = false;
    let del = false;
    const pos: string[] = [];
    for (let i = 0; i < args.length; i++) {
      const a = args[i].replaceAll(SP, " ");
      if (["--repo", "-o", "--push-option", "--receive-pack", "--exec"].includes(a)) i++;
      else if (["--all", "--branches", "--mirror"].includes(a)) all = true;
      else if (a === "-d" || a === "--delete") del = true;
      else if (!a.startsWith("-")) pos.push(a);
    }
    if (pos.length <= 1 && !all) {
      const b = here(d, "push");
      if (!b) return;
      const r = gitIn(d, "rev-parse", "--abbrev-ref", "--symbolic-full-name", `${b}@{push}`);
      const dst = r.status === 0 ? r.stdout.replace(/\n+$/, "").replace(/^[^/]*\//, "") : b;
      refuse(d, dst);
      refuse(d, b);
      return;
    }
    for (let a of pos.slice(1)) {
      a = a.replace(/^\+/, "");
      let dst = del ? a : a.slice(a.indexOf(":") + 1);
      if (dst === "HEAD") dst = here(d, "push");
      dst = dst.replace(/^refs\/heads\//, "");
      if (/[$`]/.test(dst) || dst.includes(CS) || dst.includes(Q)) {
        if (protectedIn(d).length) stop(deny(`Blocked git push: cannot resolve the target branch (${a}). Name the branch literally.`));
      } else if (dst.includes("*")) all = true;
      else refuse(d, dst);
    }
    if (!all) return;
    if (d.includes("$")) {
      here(d, "push");
      return;
    }
    for (const b of gitIn(d, "for-each-ref", "--format=%(refname:short)", "refs/heads").stdout.split("\n")) refuse(d, b);
  };

  // guardLocal(dir, sub, args): deny git merge|pull|rebase|cherry-pick|revert|am making commits on a protected
  // branch. Pass: --abort/--quit; merge and pull --ff-only; cherry-pick/revert -n; a merge of origin/<branch> that
  // fast-forwards; a rebase of another branch (its second argument) onto anything.
  const guardLocal = (d: string, sub: string, args: string[]): void => {
    let ff = false;
    let noff = false;
    let root = false;
    const pos: string[] = [];
    for (let i = 0; i < args.length; i++) {
      const a = args[i].replaceAll(SP, " ");
      if (a === "--abort" || a === "--quit") return;
      if (a === "--ff-only") ff = true;
      else if (a === "--no-ff") noff = true;
      else if (a === "--root") root = true;
      else if (a === "-n" || a === "--no-commit") {
        if (sub === "cherry-pick" || sub === "revert") return;
      } else if (["-m", "-F", "--file", "--message", "-s", "--strategy", "-X", "--strategy-option", "--onto", "-x", "--exec"].includes(a)) i++;
      else if (!a.startsWith("-")) pos.push(a);
    }
    if ((sub === "merge" || sub === "pull") && ff) return;
    let b = "";
    if (sub === "rebase") {
      if (pos.length >= 2) b = pos[1];
      else if (root && pos.length === 1) b = pos[0];
    }
    if (!b) b = here(d, sub);
    if (!b) return;
    if (sub === "merge" && !noff && pos.length === 1 && (pos[0] === `origin/${b}` || pos[0] === `refs/remotes/origin/${b}`)) {
      if (gitIn(d, "merge-base", "--is-ancestor", `refs/heads/${b}`, pos[0]).status === 0) return;
    }
    refuse(d, b);
  };

  // scan(command, dir, depth): each git command is checked in its own dir: the cd before it (bashLines; U =
  // unknown), then its -C options. Quoted words keep spaces as SP; a $(...) word is @CS@ (unresolved). Wrappers
  // (env and its options, command, exec, time, nohup, nice, timeout) are skipped; a shell -c payload is scanned
  // again from the dir the shell runs in (3 levels deep). A git checkout or switch earlier on the line moves that
  // dir's later commands: -b/-B/-c/-C/--orphan <name> to that branch, a protected name to it; a path or any other
  // name leaves the branch as it is.
  const scan = (cmd: string, dir: string, depth: number): void => {
    for (const line of bashLines(bashSrc(cmd))) {
      const tab = line.indexOf("\t");
      const ldir = line.slice(0, tab);
      const w = line
        .slice(tab + 1)
        .split(/[ \t\n]+/)
        .filter(Boolean);
      let d = ldir === "" ? dir : ldir.includes(U) || ldir.includes(CS) || ldir.includes(Q) ? "$DIR" : abs(ldir.replaceAll(SP, " "), dir);
      const sw = skipWrappers(w);
      if (sw.chdir) d = "$DIR";
      const g = w[sw.k] ?? "";
      const base = g.slice(g.lastIndexOf("/") + 1);
      if (/^(ba|z|da|k)?sh$/.test(base)) {
        for (let j = sw.k + 1; j < w.length && w[j].startsWith("-"); j++) {
          if (/^-[A-Za-z0-9]*c[A-Za-z0-9]*$/.test(w[j]) && depth < 3) {
            for (const pl of shellPayloads(cmd)) scan(pl, d, depth + 1);
            break;
          }
        }
        continue;
      }
      if (!isGit(g)) continue;
      const ga = gitArgs(w, sw.k, d, abs);
      let i = ga.i;
      d = genv ? "$GIT_DIR" : ga.dir;
      const rest = w.slice(i + 1);
      switch (ga.sub) {
        case "checkout":
        case "switch":
          for (i = i + 1; i < w.length; i++) {
            const a = w[i].replaceAll(SP, " ");
            if (["-b", "-B", "-c", "-C", "--orphan"].includes(a)) {
              const n = w[i + 1] ?? "";
              if (!/[$`]/.test(n) && !/@[CQ][\s\S]*@/.test(n)) moved.set(d, n);
              break;
            }
            if (a === "--") break;
            if (a.startsWith("-")) continue;
            if (branchMatch(a, protectedIn(d))) moved.set(d, a);
            break;
          }
          break;
        case "commit":
          check(d, moved.get(d) ?? "");
          break;
        case "push":
          guardPush(d, rest);
          break;
        case "merge":
        case "pull":
        case "rebase":
        case "cherry-pick":
        case "revert":
        case "am":
          guardLocal(d, ga.sub, rest);
      }
    }
  };
  scan(command, session, 0);
}
