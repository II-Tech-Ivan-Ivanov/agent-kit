// ak-init-apply: settings absent (created), present with a project false value (merged, the project's value wins),
// invalid (stopped, exit 2, file byte for byte the same), an unknown bundle; .gitignore lines appended once; the
// CLAUDE.md context imports once, the user's text kept, the constitution line only with the file; --print-branches
// and --branches; and the doctor's working-branch line.
import { chmodSync, readdirSync, readFileSync, rmSync, statSync } from "node:fs";
import { join } from "node:path";
import { isDeepStrictEqual } from "node:util";
import { git } from "../../scripts/lib/harness.ts";
import { check, Doc, KIT, md, parse, w } from "./_doctor.ts";

const d = new Doc();
const IA = join(KIT, "plugins", "ak-discipline", "bin", "ak-init-apply");
const ip = d.at("initproj");
const ia = (...args: string[]): string => d.exec(ip, IA, args, d.env());
const f = (rel: string): string => join(ip, rel);
const rd = (p: string): string => readFileSync(p, "utf8");
/** `$(head -n N file)` and `$(tail -n N file)` */
const head = (s: string, n: number): string => s.split("\n").slice(0, n).join("\n").replace(/\n+$/, "");
const tail = (s: string, n: number): string => s.replace(/\n$/, "").split("\n").slice(-n).join("\n").replace(/\n+$/, "");
const count = (s: string, re: RegExp): number => s.split("\n").filter((l) => re.test(l)).length;
const mode644 = (p: string): boolean => (statSync(p).mode & 0o7777) === 0o644;
const RULE = "Memory: every memory written while working on this project goes into this project's memory folder, even from a session started elsewhere; never point autoMemoryDirectory at a folder shared by several projects.";

git(d.tmp, "init", "-q", ip);
w(f(".gitignore"), "node_modules/"); // no final newline
d.out = ia("--bundles", "ak-spec");
let rc = d.rc;
d.has("init-apply: gitignore entry appended", "merged .gitignore +.agent-kit/config.local.json");
d.has("init-apply: settings created", "created .claude/settings.json");
d.has("init-apply: archive deny rule", "merged .claude/settings.json permissions.deny +Read(/docs/archive/**)");
d.has("init-apply: archive .ignore", "created docs/archive/.ignore");
d.has("init-apply: worktrees folder ignored", "merged .gitignore +.claude/worktrees/");
const s1 = parse(rd(f(".claude/settings.json")));
check("init-apply: fresh project files",
  rc === 0 && head(rd(f(".gitignore")), 2) === "node_modules/\n.agent-kit/config.local.json" &&
  isDeepStrictEqual(s1?.enabledPlugins, { "ak-core@agent-kit": true, "ak-spec@agent-kit": true, "ak-team@agent-kit": true }) &&
  s1?.env?.CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS === "1" && isDeepStrictEqual(s1?.attribution, { commit: "", pr: "", sessionUrl: false }),
  `init-apply fresh (${rc}):\n${rd(f(".gitignore"))}\n${rd(f(".claude/settings.json"))}`);
check("init-apply: CLAUDE.md created with the imports, no constitution line without the file",
  rd(f("CLAUDE.md")).replace(/\n+$/, "") === `## agent-kit context imports\n\n${RULE}\n\n@.agent-kit/product.md\n@.agent-kit/stack.md`, `init-apply CLAUDE.md:\n${rd(f("CLAUDE.md"))}`);
