// ak-doctor in a project that looks like the kit checkout (the gate-tool lines), the ak-team teammate-seat and
// team-override lines, invalid and empty config files, config keys (with and without ak-team), protectedBranches,
// the old docs/audit/ folder and the Orca line.
import { cpSync, readFileSync } from "node:fs";
import { delimiter, join } from "node:path";
import { fakeBin, pathWithout } from "../../scripts/lib/fakes.ts";
import { run } from "../../scripts/lib/harness.ts";
import { check, Doc, json, KIT, md, PATH0, pre, rm, w, which, type Env } from "./_doctor.ts";

const d = new Doc();
const { cfg, proj, tmp } = d;
const config = d.p(".agent-kit/config.json");
// the state the old script had reached here
json(join(cfg, "settings.json"), { autoCompactEnabled: false, idleCompaction: false });
w(d.p(".gitignore"), ".agent-kit/config.local.json\n");

// The gate-tool lines are contributor-only warnings, ok or warn inside a kit checkout; ripgrep (the vet skill's
// scans) and python3 (/reflect, /context-audit) are warnings everywhere. nosc is PATH without those binaries.
md(proj, "scripts");
const nosc = pathWithout(["rg", "python3", "gitleaks"], d.at("nosc"));
w(d.p("scripts/ci-local.sh"), ""); w(d.p("scripts/tools.sh"), ""); // the retired sh launchers no longer mark a kit checkout
d.out = d.run([], { PATH: pre(d.at("linux"), nosc) });
check("a checkout with only the old sh launchers is not the kit", !d.out.includes("gitleaks present"), d.out);
rm(d.p("scripts/ci-local.sh")); rm(d.p("scripts/tools.sh"));
w(d.p("scripts/ci-local.ts"), ""); w(d.p("scripts/tools.ts"), "");
d.out = d.run([], { PATH: pre(d.at("linux"), nosc) });
d.has("missing ripgrep warns with the install line", "warn  ripgrep present — the vet-external-agent-content scans need the rg binary: sudo apt install ripgrep");
d.has("missing python3 warns with the install line", "warn  python3 present — /reflect and /context-audit run Python 3 scripts: sudo apt install python3");
d.has("missing gitleaks warns with the install line", "warn  gitleaks present — kit contributors need it for the secrets gate of node scripts/ci-local.ts: node scripts/tools.ts");
fakeBin(d.at("macos"), "uname", `const a = process.argv.slice(2);
if (a[0] === "-s") console.log("Darwin");
else process.exitCode = require("child_process").spawnSync(${JSON.stringify(which("uname"))}, a, { stdio: "inherit" }).status ?? 1;`);
d.out = d.run([], { PATH: pre(d.at("macos"), nosc) });
d.has("macOS: missing gitleaks names node scripts/tools.ts", "warn  gitleaks present — kit contributors need it for the secrets gate of node scripts/ci-local.ts: node scripts/tools.ts");
const withsc = d.at("withsc");
for (const n of ["rg", "gitleaks"]) fakeBin(withsc, n, "");
fakeBin(withsc, "python3", 'console.log("3.12.1");');
d.out = d.run([], { PATH: pre(withsc, nosc) });
d.has("rg on PATH is ok", `ok  ripgrep present — ${withsc}/rg`);
d.has("gitleaks on PATH is ok", `ok  gitleaks present — ${withsc}/gitleaks`);
d.has("python3 that runs is ok with its version", "ok  python3 present — Python 3.12.1");

// ak-team: tmux and the agent-teams flag are asked for only when a team has a teammate seat; every override
// still read from .claude/teams/ gets a line naming its new place. PATH drops the installed plugin bins.
const clean = PATH0.split(delimiter).filter((p) => !p.includes("/plugins/")).join(delimiter);
const teamBin = join(KIT, "plugins", "ak-team", "bin");
const teamRun = (bin: string, extra: Env = {}): string =>
  d.run([], { CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS: undefined, PATH: pre(bin, clean), ...extra });
