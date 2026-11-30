// ak-forge: the one entry point for forge calls; skills and bins run it instead of gh or glab.
// Usage: ak-forge which [--offline] | auth | me | project
//   ak-forge pr view [<ref>] | pr list [--head b] [--base b] [--state open|merged|closed|all] [--limit n]
//   ak-forge pr create --base b --head h --title-file f --body-file f [--no-squash] | pr edit <ref> [--title-file f] [--base b]
//   ak-forge pr checks|comments|checkout <ref> | pr diff <ref> [--name-only]
//   ak-forge pr merge <ref> --sha s --body-file f [--subject-file f] [--delete-branch] | pr rebase <ref> (GitLab)
//   ak-forge run rerun <id> [--failed] | run log <id> | run list --branch b [--limit n]
// The forge (backend _forge-github.ts or _forge-gitlab.ts): git.forge, else the origin host (github.com[-*],
// ssh.github.com, gitlab.com[-*]; no origin or no host: github), else gitlab when glab is logged in to that host, else
// github (gh resolves SSH aliases and GHE hosts itself); none only for an invalid git.forge. git.forgeHost replaces the
// host. which prints "<github|gitlab|none> <host> <path or ->" (--offline: no glab probe).
// <ref>: n, #n, https://github.com/<o>/<r>/pull/<n>; GitLab: !n, https://<host>/<path>/-/merge_requests/<n> of this
// project (a trailing /…, ?… or #… is fine). project: the merge settings (GitHub: {path}). pr view without <ref>: the
// current branch's PR. JSON on stdout (pr view, list, create, checks, comments, run list), one-line errors on stderr.
// pr merge: only the head --sha names merges (the one its checks passed on: ak-pr-wait's "green … at <sha>"); another
// head is exit 6 before the merge, and the forge refuses one that moves after (gh --match-head-commit, glab --sha).
// The backend picks the merge method and the default subject (GitHub: squash, "<title> (#<n>)" without
// --subject-file; GitLab: the project's merge method and squash option, "<title> (!<n>)", every MR commit scanned
// for an attribution line when it does not squash); --delete-branch on a head `ak-git-sync --is-protected` does not clear
// (exit 1) is refused (exit 2) before the merge. --delete-branch deletes only the remote branch (GitHub: ak-forge itself,
// after the merge, when the PR is not a fork's, the branch still exists and its tip is the merged sha; GitLab: the
// server, -d); local branches and worktrees are ak-git-sync's (gh's own local cleanup is never asked for).
// pr list: [{number,title,url,state,head,headSha}]. A title, subject or body holding an attribution line (the commit
// gate's rule: "co-authored-by:" or "generated with " after any non-alphanumeric prefix, any case) is refused before
// any gh or glab call.
// Exit: 0 ok, 1 the gh or glab call failed (its first stderr line), 2 refused (attribution line), 3 gh or glab not
//       installed, 4 auth only: not authenticated, 5 no forge (an invalid git.forge, or gitlab without an origin),
//       6 pr merge: the head is not --sha, 64 usage.
import * as fs from "node:fs";
import * as path from "node:path";
import { fileURLToPath } from "node:url";
import { akConfig, at, onPath, run, runBin, text } from "../lib.ts";
import { clean, cut, die, forge, json, out } from "./_forge.ts";

const USAGE = ` Usage: ak-forge which [--offline] | auth | me | project
   ak-forge pr view [<ref>] | pr list [--head b] [--base b] [--state open|merged|closed|all] [--limit n]
   ak-forge pr create --base b --head h --title-file f --body-file f [--no-squash] | pr edit <ref> [--title-file f] [--base b]
   ak-forge pr checks|comments|checkout <ref> | pr diff <ref> [--name-only]
   ak-forge pr merge <ref> --sha s --body-file f [--subject-file f] [--delete-branch] | pr rebase <ref> (GitLab)
   ak-forge run rerun <id> [--failed] | run log <id> | run list --branch b [--limit n]`;
const usage = (): never => die(USAGE, 64);

