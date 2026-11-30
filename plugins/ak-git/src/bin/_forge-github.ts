// ak-forge's GitHub backend (the twin of _forge-gitlab.ts): one function per verb and the only code that runs gh.
// ak-forge parses and checks the arguments; an empty one means "not given". A failing gh call ends in fail (exit 1 with
// its first stderr line); a text built here (the default merge subject) goes through clean.
import { run } from "../lib.ts";
import { alt, call, clean, cut, die, err, fail, forge, json, nul, out, tail150 } from "./_forge.ts";

type Obj = Record<string, unknown>;
const gh = (args: string[]) => call("gh", args);
const opt = (flag: string, v: string): string[] => (v ? [flag, v] : []);

export const cli = "gh";
export const login = (): string => "gh auth login";
process.env.GH_PROMPT_DISABLED = "1";

// forgeRef(ref): the PR number of a PR URL, else undefined.
export const forgeRef = (ref: string): string | undefined =>
  /^https:\/\/github\.com\/[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+\/pull\/([0-9]+)([/?#].*)?$/.exec(ref)?.[1];

export const forgeAuth = (): boolean => run("gh", ["auth", "status"]).status === 0;

export const forgeMe = (): void => out(gh(["api", "user", "--jq", ".login"]).stdout);

const VIEW = "number,title,url,state,isDraft,author,headRefName,baseRefName,headRefOid,isCrossRepository,mergeCommit,mergeable,mergeStateStatus";

// forgePrView(n): the normalised PR view; n empty: the current branch's PR.
export function forgePrView(n: string): Obj {
  const v = JSON.parse(gh(["pr", "view", ...(n ? [n] : []), "--json", VIEW]).stdout) as Obj;
  const ms = v.mergeStateStatus;
  return {
    number: nul(v.number),
    title: nul(v.title),
    url: nul(v.url),
    state: nul(v.state),
    draft: nul(v.isDraft),
    author: nul((v.author as Obj | null)?.login),
    head: nul(v.headRefName),
    base: nul(v.baseRefName),
    headSha: nul(v.headRefOid),
    crossRepo: nul(v.isCrossRepository),
    mergeCommit: alt((v.mergeCommit as Obj | null)?.oid, null),
    mergeState: v.mergeable !== "MERGEABLE" && (ms === "CLEAN" || ms === "HAS_HOOKS") ? "UNKNOWN" : nul(ms),
  };
}

export function forgePrList(head: string, base: string, state: string, limit: string): void {
  const args = ["pr", "list", ...opt("--head", head), ...opt("--base", base), ...opt("--state", state), ...opt("--limit", limit)];
  const l = JSON.parse(gh([...args, "--json", "number,title,url,state,headRefName,headRefOid"]).stdout) as Obj[];
  json(l.map((p) => ({ number: nul(p.number), title: nul(p.title), url: nul(p.url), state: nul(p.state), head: nul(p.headRefName), headSha: nul(p.headRefOid) })));
}

// forgePrCreate: noSquash is ignored (GitHub PRs carry no squash flag).
export function forgePrCreate(base: string, head: string, title: string, bodyFile: string, _noSquash: boolean): void {
  const url = cut(gh(["pr", "create", "--base", base, "--head", head, "--title", title, "--body-file", bodyFile]).stdout).split("\n").pop() ?? "";
  const m = /\/pull\/([0-9]+)$/.exec(url) ?? die(`ak-forge: gh pr create printed no PR URL: ${url}`, 1);
  json({ number: Number(m[1]), url });
}

export const forgePrEdit = (n: string, title: string, base: string): void => {
  gh(["pr", "edit", n, ...opt("--title", title), ...opt("--base", base)]);
};

// forgePrChecks: gh exits 8 while a check is pending; "no checks reported" is no checks, not an error.
export function forgePrChecks(n: string): void {
  const r = run("gh", ["pr", "checks", n, "--json", "name,bucket,link"]);
  if (r.status !== 0 && r.status !== 8) {
    if (r.stderr.includes("no checks reported")) return out("[]\n");
    fail("gh", r.stderr);
  }
  json((JSON.parse(r.stdout) as Obj[]).map((c) => ({ ...c, id: /\/actions\/runs\/([0-9]+)\//.exec(String(c.link ?? ""))?.[1] ?? null })));
}

export function forgePrComments(n: string): void {
  const l = JSON.parse(gh(["api", `repos/{owner}/{repo}/pulls/${n}/comments`]).stdout) as Obj[];
  json(l.map((c) => ({ path: nul(c.path), line: nul(c.line), body: nul(c.body) })));
}

// forgePrMerge(n, subject, bodyFile, deleteBranch, sha, view): squash; subject empty: "<title> (#<n>)".
export async function forgePrMerge(n: string, subject: string, bodyFile: string, deleteBranch: boolean, sha: string, view: Obj): Promise<void> {
  if (!subject) {
    const title = typeof view.title === "string" ? cut(view.title) : "";
    if (!title) die(`ak-forge: PR #${n} has no title to build the merge subject from`, 1);
    subject = `${title} (#${n})`;
    clean(subject); // a title from gh can hold one too
  }
  // never gh's --delete-branch: it also removes the linked worktree holding the head and runs git branch -D on it
  err(gh(["pr", "merge", n, "--squash", "--match-head-commit", sha, "--subject", subject, "--body-file", bodyFile]).stderr); // gh's notes
  if (!deleteBranch) return;
  const { deleteRemoteHead } = await import("./_git-common.ts");
  err(`${deleteRemoteHead(typeof view.head === "string" ? view.head : "", sha, view.crossRepo !== false)}\n`); // a failed delete keeps exit 0
}

export const forgePrRebase = (_n: string): never => die("ak-forge: pr rebase is GitLab only", 64);

export const forgePrCheckout = (n: string): void => err(gh(["pr", "checkout", n]).stderr);

export function forgePrDiff(n: string, nameOnly: boolean): void {
  const r = run("gh", ["pr", "diff", n, ...(nameOnly ? ["--name-only"] : [])]);
  out(r.stdout);
  if (r.status !== 0) fail("gh", r.stderr);
}

export const forgeRunRerun = (id: string, failed: boolean): void => {
  gh(["run", "rerun", id, ...(failed ? ["--failed"] : [])]);
};

export const forgeRunLog = (id: string): void => out(tail150(gh(["run", "view", id, "--log-failed"]).stdout));

export function forgeRunList(branch: string, limit: string): void {
  const l = JSON.parse(gh(["run", "list", "--branch", branch, "--limit", limit, "--json", "databaseId,name,status,conclusion,url"]).stdout) as Obj[];
  json(l.map((r) => ({ id: String(r.databaseId), name: nul(r.name), status: nul(r.status), conclusion: nul(r.conclusion), url: nul(r.url) })));
}

export const forgeProject = (): void => json({ path: forge.path === "-" ? null : forge.path }); // no gh call