json(join(cfg, "settings.json"), { autoCompactEnabled: false, enabledPlugins: { "ak-team@agent-kit": true } });
md(proj, ".claude", "teams", "roles");
w(d.p(".claude/teams/roles/architect.md"), "# project architect\n");
d.out = teamRun(teamBin);
d.has("agent-teams flag asked for, naming the teammate teams", `missing  agent teams feature — add "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS": "1" to the project's .claude/settings.json env (teammate seats in: tech-audit)`);
d.has("old override named with its new place", "warn  team overrides — .claude/teams/roles/architect.md is read from its old place for one more release; move it to .agent-kit/teams/roles/architect.md");
md(tmp, "subkit", "bin"); md(tmp, "subkit", "teams");
cpSync(join(teamBin, "ak-resolve-team"), d.at("subkit", "bin", "ak-resolve-team"));
for (const t of ["spec-tech", "roles", "architect-team"]) cpSync(join(KIT, "plugins", "ak-team", "teams", t), d.at("subkit", "teams", t), { recursive: true });
rm(d.p(".claude/teams"));
d.out = teamRun(d.at("subkit", "bin"));
d.has("no teammate seat: flag not asked for", "ok  agent teams feature — skipped: no team has a teammate seat");
d.has("no old override", "ok  team overrides — nothing read from .claude/teams/");
// Invalid config.json is missing even without the resolver (every hook would read no config); an empty
// config.local.json merges as {} and is fine.
w(config, '{"protectedBranches": ["main"],}\n');
d.out = d.run([], { PATH: clean });
d.has("invalid config.json is missing without the resolver", "missing  config keys — .agent-kit/config.json is not a valid JSON object");
w(config, "{}\n");
w(d.p(".agent-kit/config.local.json"), "");
d.out = teamRun(teamBin);
if (/missing {2}config keys/.test(d.out)) check("empty config.local.json is valid", false, `empty config.local.json is not missing:\n${d.out}`);
else d.has("empty config.local.json is valid", "ok  config keys — .agent-kit/config.local.json valid");
rm(d.p(".agent-kit/config.local.json"));
// Every SPEC §4.1 key is known: contextBudgets (/context-audit) does not warn.
json(config, { contextBudgets: { memoryTokens: 2000 } });
d.out = teamRun(teamBin);
d.has("contextBudgets is a known config key", "ok  config keys — .agent-kit/config.json valid");
// qualityGates.skippedFiles is accepted quietly.
json(config, { qualityGates: { skippedFiles: ["*.md"] } });
d.out = teamRun(teamBin);
d.has("skippedFiles is accepted", "ok  config keys — .agent-kit/config.json valid");
// Config keys: ak-discipline's data/config-keys.json, checked with or without ak-team; an unknown key, top-level or
// nested, names the closest known key; the open maps (teams, review.pathChecklists, ...) take any key below them.
w(config, `{"protectedBranch": ["main"], "qualitygates": {"ci": []}, "git": {"forge": "gitlab", "forgeHost": "gl.example.com", "forgeHots": "x"},
  "guardrails": {"devServers": {"ports": [3000]}}, "teams": {"spec-tech": {"x": 1}}, "review": {"pathChecklists": {"src/**": "a.md"}},
  "zzzzzzzzzz": 1}
`);
for (const mode of ["without", "with"]) {
  d.out = mode === "without" ? d.run([], { PATH: clean }) : teamRun(teamBin);
  d.has(`config keys ${mode} ak-team: protectedBranch`, "warn  config keys — .agent-kit/config.json: unknown key protectedBranch (did you mean protectedBranches?); hooks ignore it");
  d.has(`config keys ${mode} ak-team: qualitygates`, "warn  config keys — .agent-kit/config.json: unknown key qualitygates (did you mean qualityGates?)");
  d.has(`config keys ${mode} ak-team: a nested typo`, "warn  config keys — .agent-kit/config.json: unknown key git.forgeHots (did you mean git.forgeHost?)");
  d.has(`config keys ${mode} ak-team: no close key, no guess`, "warn  config keys — .agent-kit/config.json: unknown key zzzzzzzzzz; hooks ignore it");
  const lines = d.out.split("\n");
  check(`config keys ${mode} ak-team: valid nested keys pass`,
    !lines.some((l) => /unknown key (git\.forge |git\.forgeHost |guardrails|teams|review)/.test(l)) && lines.filter((l) => l.includes("unknown key")).length === 4,
    `a known key warned:\n${lines.filter((l) => l.includes("config keys")).join("\n")}`);
}
w(config, `{"branchStrategy": {"development": "develop"}, "git": {"forge": "gitlab", "forgeHost": "h", "codeHealthWorkflow": "w"}, "release": {"requireCleanCI": false},
  "worktrees": {"root": "wt"}, "reflect": {"extraSessionPaths": []}, "context": {"warnTokens": 1}}
`);
d.out = d.run([], { PATH: clean });
d.has("config keys: valid nested keys without ak-team", "ok  config keys — .agent-kit/config.json valid");
// The data file and the team resolver know the same top-level keys.
const top = (ks: string[]): string => [...new Set(ks.filter(Boolean))].sort().join("\n");
const dataKeys = (JSON.parse(readFileSync(join(KIT, "plugins", "ak-discipline", "data", "config-keys.json"), "utf8")).keys as string[]).map((k) => k.split(".")[0]!);
const resolverKeys = run(process.execPath, [join(teamBin, "ak-resolve-team"), "--print-config-keys"]).out.split("\n");
check("config-keys.json top level equals the resolver's", top(dataKeys) === top(resolverKeys), "config-keys.json top-level keys differ from ak-resolve-team --print-config-keys");
w(config, "{}\n");
// protectedBranches: a glob entry is quiet, an entry of only * warns (it protects every branch).
json(config, { protectedBranches: ["main", "release/*"] });
d.out = d.run();
check("a protectedBranches glob is quiet", !d.out.includes("protected branches"));
json(config, { protectedBranches: ["main", "*"] });
d.out = d.run();
d.has("a protectedBranches entry of only * warns", "warn  protected branches — .agent-kit/config.json: a protectedBranches entry is only *");
w(config, "{}\n");
// tech-audit folder: an old /tech.audit run (docs/audit/<run>/fix-queue.md) warns with the per-run move, also beside docs/tech-audit/.
md(proj, "docs", "audit", "01_01_2026-general-audit");
d.out = d.run();
check("docs/audit without a fix queue is not a kit folder", !d.out.includes("tech-audit folder"));
w(d.p("docs/audit/01_01_2026-general-audit/fix-queue.md"), "");
d.out = d.run();
d.has("old docs/audit warns with the move", "warn  tech-audit folder — docs/audit/ is the /tech.audit folder before its rename; run: mkdir -p docs/tech-audit && mv docs/audit/*/ docs/tech-audit/ && rmdir docs/audit");
md(proj, "docs", "tech-audit");
d.out = d.run();
d.has("old docs/audit beside docs/tech-audit still warns", "warn  tech-audit folder — docs/audit/ is the /tech.audit folder");
rm(d.p("docs/audit"), d.p("docs/tech-audit"));

// Orca: a team-level iUseOrca true turns the check on and runs orca-ide (never bare orca, the screen reader);
// a local top-level false vetoes it, as in ak-resolve-team.
const orcabin = d.at("orcabin");
fakeBin(orcabin, "orca-ide", 'console.log("orca-ide 9.9");');
d.has("Orca skipped without iUseOrca", "ok  Orca reachable — skipped: iUseOrca is not true");
json(config, { iUseOrca: false, teams: { "tech-audit": { iUseOrca: true } } });
d.out = d.run([], { ORCA_CLI_COMMAND: "", PATH: pre(orcabin, PATH0) });
d.has("team-level iUseOrca true runs orca-ide", "ok  Orca reachable — orca-ide 9.9");
json(d.p(".agent-kit/config.local.json"), { iUseOrca: false });
d.out = d.run([], { ORCA_CLI_COMMAND: "", PATH: pre(orcabin, PATH0) });
d.has("local top-level false vetoes a team-level true", "ok  Orca reachable — skipped: iUseOrca is not true");