// resolve(probe): the forge, its host and path, and bad (an invalid git.forge).
function resolve(probe: boolean): { name: string; host: string; path: string; bad: string } {
  const r = run("git", ["remote", "get-url", "origin"]);
  const url = r.status === 0 ? cut(r.stdout) : "";
  let host = "";
  let p = "";
  const m = url.includes("://")
    ? /^[A-Za-z][A-Za-z0-9+.-]*:\/\/([^/@]*@)?([^/:@]+)(:[0-9]*)?\/(.+)$/.exec(url) // ssh://, https://: userinfo and port dropped
    : /^([^/@:]*@)?([^/:@]+):()(.+)$/.exec(url); // scp-like syntax: git@host:path
  if (m) [host, p] = [m[2], m[4]];
  p = p.replace(/\/$/, "").replace(/\.git$/, "");
  let name = "github";
  let unknown = false;
  if (host === "github.com" || host.startsWith("github.com-") || host === "ssh.github.com") host = "github.com";
  else if (host === "gitlab.com" || host.startsWith("gitlab.com-")) [name, host] = ["gitlab", "gitlab.com"];
  else if (host === "") p = "";
  else unknown = true; // gh resolves the host itself (SSH aliases, GHE), as before; gitlab only per the probe
  const cfg = akConfig();
  const want = text(at(cfg, "git", "forge"));
  let bad = "";
  if (want === "github" || want === "gitlab") name = want;
  else if (want) [name, bad] = ["none", want];
  host = text(at(cfg, "git", "forgeHost")) || host || (name === "gitlab" ? "gitlab.com" : "github.com");
  if (unknown && !want && probe && onPath("glab")) {
    const env = { ...process.env, GLAB_NO_PROMPT: "1", GLAB_CHECK_UPDATE: "false" };
    if (run("glab", ["auth", "status", "--hostname", host], { env }).status === 0) name = "gitlab";
  }
  return { name, host, path: p || "-", bad };
}

const argv = process.argv.slice(2);
if (argv.length < 1) usage();
if (argv[0] === "which") {
  const rest = argv.slice(1).join(" ");
  if (rest !== "" && rest !== "--offline") usage();
  const f = resolve(rest === "");
  out(`${f.name} ${f.host} ${f.path}\n`);
  process.exit(0);
}
const f = resolve(true);
if (f.bad) die(`ak-forge: git.forge is "${f.bad}"; set github or gitlab in .agent-kit/config.json`, 5);
Object.assign(forge, { host: f.host, path: f.path });
const be = f.name === "gitlab" ? await import("./_forge-gitlab.ts") : await import("./_forge-github.ts");
if (!onPath(be.cli)) die(`ak-forge: ${be.cli} not found; ak-doctor requirement '${be.cli} present'`, 3);
if (f.name === "gitlab" && f.path === "-") die("ak-forge: no origin remote; cannot name the GitLab project", 5);

// opts(val, bare, args): the flags with a value and the bare flags given (o), and the other arguments (pos).
const o: Record<string, string> = {};
const pos: string[] = [];
function opts(val: string[], bare: string[], args: string[]): void {
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a && val.includes(a)) {
      if (!args[i + 1]) usage();
      o[a] = args[++i];
    } else if (a && bare.includes(a)) o[a] = "1";
    else if (a.startsWith("-")) usage();
    else pos.push(a);
  }
}
const count = (k: number): void => void (pos.length === k || usage()); // exactly that many positional arguments
// ref(r): the PR number (n, #n here; the backend's forgeRef the URL forms).
const ref = (r: string): string => /^#?([0-9]+)$/.exec(r)?.[1] ?? be.forgeRef(r) ?? usage();
// file(p): a readable file's text ($(cat)), else usage.
function file(p: string | undefined): string {
  try {
    if (!p || !fs.statSync(p).isFile()) return usage();
    return cut(fs.readFileSync(p, "utf8"));
  } catch {
    return usage();
  }
}
const num = (v: string | undefined): void => void (/^[0-9]+$/.test(v ?? "") || usage());

let verb = argv[0];
let args = argv.slice(1);
if (verb === "pr" || verb === "run") {
  if (args.length < 1) usage();
  verb = `${verb} ${args[0]}`;
  args = args.slice(1);
} else if (!["auth", "me", "project"].includes(verb)) usage();