d.out = ia("--bundles", "ak-spec");
d.has("init-apply: re-run skips the CLAUDE.md imports", "skipped CLAUDE.md context imports (present)");
d.has("init-apply: re-run skips the gitignore entry", "skipped .gitignore .agent-kit/config.local.json (already ignored)");
d.has("init-apply: re-run skips the deny rule", "skipped .claude/settings.json permissions.deny Read(/docs/archive/**) (present)");
check("init-apply: gitignore line added once", count(rd(f(".gitignore")), /config.local.json/) === 1, "init-apply: gitignore line duplicated");
// An existing CLAUDE.md keeps its text; a constitution created later goes inside the block, once.
w(f("CLAUDE.md"), "# Mine\nkeep me"); // no final newline
chmodSync(f("CLAUDE.md"), 0o644);
d.out = ia("--bundles", "");
d.has("init-apply: imports appended to an existing CLAUDE.md", "merged CLAUDE.md context imports +rule @.agent-kit/product.md @.agent-kit/stack.md");
md(ip, "docs");
w(f("docs/constitution.md"), "# C\n");
d.out = ia("--bundles", "");
d.has("init-apply: constitution line added once the file exists", "merged CLAUDE.md context imports +@docs/constitution.md");
d.out = ia("--bundles", "");
const cm = rd(f("CLAUDE.md"));
check("init-apply: CLAUDE.md text kept, block once, constitution inside it, file mode kept",
  head(cm, 2) === "# Mine\nkeep me" &&
  tail(cm, 7) === `## agent-kit context imports\n\n${RULE}\n\n@docs/constitution.md\n@.agent-kit/product.md\n@.agent-kit/stack.md` &&
  mode644(f("CLAUDE.md")) && count(cm, /^@/) === 3 && count(cm, /^## agent-kit context imports$/) === 1,
  `init-apply CLAUDE.md merge:\n${cm}`);
// The rule is added once, and merged into an old block that lacks it; a copy in .claude/CLAUDE.md counts.
d.out = ia("--bundles", "");
check("init-apply: rule added once on re-run", count(rd(f("CLAUDE.md")), /^Memory: every memory/) === 1, "init-apply: rule duplicated");
w(f("CLAUDE.md"), "# Old\n\n## agent-kit context imports\n\n@.agent-kit/product.md\n@.agent-kit/stack.md\n@docs/constitution.md\n");
d.out = ia("--bundles", "");
d.has("init-apply: rule merged into an old block", "merged CLAUDE.md context imports +rule");
check("init-apply: rule merged into an old block, above the imports",
  tail(rd(f("CLAUDE.md")), 7) === `## agent-kit context imports\n\n${RULE}\n\n@.agent-kit/product.md\n@.agent-kit/stack.md\n@docs/constitution.md`,
  `init-apply old block:\n${rd(f("CLAUDE.md"))}`);
w(f("CLAUDE.md"), "# Mine\n");
md(ip, ".claude");
w(f(".claude/CLAUDE.md"), `${RULE}\n@.agent-kit/product.md\n@.agent-kit/stack.md\n@docs/constitution.md\n`);
d.out = ia("--bundles", "");
d.has("init-apply: rule in .claude/CLAUDE.md not repeated", "skipped CLAUDE.md context imports (present)");
rmSync(f(".claude/CLAUDE.md"));
w(f("CLAUDE.md"), `# Mine\n\n- ${RULE}\n\n## agent-kit context imports\n\n@.agent-kit/product.md\n@.agent-kit/stack.md\n@docs/constitution.md\n`);
d.out = ia("--bundles", "");
d.has("init-apply: rule held as a - bullet not repeated", "skipped CLAUDE.md context imports (present)");
for (const lead of ["* ", "+ ", "  - ", "\t* "]) {
  w(f("CLAUDE.md"), `# Mine\n\n${lead}${RULE}\n\n## agent-kit context imports\n\n@.agent-kit/product.md\n@.agent-kit/stack.md\n@docs/constitution.md\n`);
  d.out = ia("--bundles", "");
  d.has(`init-apply: rule held as a ${JSON.stringify(lead)} bullet not repeated`, "skipped CLAUDE.md context imports (present)");
}
// A CRLF checkout (Git for Windows' core.autocrlf): the block is found, nothing repeated, new lines keep CRLF.
const crlf = `# Mine\r\n\r\n## agent-kit context imports\r\n\r\n${RULE}\r\n\r\n@.agent-kit/product.md\r\n@.agent-kit/stack.md\r\n`;
w(f("CLAUDE.md"), `${crlf}@docs/constitution.md\r\n`);
d.out = ia("--bundles", "");
d.has("init-apply: a CRLF CLAUDE.md is not repeated", "skipped CLAUDE.md context imports (present)");
w(f("CLAUDE.md"), crlf);
d.out = ia("--bundles", "");
d.has("init-apply: a CRLF CLAUDE.md gets only the missing line", "merged CLAUDE.md context imports +@docs/constitution.md");
check("init-apply: CRLF CLAUDE.md merged in place, CRLF kept",
  rd(f("CLAUDE.md")) === crlf.replace("@.agent-kit/product.md", "@docs/constitution.md\r\n@.agent-kit/product.md"), `init-apply CRLF:\n${JSON.stringify(rd(f("CLAUDE.md")))}`);
w(f("CLAUDE.md"), "# Mine\n");
w(f(".claude/settings.json"), '{"enabledPlugins": {"ak-team@agent-kit": false}, "attribution": {"commit": "x"}, "model": "opus"}\n');
chmodSync(f(".claude/settings.json"), 0o644);
d.out = ia("--bundles", "ak-team");
check("init-apply: settings.json keeps its file mode", mode644(f(".claude/settings.json")),
  `init-apply: settings.json mode ${(statSync(f(".claude/settings.json")).mode & 0o7777).toString(8)}`);
d.has("init-apply: merged names added keys and the kept false", "merged .claude/settings.json (added: enabledPlugins.ak-core@agent-kit, env.CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS); kept false, the project's value: ak-team@agent-kit");
d.has("init-apply: attribution replaced, old value shown", 'merged .claude/settings.json attribution {"commit":"","pr":"","sessionUrl":false} (was {"commit":"x"})');
const s2 = parse(rd(f(".claude/settings.json")));
check("init-apply: existing values win", s2?.enabledPlugins?.["ak-team@agent-kit"] === false && s2?.model === "opus", `init-apply merge:\n${rd(f(".claude/settings.json"))}`);
const invalid = '{"enabledPlugins": ';
w(f(".claude/settings.json"), invalid);
d.out = ia("--bundles", "");
rc = d.rc;
d.has("init-apply: invalid settings stop", "stopped .claude/settings.json is not a valid JSON object");
const dotClaude = readdirSync(f(".claude"));
check("init-apply: invalid settings untouched, exit 2, no temp file",
  rc === 2 && rd(f(".claude/settings.json")) === invalid && !dotClaude.some((n) => n.startsWith("settings.json.")),
  `init-apply invalid: rc=${rc} ${dotClaude.join(" ")}`);
d.out = ia("--bundles", "ak-nope");
if (d.rc === 2) d.has("init-apply: unknown bundle refused", "unknown bundle 'ak-nope'");
else check("init-apply: unknown bundle refused", false, `init-apply unknown bundle: rc=${d.rc}`);

// .claude/worktrees/ ignored once; --print-branches proposes the branch strategy from origin; --branches writes the
// confirmed one into config.json only when it has none.
d.out = ia("--bundles", "");
d.has("init-apply: worktrees folder already ignored", "skipped .gitignore .claude/worktrees/ (already ignored)");
check("init-apply: worktrees folder ignored once", rd(f(".gitignore")).split("\n").filter((l) => l === ".claude/worktrees/").length === 1, `init-apply worktrees ignore:\n${rd(f(".gitignore"))}`);
d.out = ia("--bundles", "", "--branches", "develop");
d.has("init-apply: no config.json, no branchStrategy", "skipped .agent-kit/config.json branchStrategy (no .agent-kit/config.json)");
const bp = d.at("branchproj");
git(d.tmp, "init", "-q", "-b", "develop", bp);
git(bp, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init");
md(bp, ".agent-kit");
w(join(bp, ".agent-kit", "config.json"), '{"protectedBranches": ["main", "develop"]}\n');
const bia = (...args: string[]): string => d.exec(bp, IA, args, d.env());
d.out = bia("--print-branches");
check("init-apply: no origin, nothing proposed", d.out === "development -\nproduction -", `init-apply --print-branches without origin:\n${d.out}`);
for (const b of ["main", "develop"]) git(bp, "update-ref", `refs/remotes/origin/${b}`, "HEAD");
git(bp, "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/develop");
d.out = bia("--print-branches");
check("init-apply: origin/HEAD develop proposed, main as production", d.out === "development develop\nproduction main", `init-apply --print-branches develop:\n${d.out}`);
d.out = d.run([], {}, bp);
d.has("doctor: no branchStrategy, protectedBranches names another branch first", "warn  working branch — no branchStrategy.development: the kit takes develop (origin/HEAD), but protectedBranches names main first");
d.out = bia("--bundles", "", "--branches", "bad..name");
if (d.rc === 2) d.has("init-apply: an invalid branch name is refused", "invalid branch 'bad..name'");
else check("init-apply: an invalid branch name is refused", false, `init-apply bad branch: rc=${d.rc}`);
d.out = bia("--bundles", "", "--branches", "develop,main");
d.has("init-apply: the confirmed branch strategy is written", 'merged .agent-kit/config.json branchStrategy {"development":"develop","production":"main"}');
const bc = parse(rd(join(bp, ".agent-kit", "config.json")));
check("init-apply: branchStrategy written, other keys kept",
  isDeepStrictEqual(bc?.branchStrategy, { development: "develop", production: "main" }) && isDeepStrictEqual(bc?.protectedBranches, ["main", "develop"]),
  `init-apply branchStrategy:\n${rd(join(bp, ".agent-kit", "config.json"))}`);
d.out = bia("--bundles", "", "--branches", "main");
d.has("init-apply: branchStrategy present is kept", "skipped .agent-kit/config.json branchStrategy (present)");
d.out = d.run([], {}, bp);
d.has("doctor: branchStrategy.development set is ok", "ok  working branch — develop (branchStrategy.development)");
git(bp, "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main");
d.out = bia("--print-branches");
check("init-apply: origin/HEAD main, no separate production", d.out === "development main\nproduction -", `init-apply --print-branches main:\n${d.out}`);
// a clone without origin/HEAD: the remote's HEAD (git ls-remote --symref) is the proposal
const origin = d.at("branchorigin.git");
git(d.tmp, "init", "-q", "--bare", "-b", "develop", origin);
git(bp, "remote", "add", "origin", origin);
git(bp, "push", "-q", "origin", "develop", "develop:main");
git(bp, "symbolic-ref", "-d", "refs/remotes/origin/HEAD");
d.out = bia("--print-branches");
check("init-apply: no origin/HEAD, the remote's HEAD proposed", d.out === "development develop\nproduction main", `init-apply --print-branches via ls-remote:\n${d.out}`);
