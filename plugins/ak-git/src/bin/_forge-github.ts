// ak-forge's GitHub backend (the twin of _forge-gitlab.ts): one function per verb and the only code that runs gh.
// ak-forge parses and checks the arguments; an empty one means "not given". A failing gh call ends in fail (exit 1 with
// its first stderr line); a text built here (the default merge subject) goes through clean.
import { run } from "../lib.ts";
import { alt, call, clean, cut, die, err, fail, forge, json, list, nul, out, sleep2, tail150 } from "./_forge.ts";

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

// forgePrCreate: noSquash is ignored (GitHub PRs carry no squash flag). When gh's repository is not origin's (a fork
// clone, where gh picks the parent), a bare --head names the parent's branch: it goes as <origin owner>:<head>.
// shortcut: gh refuses an organization as that owner (its pr create --help), so an org-owned fork still fails there.
export function forgePrCreate(base: string, head: string, title: string, bodyFile: string, _noSquash: boolean): void {
  if (forge.path !== "-" && !head.includes(":") && process.env.GH_REPO !== `${forge.host}/${forge.path}`) {
    const repo = gh(["repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner"]).stdout.trim();
    if (repo.toLowerCase() !== forge.path.toLowerCase()) head = `${forge.path.split("/")[0]}:${head}`;
  }
  const url = cut(gh(["pr", "create", "--base", base, "--head", head, "--title", title, "--body-file", bodyFile]).stdout).split("\n").pop() ?? "";
  const m = /\/pull\/([0-9]+)$/.exec(url) ?? die(`ak-forge: gh pr create printed no PR URL: ${url}`, 1);
  json({ number: Number(m[1]), url });
}

export const forgePrEdit = (n: string, title: string, base: string, bodyFile: string): void => {
  gh(["pr", "edit", n, ...opt("--title", title), ...opt("--body-file", bodyFile), ...opt("--base", base)]);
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

// forgePrComments: every page (GitHub sends 30 per page; --paginate prints one array per page)
export function forgePrComments(n: string): void {
  const l = list(gh(["api", `repos/{owner}/{repo}/pulls/${n}/comments`, "--paginate"]).stdout);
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

// forgeWorkflowRun(wf, fields): dispatches wf (-f k=v each); {id,url} of its run: the run URL gh prints, else the newest
// workflow_dispatch run of wf on the default branch (the ref gh dispatches without --ref) by this gh account created
// since the dispatch second, read up to 30 times 2 s apart.
export function forgeWorkflowRun(wf: string, fields: string[]): void {
  const since = Math.floor(Date.now() / 1000) * 1000;
  const r = gh(["workflow", "run", wf, ...fields.flatMap((f) => ["-f", f])]);
  const url = /https:\/\/\S+\/actions\/runs\/([0-9]+)/.exec(`${r.stdout}${r.stderr}`);
  if (url) return json({ id: url[1], url: url[0] });
  const ref = gh(["repo", "view", "--json", "defaultBranchRef", "--jq", ".defaultBranchRef.name"]).stdout.trim();
  const me = gh(["api", "user", "--jq", ".login"]).stdout.trim();
  for (let t = 1; t <= 30; t++) {
    if (t > 1) sleep2();
    const l = JSON.parse(
      gh(["run", "list", "--workflow", wf, "--event", "workflow_dispatch", "--branch", ref, "--user", me, "--limit", "5", "--json", "databaseId,createdAt,url"]).stdout,
    ) as Obj[];
    const hit = l.find((x) => Date.parse(String(x.createdAt)) >= since);
    if (hit) return json({ id: String(hit.databaseId), url: nul(hit.url) });
  }
  die(`ak-forge: dispatched ${wf}, but no run of it appeared within 60 s`, 1);
}

// forgeRunWatch(id): waits for the run to end; its last 150 lines; a run that did not succeed is exit 1.
export function forgeRunWatch(id: string): void {
  const r = run("gh", ["run", "watch", id, "--exit-status"]);
  out(tail150(r.stdout));
  if (r.status !== 0) fail("gh", r.stderr.trim() ? r.stderr : `run ${id} did not succeed`);
}

export const forgeProject = (): void => json({ path: forge.path === "-" ? null : forge.path }); // no gh call