switch (verb) {
  case "auth":
  case "me":
  case "project":
    if (args.length) usage();
    if (verb === "me") be.forgeMe();
    else if (verb === "project") be.forgeProject();
    else if (!be.forgeAuth()) die(`ak-forge: ${be.cli} is not authenticated; run ${be.login()}`, 4);
    break;
  case "pr view":
    opts([], [], args);
    if (pos.length > 1) usage();
    json(be.forgePrView(args.length ? ref(pos[0] ?? "") : ""));
    break;
  case "pr list": {
    opts(["--head", "--base", "--state", "--limit"], [], args);
    count(0);
    if (!/^(open|merged|closed|all)$/.test(o["--state"] ?? "open")) usage();
    if (o["--limit"]) num(o["--limit"]);
    be.forgePrList(o["--head"] ?? "", o["--base"] ?? "", o["--state"] ?? "", o["--limit"] ?? "");
    break;
  }
  case "pr create": {
    opts(["--base", "--head", "--title-file", "--body-file"], ["--no-squash"], args);
    count(0);
    if (!o["--base"] || !o["--head"]) usage();
    const title = file(o["--title-file"]);
    const body = file(o["--body-file"]);
    if (!title) usage();
    clean(title);
    clean(body);
    be.forgePrCreate(o["--base"], o["--head"], title, o["--body-file"], !!o["--no-squash"]);
    break;
  }
  case "pr edit": {
    opts(["--title-file", "--base"], [], args);
    count(1);
    const n = ref(pos[0]);
    let title = "";
    if (o["--title-file"]) {
      title = file(o["--title-file"]);
      if (!title) usage();
      clean(title);
    }
    if (!title && !o["--base"]) usage();
    be.forgePrEdit(n, title, o["--base"] ?? "");
    break;
  }
  case "pr checks":
  case "pr comments":
  case "pr checkout":
  case "pr rebase": {
    opts([], [], args);
    count(1);
    const n = ref(pos[0]);
    ({ "pr checks": be.forgePrChecks, "pr comments": be.forgePrComments, "pr checkout": be.forgePrCheckout, "pr rebase": be.forgePrRebase })[verb](n);
    break;
  }
  case "pr diff":
    opts([], ["--name-only"], args);
    count(1);
    be.forgePrDiff(ref(pos[0]), !!o["--name-only"]);
    break;
  case "pr merge": {
    opts(["--body-file", "--subject-file", "--sha"], ["--delete-branch"], args);
    count(1);
    const n = ref(pos[0]);
    const sha = o["--sha"] ?? "";
    if (!/^[0-9a-f]{7,64}$/.test(sha)) usage();
    clean(file(o["--body-file"]));
    let subject = "";
    if (o["--subject-file"]) {
      subject = file(o["--subject-file"]);
      if (!subject) usage();
      clean(subject);
    }
    const view = be.forgePrView(n);
    const head = text(view.headSha); // only the sha the caller saw green merges (the forge checks it too)
    if (head !== sha) die(`ak-forge: head moved: PR ${n} is at ${head || "an unknown sha"}, not ${sha}; wait for its checks again`, 6);
    if (o["--delete-branch"]) {
      // never a protected head; ak-git-sync exit 1 is the only "not protected"
      const h = text(view.head);
      const sync = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../bin/ak-git-sync");
      if (runBin(sync, ["--is-protected", h]).status !== 1) die(`ak-forge: refused, --delete-branch on protected branch ${h}; merge without it`, 2);
    }
    await be.forgePrMerge(n, subject, o["--body-file"], !!o["--delete-branch"], sha, view);
    break;
  }
  case "run rerun":
    opts([], ["--failed"], args);
    count(1);
    num(pos[0]);
    be.forgeRunRerun(pos[0], !!o["--failed"]);
    break;
  case "run log":
    opts([], [], args);
    count(1);
    num(pos[0]);
    be.forgeRunLog(pos[0]);
    break;
  case "run list":
    opts(["--branch", "--limit"], [], args);
    count(0);
    if (!o["--branch"]) usage();
    num(o["--limit"] ?? "20");
    be.forgeRunList(o["--branch"], o["--limit"] ?? "20");
    break;
  default:
    usage();
}
