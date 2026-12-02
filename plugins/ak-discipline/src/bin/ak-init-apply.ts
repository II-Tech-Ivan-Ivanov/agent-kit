// ak-init-apply: /ak-init's file steps in the project root — the .gitignore entries, the additive
// .claude/settings.json merge, the attribution block, with ak-spec the archive deny rule and docs/archive/.ignore,
// the .claude/worktrees/ ignore line, the confirmed branchStrategy in .agent-kit/config.json (only when it has none),
// and the CLAUDE.md context imports (product.md, stack.md, docs/constitution.md when present).
// Usage: ak-init-apply --bundles <csv> [--branches <development>[,<production>]]
//          (csv of ak-team, ak-spec, ak-startup; empty for ak-core only)
//        ak-init-apply --print-branches   the proposal: "development <branch|->" and "production <branch|->" from
//          origin (origin/HEAD, else the remote's HEAD; production: a separate origin main or master), writes nothing
// One "created|skipped|merged|stopped <what>" line per step. Exit 2 when settings.json is not a valid JSON
// object (left exactly as it is; the other steps still run) or on a usage error.
import * as fs from "node:fs";
import { at, git, pretty } from "../lib.ts";
import { err, lines, out, runT } from "./_kit-common.ts";

const die = (m: string): never => {
  err(`ak-init-apply: ${m}\n`);
  process.exit(2);
};
const usage = "usage: ak-init-apply --bundles <csv> [--branches <development>[,<production>]] | --print-branches";
const gout = (args: string[]): string => git(args).stdout.replace(/\n+$/, "");
const gok = (args: string[]): boolean => git(args).status === 0;
const top = git(["rev-parse", "--show-toplevel"]);
if (top.status !== 0) die("not inside a git repository");
const root = top.stdout.replace(/\n+$/, "");
try {
  process.chdir(root);
} catch {
  die(`cannot enter ${root}`);
}
const argv = process.argv.slice(2);

