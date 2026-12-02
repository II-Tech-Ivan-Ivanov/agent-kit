// ak-doctor against a throwaway profile and project: install scope, companions, shadow fix wording, compaction,
// config.local.json ignored, the archive guard, the no-AI-attribution block, the squash merge message (stub gh), the
// GitLab lines (glab present, auth, project access, commit templates; gh not needed), stack.md paths, postEdit entries,
// the context-imports and import-size lines, and the no-prompt ssh settings of the doctor and ak-create-feature-branch.
import { appendFileSync, existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { pathWithout, fakeBin } from "../../scripts/lib/fakes.ts";
import { git } from "../../scripts/lib/harness.ts";
import { AKG, check, Doc, ghStub, glabStub, json, KIT, md, parse, PATH0, pre, rm, w } from "./_doctor.ts";

const d = new Doc();
const { cfg, proj, tmp } = d;
const cfgSettings = join(cfg, "settings.json");
const config = d.p(".agent-kit/config.json");
const toolNames = (o: string): string => o.split("\n").map((l) => l.replace(/^[a-z]+  (.*) — .*/, "$1")).join("|");

d.out = d.run();
const INST = join(cfg, "plugins", "installed_plugins.json");
d.has("install scope read from CLAUDE_CONFIG_DIR", `missing  install scope — ak-git@agent-kit is installed only at project scope (row for ${proj}); run: claude plugin install ak-git@agent-kit --scope user, then delete that row from ${INST}`);
check("install scope never suggests a project-scope uninstall (it edits committed settings)", !d.out.includes("--scope project"), d.out);
// Claude Code writes a project row at a session start in a folder whose settings enable an installed plugin: a row
// at the user-scope install shadows nothing; one at another install does; one whose folder is gone is stale.
const instRows = (git_: object[]): void => json(INST, { plugins: { "ak-core@agent-kit": [{ scope: "user", installPath: d.kitp }], "ak-git@agent-kit": [{ scope: "user", installPath: d.kitp }, ...git_] } });
instRows([{ scope: "project", projectPath: proj, installPath: d.kitp }, { scope: "project", projectPath: join(tmp, "gone1"), installPath: d.kitp }, { scope: "local", projectPath: join(tmp, "gone2"), installPath: "/old" }]);
d.out = d.run();
d.has("project row at the user install is ok and says where it comes from", "ok  install scope — no project-scope row shadows a user-scope @agent-kit plugin (1 row matches the user-scope install: Claude Code records one at a session start in a folder whose .claude/settings.json enables the plugin)");
d.has("rows of deleted folders warn with a count and the file", `warn  install scope — 2 project-scope rows for @agent-kit plugins name folders that no longer exist (deleted worktrees); harmless, delete them from ${INST}`);
check("matching and stale rows are not missing", !d.out.includes("missing  install scope"), d.out);
instRows([{ scope: "project", projectPath: proj, installPath: "/old" }]);
d.out = d.run();
d.has("project row at another install shadows", `missing  install scope — ak-git@agent-kit has a project-scope row for ${proj} at /old, not the user-scope ${d.kitp}, so that folder loads it; delete that row from ${INST} (not claude plugin uninstall: it also edits that folder's committed .claude/settings.json)`);
instRows([{ scope: "project", projectPath: proj, installPath: d.kitp }]);
d.out = d.run();
check("a matching row is not counted stale", !d.out.includes("no longer exist"), d.out);
json(INST, { plugins: { "ak-core@agent-kit": [{ scope: "user", installPath: d.kitp }], "ak-git@agent-kit": [{ scope: "project", projectPath: proj, installPath: d.kitp }] } });
d.out = d.run();
d.has("companion skill read from CLAUDE_CONFIG_DIR", "ok  companion:archify — installed (skills dir)");
d.has("shadow fix ports upstream first", "foo(ak-core@agent-kit); port any local edit upstream first (/kit-issue), then delete");
// auto-compact and idle compaction: a line only with the context-limit hook on (context.warnTokens or stopTokens).
check("no compaction lines without the context-limit hook", !/auto-compact off|idle compaction off/.test(d.out), d.out);
d.has("config.local.json not ignored warns", "warn  config.local.json ignored — add the line .agent-kit/config.local.json to .gitignore");
d.has("skill install lines make the skills dir and use CLAUDE_CONFIG_DIR", `mkdir -p ${cfg}/skills; ln -s ../skill-sources/security-audit-skill/skills/security-audit ${cfg}/skills/security-audit`);
// A Skills CLI copy only in ~/.agents/skills: Claude Code does not read it, so the line names the link that fixes it.
md(d.home, ".agents", "skills", "security-audit");
d.out = d.run();
d.has("skill only in ~/.agents/skills names the link", `warn  companion:security-audit — only in ~/.agents/skills/security-audit, which Claude Code does not read; link it: mkdir -p ${cfg}/skills; ln -s ~/.agents/skills/security-audit ${cfg}/skills/security-audit`);
rm(join(d.home, ".agents"));
// A companion from the project config is shown as unvetted even when it sets vetted itself.
json(config, { companions: { evil: { kind: "skill", id: "evil", install: ["echo hi"], vetted: "2026-01-01 x", why: "w" } } });
d.out = d.run();
d.has("project companion is never vetted", "warn  companion:evil — not installed — w. Install: echo hi (from the project config; vet before installing)");
json(config, { context: { warnTokens: 600000 } });
d.out = d.run();
d.has("auto-compact warns with the why and the fix line", `warn  auto-compact off — the context-limit handoff saves work before the limit; auto-compact would summarise first: add "autoCompactEnabled": false to ${cfg}/settings.json`);
d.has("idle compaction warns with the why and the fix line", `warn  idle compaction off — the context-limit handoff saves work before the limit; idle compaction would summarise first: add "idleCompaction": false to ${cfg}/settings.json`);
w(config, "{}\n");

json(cfgSettings, { autoCompactEnabled: false, idleCompaction: false });
w(d.p(".gitignore"), ".agent-kit/config.local.json\n");
json(d.p(".agent-kit/config.local.json"), { context: { stopTokens: 700000 } });
d.out = d.run();
d.has("auto-compact off is ok", "ok  auto-compact off — autoCompactEnabled is false");
d.has("idle compaction off is ok", "ok  idle compaction off — idleCompaction is false");
rm(d.p(".agent-kit/config.local.json"));
d.has("config.local.json ignored is ok", "ok  config.local.json ignored — .agent-kit/config.local.json is gitignored");

// Archive guard: skipped without ak-spec; with it, warn until the deny rule and docs/archive/.ignore exist.
const settings = d.p(".claude/settings.json");
d.has("archive guard skipped without ak-spec", "ok  archive deny rule — skipped: ak-spec not enabled");
json(settings, { enabledPlugins: { "ak-spec@agent-kit": true } });
d.out = d.run();
d.has("missing archive deny rule warns", 'warn  archive deny rule — add "Read(/docs/archive/**)" to permissions.deny');
d.has("missing archive .ignore warns", "warn  archive .ignore — create docs/archive/.ignore");
json(settings, { enabledPlugins: { "ak-spec@agent-kit": true }, permissions: { deny: ["Bash(rm:*)", "Read(/docs/archive/**)"] } });
md(proj, "docs", "archive");
w(d.p("docs/archive/.ignore"), "*\n");
d.out = d.run();
d.has("archive deny rule present is ok", "ok  archive deny rule — Read(/docs/archive/**) is denied");
d.has("archive .ignore present is ok", "ok  archive .ignore — docs/archive/.ignore present");
d.has("settings without attribution block warn with the fix line", 'warn  no AI attribution — set "attribution": {"commit": "", "pr": "", "sessionUrl": false} in .claude/settings.json');
json(settings, { attribution: { commit: "Co-Authored-By: x <x@example.invalid>", pr: "", sessionUrl: false } });
d.out = d.run();
d.has("non-empty attribution.commit warns", "warn  no AI attribution — set");
json(settings, { attribution: { commit: "", pr: "", sessionUrl: false } });
d.out = d.run();
d.has("empty attribution block is ok", "ok  no AI attribution — attribution block in .claude/settings.json is empty");
rm(settings);

// Squash merge message: read through gh api for a GitHub origin; COMMIT_MESSAGES warns with the PATCH fix,
// any other value is ok, and a failing gh (offline, no access) or no GitHub origin prints no line.
const ghbin = ghStub(d.at("ghbin"));
d.out = d.run([], { PATH: pre(ghbin, PATH0) });
check("no GitHub origin prints no squash line", !d.out.includes("squash merge message"), d.out);
git(proj, "remote", "add", "origin", "git@github.com:acme/widget.git");
d.out = d.run([], { AK_SQ: "COMMIT_MESSAGES", PATH: pre(ghbin, PATH0) });
d.has("COMMIT_MESSAGES squash body warns with the fix", "warn  squash merge message — acme/widget squash-merges with the commit list as body (COMMIT_MESSAGES), which adds Co-authored-by trailers; run: gh api -X PATCH repos/acme/widget -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=BLANK");
d.out = d.run([], { AK_SQ: "BLANK", PATH: pre(ghbin, PATH0) });
d.has("BLANK squash body is ok", "ok  squash merge message — acme/widget squash_merge_commit_message is BLANK");
d.out = d.run([], { PATH: pre(ghbin, PATH0) });
check("failing gh prints no squash line", !d.out.includes("squash merge message"), d.out);
git(proj, "remote", "remove", "origin");

// GitLab forge (ak-forge on PATH, origin on gitlab.com): glab present / glab auth / gitlab project access / gitlab
// commit templates, gh not needed. nogl is PATH without glab, noforgecli without gh and glab.
const glabbin = glabStub(d.at("glabbin"));
const nogl = pathWithout(["glab"], d.at("nogl"));
const noforgecli = pathWithout(["glab", "gh"], d.at("noforgecli"));
git(proj, "remote", "add", "origin", "git@gitlab.com:acme/widget.git");
d.out = d.run([], { PATH: pre(d.at("linux"), AKG, nogl) });
d.has("gitlab: glab absent warns with the login and install line", "warn  glab present — install the GitLab CLI and run glab auth login --hostname gitlab.com; merge-pr, sync and the release flow use it on this project: sudo snap install glab");
check("gitlab: no gh present warn", !d.out.includes("warn  gh present"), d.out);
d.out = d.run([], { PATH: pre(AKG, noforgecli) });
d.has("gitlab: gh absent is not needed", "ok  gh present — not needed: this project's forge is gitlab");
d.out = d.run(["--tools"], { PATH: pre(AKG, glabbin, PATH0) });
check("gitlab --tools: glab present after gh present (10 lines)",
  toolNames(d.out) === "bash >= 4.4|git present|perl present|readlink -f works|gh present|glab present|ripgrep present|python3 present|Node.js >= 24|jq >= 1.6", d.out);

d.has("gitlab: glab present ok with its version", "ok  glab present — glab 1.133.0 (stub)");
const glPath = pre(AKG, glabbin, ghbin, PATH0);
let glAll = "";
d.out = d.run([], { AK_GLAB_AUTH: "1", PATH: glPath }); glAll += d.out;
d.has("gitlab: not logged in warns", "warn  glab auth — run glab auth login --hostname gitlab.com");
d.out = d.run([], { PATH: glPath }); glAll += d.out;
d.has("gitlab: logged in is ok", "ok  glab auth — logged in to gitlab.com");
d.has("gitlab: project not readable warns", "warn  gitlab project access — glab's login for gitlab.com cannot read this project; log in with the account that has access (glab keeps one login per host): glab auth login --hostname gitlab.com");
d.out = d.run([], { AK_GLAB_PROJECT: String.raw`{"merge_method":"merge","squash_option":"default_off","merge_commit_template":null,"squash_commit_template":"%{title}\n%{co_authored_by}"}`, PATH: glPath });
glAll += d.out;
d.has("gitlab: project read is ok with its settings", "ok  gitlab project access — glab reads the project's merge settings (merge_method merge, squash_option default_off)");
d.has("gitlab: a co_authored_by squash template warns", "warn  gitlab commit templates — the squash commit template uses %{co_authored_by}: web merges write Co-authored-by lines (the kit passes its own message); remove the placeholder in Settings → Merge requests");
d.out = d.run([], { AK_GLAB_PROJECT: '{"merge_method":"ff","squash_option":"always","merge_commit_template":"%{all_commits}","squash_commit_template":null}', PATH: glPath });
glAll += d.out;
d.has("gitlab: an all_commits merge template warns", "warn  gitlab commit templates — the merge commit template uses %{all_commits}");
d.out = d.run([], { AK_GLAB_PROJECT: '{"merge_method":"ff","squash_option":"always","merge_commit_template":null,"squash_commit_template":"%{title}"}', PATH: glPath });
glAll += d.out;
d.has("gitlab: clean templates are ok", "ok  gitlab commit templates — no %{co_authored_by} or %{all_commits} in the merge or squash template");
const keep = readFileSync(config, "utf8");
json(config, { git: { forge: "svn" } });
d.out = d.run([], { PATH: pre(AKG, glabbin, PATH0) });
d.has("an invalid git.forge warns", 'warn  forge — git.forge in .agent-kit/config.json is "svn"; set "github" or "gitlab" (forge commands stop until then)');
w(config, keep);
check("gitlab: no line names the project path", !glAll.includes("acme/widget"), glAll);
check("gitlab: no squash merge message line", !glAll.includes("squash merge message"), glAll);
git(proj, "remote", "remove", "origin");

// stack.md paths: a backticked path or glob that matches nothing warns; commands, packages, URLs and
// placeholders are not paths, and a glob or folder that matches stays quiet.
const stack = d.p(".agent-kit/stack.md");
d.has("no stack.md: path check skipped", "ok  stack.md paths — skipped: no .agent-kit/stack.md");
md(proj, "src", "api", "v1"); md(proj, ".github", "workflows");
w(d.p("src/api/v1/users.ts"), ""); w(d.p(".github/workflows/ci.yml"), "");
w(stack, `# Stack

- Code: \`src/api/**/*.ts\`, \`src/api/\`, \`.github/workflows/*.yml\`, \`src/old/\`, \`lib/*.py\`
- UI: \`@mui/material\`, \`https://mui.com/x/docs\`, \`plugins/<name>/\`, \`$HOME/x\`
- One test: \`npx vitest run src/api -t "<name>"\`
`);
d.out = d.run();
d.has("dead stack.md paths warn, matching ones and non-paths stay quiet", "warn  stack.md paths — .agent-kit/stack.md names 2 path(s) or glob(s) that match nothing: lib/*.py, src/old/; fix or delete them");
// a control character in a detail (an ESC in a dead stack.md path) keeps --json valid
w(stack, "# Stack\n\n- Code: `src/\x1bx/`\n");
const esc = parse(d.run(["--json"]));
check("--json escapes a control character in a detail",
  Array.isArray(esc) && esc.some((o) => o.check === "stack.md paths" && String(o.detail).includes("src/\x1bx/")),
  "--json with a control character in a detail is not valid JSON");
w(stack, "# Stack\n\n- Code: `src/api/**/*.ts`, `src/api/`\n");
d.out = d.run();
d.has("matching stack.md paths are ok", "ok  stack.md paths — all 2 path(s) or glob(s) in .agent-kit/stack.md match files");
rm(stack, d.p("src"), d.p(".github"));
// postEdit entries: a run that never names $AK_FILE warns (it checks more than the edited file)
d.has("no postEdit entries are ok", "ok  postEdit entries — none checks more than the edited file");
json(config, { qualityGates: { postEdit: [{ name: "tsc", run: "npx tsc --noEmit" }, { name: "lint", run: 'eslint "$AK_FILE"' }] } });
d.out = d.run();
d.has("a whole-project postEdit run warns, a per-file one does not", "warn  postEdit entries — qualityGates.postEdit run(s) that never name $AK_FILE check more than the edited file after every edit: tsc; make");
w(config, "{}\n");

// Context imports: no CLAUDE.md warns with the lines to add; the block present is ok; a docs/constitution.md
// that CLAUDE.md does not import warns; an imported file over 200 lines warns with its size.
d.has("no CLAUDE.md: context imports warn with the lines", "warn  context imports — add these lines to CLAUDE.md, each on its own line, so every agent loads the project context (/ak-init does it): @.agent-kit/product.md @.agent-kit/stack.md");
w(d.p("CLAUDE.md"), "# Proj\n\n@.agent-kit/product.md\n@.agent-kit/stack.md\n");
d.out = d.run();
d.has("context imports present are ok", "ok  context imports — CLAUDE.md imports @.agent-kit/product.md @.agent-kit/stack.md");
// a CRLF checkout (Git for Windows' core.autocrlf) holds the same lines
w(d.p("CLAUDE.md"), "# Proj\r\n\r\n@.agent-kit/product.md\r\n@.agent-kit/stack.md\r\n");
d.out = d.run();
d.has("context imports in a CRLF CLAUDE.md are ok", "ok  context imports — CLAUDE.md imports @.agent-kit/product.md @.agent-kit/stack.md");
w(d.p("CLAUDE.md"), "# Proj\n\n@.agent-kit/product.md\n@.agent-kit/stack.md\n");
d.out = d.run();
check("small imports: no size line", !d.out.includes("context import size"), "context import size warned for small files");
md(proj, "docs");
w(d.p("docs/constitution.md"), Array.from({ length: 201 }, (_, i) => `${i + 1}\n`).join(""));
d.out = d.run();
d.has("unimported constitution warns", "(/ak-init does it): @docs/constitution.md");
appendFileSync(d.p("CLAUDE.md"), "@docs/constitution.md\n");
d.out = d.run();
d.has("large import warns with its size", "warn  context import size — docs/constitution.md (201 lines) over 200 lines, loaded into every session");
rm(d.p("CLAUDE.md"), d.p("docs"));

// Unattended git never prompts and keeps the user's own ssh command: a fake ssh logs its env and args, then fails.
const sshLog = join(tmp, "ssh.log");
const fakessh = fakeBin(tmp, "fakessh", `const e = process.env;
require("fs").appendFileSync(${JSON.stringify(sshLog)}, "env=" + (e.GIT_TERMINAL_PROMPT ?? "") + "," + (e.GCM_INTERACTIVE ?? "") + " ssh=" + process.argv.slice(2).join(" ") + "\\n");
process.exitCode = 1;`);
const log = (): string => (existsSync(sshLog) ? readFileSync(sshLog, "utf8") : "");
const mkt = d.at("mkt");
git(tmp, "init", "-q", mkt);
git(mkt, "remote", "add", "origin", "ssh://localhost/kit.git");
json(join(cfg, "plugins", "known_marketplaces.json"), { "agent-kit": { source: { source: "github", repo: "x/agent-kit" }, installLocation: mkt } });
d.run([], { GIT_SSH_COMMAND: fakessh });
check("doctor ls-remote: no prompt, BatchMode appended to the user's GIT_SSH_COMMAND", log().includes("env=0,never ssh=-o BatchMode=yes"), `log:\n${log()}`);
w(sshLog, "");
const spec = d.at("spec");
git(tmp, "init", "-q", spec);
git(spec, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init");
git(spec, "remote", "add", "origin", "ssh://localhost/spec.git");
d.exec(spec, join(KIT, "plugins", "ak-spec", "bin", "ak-create-feature-branch"), ["--short-name", "x"], d.env({ GIT_SSH_COMMAND: fakessh }));
check("ak-create-feature-branch fetch: no prompt, BatchMode appended", log().includes("env=0,never ssh=-o BatchMode=yes"), `log:\n${log()}`);

// The gitleaks line is a contributor-only warning: silent outside the kit checkout (the output of the last
// context-imports run).
for (const t of ["gitleaks"]) {
  check(`no ${t} line outside the kit checkout`, !d.out.includes(`${t} present`), `${t} line outside the kit checkout`);
}