if (argv[0] === "--print-branches" && argv.length === 1) {
  let dev = gout(["symbolic-ref", "--short", "-q", "refs/remotes/origin/HEAD"]).replace(/^origin\//, "");
  if (!dev && gok(["remote", "get-url", "origin"])) { // a clone without origin/HEAD: ask the remote, 10 s
    const env = { ...process.env, GIT_TERMINAL_PROMPT: "0", GCM_INTERACTIVE: "never" };
    const ls = runT(10, "git", ["ls-remote", "--symref", "origin", "HEAD"], { env }).stdout;
    for (const l of lines(ls)) {
      const m = /^ref: refs\/heads\/(.*?)\t*HEAD$/.exec(l);
      if (m) {
        dev = m[1].replace(/\s+$/, "");
        break;
      }
    }
  }
  let prod = "";
  if (!["", "main", "master"].includes(dev)) prod = ["main", "master"].find((b) => gok(["rev-parse", "-q", "--verify", `refs/remotes/origin/${b}`])) ?? "";
  out(`development ${dev || "-"}\nproduction ${prod || "-"}\n`);
  process.exit(0);
}
if (argv[0] !== "--bundles" || !(argv.length === 2 || (argv.length === 4 && argv[2] === "--branches"))) die(usage);
const csv = argv[1];
const branches = argv[3] ?? "";
const [devB = "", prodB = "", ...rest] = branches.split(",");
if (rest.join(",")) die(usage);
for (const b of [devB, prodB]) if (b && !gok(["check-ref-format", "--branch", b])) die(`invalid branch '${b}'`);
if (branches && !devB) die(usage);

const bundles: string[] = [];
for (const b of csv.split(",")) {
  if (["ak-team", "ak-spec", "ak-startup"].includes(b)) bundles.push(b);
  else if (b !== "") die(`unknown bundle '${b}' (ak-team, ak-spec, ak-startup)`);
}
const has = (b: string) => bundles.includes(b);
// ak-spec and ak-startup spawn teammates, so they bring ak-team.
if ((has("ak-spec") || has("ak-startup")) && !has("ak-team")) bundles.push("ak-team");
let rc = 0;

const isFile = (p: string) => fs.statSync(p, { throwIfNoEntry: false })?.isFile() ?? false;
const nonEmpty = (p: string) => (fs.statSync(p, { throwIfNoEntry: false })?.size ?? 0) > 0;
const endsOpen = (p: string) => !fs.readFileSync(p, "utf8").endsWith("\n"); // a last line without its newline
const readObj = (p: string): Record<string, unknown> | undefined => {
  try {
    const v: unknown = JSON.parse(fs.readFileSync(p, "utf8"));
    return v !== null && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : undefined;
  } catch {
    return undefined;
  }
};
// replace(p, text): rewrite p through a temp file beside it that takes p's mode, then rename over it; untouched on failure
const replace = (p: string, text: string): boolean => {
  const t = `${p}.${process.pid}${Math.random().toString(36).slice(2, 8)}`;
  try {
    fs.writeFileSync(t, text, { flag: "wx" });
    fs.chmodSync(t, fs.statSync(p).mode & 0o7777);
    fs.renameSync(t, p);
    return true;
  } catch {
    fs.rmSync(t, { force: true });
    return false;
  }
};

// --- .gitignore: per-machine files are never committed; an existing file only gets lines appended ---
const ignore = (line: string, probe: string): void => {
  if (gok(["check-ignore", "-q", probe])) return out(`skipped .gitignore ${line} (already ignored)\n`);
  const verb = isFile(".gitignore") ? "merged" : "created";
  // a last line without its newline would glue onto the appended one
  const nl = nonEmpty(".gitignore") && endsOpen(".gitignore") ? "\n" : "";
  fs.appendFileSync(".gitignore", `${nl}${line}\n`);
  out(`${verb} .gitignore +${line}\n`);
};
ignore(".agent-kit/config.local.json", ".agent-kit/config.local.json");
ignore(".agent-kit/state/", ".agent-kit/state/x.md");
if (has("ak-startup")) ignore("docs/business/raw/", "docs/business/raw/x");
ignore(".claude/worktrees/", ".claude/worktrees/x"); // agent worktrees (ak-git's default worktrees.root)

// --- .agent-kit/config.json branchStrategy: the branches the user confirmed, added only when the key is absent ---
if (devB) {
  const c = ".agent-kit/config.json";
  const cfg = isFile(c) ? readObj(c) : undefined;
  if (!isFile(c)) out(`skipped ${c} branchStrategy (no ${c})\n`);
  else if (!cfg) {
    out(`stopped ${c} is not a valid JSON object; add branchStrategy by hand\n`);
    rc = 2;
  } else if ("branchStrategy" in cfg) out(`skipped ${c} branchStrategy (present)\n`);
  else {
    const bs = { development: devB, ...(prodB ? { production: prodB } : {}) };
    try {
      fs.writeFileSync(c, pretty({ ...cfg, branchStrategy: bs })); // in place: the file keeps its mode
      out(`merged ${c} branchStrategy ${JSON.stringify(bs)}\n`);
    } catch {
      out(`stopped ${c} branchStrategy: write failed\n`);
      rc = 2;
    }
  }
}

// --- .claude/settings.json: the defaults merged under the existing values (the project's values win) ---
const s = ".claude/settings.json";
const defaults: Record<string, unknown> = {
  enabledPlugins: Object.fromEntries([["ak-core@agent-kit", true], ...bundles.map((b) => [`${b}@agent-kit`, true])]),
  ...(has("ak-team") ? { env: { CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS: "1" } } : {}),
};
const isObj = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v);
// jq's `*`: objects merge deeply, the right side wins; keys keep the left side's order, new ones follow
const merge = (a: unknown, b: unknown): unknown => {
  if (!isObj(a) || !isObj(b)) return b;
  const o: Record<string, unknown> = { ...a };
  for (const [k, v] of Object.entries(b)) o[k] = k in o ? merge(o[k], v) : v;
  return o;
};
// leaves(o): jq's `paths(scalars)` of the defaults, joined with "."
const leaves = (o: Record<string, unknown>, pre: string[] = []): string[][] =>
  Object.entries(o).flatMap(([k, v]) => (isObj(v) ? leaves(v, [...pre, k]) : [[...pre, k]]));
const hasPath = (o: unknown, p: string[]): boolean => p.every((k) => isObj(o) && k in o && ((o = o[k]), true));
let sj: Record<string, unknown> | undefined;
let valid = true;
if (!fs.existsSync(s)) {
  fs.mkdirSync(".claude", { recursive: true });
  fs.writeFileSync(s, pretty(defaults));
  sj = defaults;
  out(`created ${s}\n`);
} else if (!(sj = readObj(s))) {
  valid = false;
  rc = 2;
  out(`stopped ${s} is not a valid JSON object — fix it by hand, then re-run /ak-init\n`);
} else {
  const cur = sj;
  const added = leaves(defaults).filter((p) => !hasPath(cur, p)).map((p) => p.join(".")).join(", ");
  const ep = cur.enabledPlugins;
  const off = Object.keys(defaults.enabledPlugins as object).sort().filter((k) => isObj(ep) && ep[k] === false).join(", ");
  const merged = merge(defaults, cur) as Record<string, unknown>;
  if (!replace(s, pretty(merged))) {
    valid = false;
    rc = 2;
    out(`stopped ${s} merge failed; file left as it was\n`);
  } else {
    sj = merged;
    let m = `merged ${s} (added: ${added || "nothing"})`;
    if (off) m += `; kept false, the project's value: ${off}`;
    const ekm = at(sj, "extraKnownMarketplaces", "agent-kit");
    if (ekm !== undefined && ekm !== null) m += "; delete extraKnownMarketplaces.agent-kit by hand (setup.md §5)";
    out(`${m}\n`);
  }
}

if (valid && sj) {
  // No AI attribution (always): the object form; never `false`, which Claude Code before v2.1.281 rejects.
  const a = '{"commit":"","pr":"","sessionUrl":false}';
  const old = sj.attribution === undefined || sj.attribution === null || sj.attribution === false ? "" : JSON.stringify(sj.attribution);
  const next = { ...sj, attribution: JSON.parse(a) };
  if (old === a) out(`skipped ${s} attribution (already ${a})\n`);
  else if (replace(s, pretty(next))) {
    sj = next;
    out(`merged ${s} attribution ${a}${old ? ` (was ${old})` : ""}\n`);
  } else {
    out(`stopped ${s} attribution: write failed\n`);
    rc = 2;
  }
  if (has("ak-spec")) {
    const r = "Read(/docs/archive/**)";
    const perms = sj.permissions;
    const okPerms = perms === undefined || perms === null || isObj(perms); // jq: false.deny is an error, null.deny null
    const deny = isObj(perms) ? perms.deny : undefined;
    const list = deny === undefined || deny === null || deny === false ? [] : deny;
    if (okPerms && Array.isArray(list) && list.includes(r)) out(`skipped ${s} permissions.deny ${r} (present)\n`);
    else if (okPerms && Array.isArray(list) && replace(s, pretty({ ...sj, permissions: { ...(isObj(perms) ? perms : {}), deny: [...list, r] } }))) {
      out(`merged ${s} permissions.deny +${r}\n`);
    } else {
      out(`stopped ${s} permissions.deny is not a list; add ${r} by hand\n`);
      rc = 2;
    }
  }
}

// --- docs/archive/.ignore (ak-spec): agents read archived work only through ak-archive show ---
if (has("ak-spec")) {
  if (fs.existsSync("docs/archive/.ignore")) out("skipped docs/archive/.ignore (exists)\n");
  else {
    fs.mkdirSync("docs/archive", { recursive: true });
    fs.writeFileSync("docs/archive/.ignore", "*\n");
    out("created docs/archive/.ignore\n");
  }
}

// --- CLAUDE.md context imports: every agent that loads CLAUDE.md (main session, subagents, workflow agents)
// gets the product, stack and constitution; a line already in CLAUDE.md or .claude/CLAUDE.md is never repeated ---
const head = "## agent-kit context imports"; // the block's marker: a visible heading, since Claude Code drops HTML comments
const fileLines = (p: string): string[] => (isFile(p) ? lines(fs.readFileSync(p, "utf8")).map((l) => l.replace(/\r$/, "")) : []);
// a CRLF CLAUDE.md (Git for Windows' core.autocrlf) gets its new lines in CRLF too
const eol = isFile("CLAUDE.md") && fs.readFileSync("CLAUDE.md", "utf8").includes("\r\n") ? "\r\n" : "\n";
const imports = ["@.agent-kit/product.md", "@.agent-kit/stack.md", ...(isFile("docs/constitution.md") ? ["@docs/constitution.md"] : [])];
const known = new Set([...fileLines("CLAUDE.md"), ...fileLines(".claude/CLAUDE.md")]);
const rule = "Memory: every memory written while working on this project goes into this project's memory folder, even from a session started elsewhere; never point autoMemoryDirectory at a folder shared by several projects.";
const addRule = ![...known].some((l) => l.trim().replace(/^[-*+] /, "") === rule); // any bullet marker, any indent
const add = imports.filter((l) => !known.has(l));
const shown = `+${[...(addRule ? ["rule"] : []), ...add].join(" ")}`;
const body = [...(addRule ? [rule, ""] : []), ...add]; // the rule sits between the heading and the imports
if (!body.length) out("skipped CLAUDE.md context imports (present)\n");
else if (fileLines("CLAUDE.md").includes(head)) { // the block is there: the new lines go above its first import
  let blk = false, done = false;
  const o: string[] = [];
  for (const l of fileLines("CLAUDE.md")) {
    if (l === head) blk = true;
    if (blk && l.startsWith("@") && !done) o.push(...body), (done = true);
    o.push(l);
  }
  if (!done) o.push(...body);
  try {
    fs.writeFileSync("CLAUDE.md", o.map((l) => `${l}${eol}`).join("")); // in place: the file keeps its mode
    out(`merged CLAUDE.md context imports ${shown}\n`);
  } catch {
    out("stopped CLAUDE.md context imports: write failed\n");
    rc = 2;
  }
} else {
  const verb = isFile("CLAUDE.md") ? "merged" : "created";
  const gap = nonEmpty("CLAUDE.md") ? (endsOpen("CLAUDE.md") ? eol + eol : eol) : "";
  fs.appendFileSync("CLAUDE.md", `${gap}${[head, "", ...body].map((l) => `${l}${eol}`).join("")}`);
  out(`${verb} CLAUDE.md context imports ${shown}\n`);
}
process.exitCode = rc;
