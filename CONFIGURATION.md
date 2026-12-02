# Configuration reference

Everything a user can configure in agent-kit: the project profile in `.agent-kit/`, the hook switches,
the environment variables the kit reads, the Claude Code settings it expects, and the agent teams.
Machine setup (tools, install, marketplace) is in [docs/setup.md](docs/setup.md); each plugin's README
has the detail behind its own keys.

Contents:

1. [Where configuration lives](#1-where-configuration-lives)
2. [Config keys](#2-config-keys)
3. [Hook switches](#3-hook-switches)
4. [Environment variables](#4-environment-variables)
5. [Claude Code settings the kit expects](#5-claude-code-settings-the-kit-expects)
6. [Teams](#6-teams)
7. [Complete examples](#7-complete-examples)
8. [Checking your configuration](#8-checking-your-configuration)

## 1. Where configuration lives

| File | Committed | What it holds |
| --- | --- | --- |
| `.agent-kit/config.json` | yes | The project profile: every key in section 2. Must be a JSON object. |
| `.agent-kit/config.local.json` | no (gitignored) | Same schema; your per-machine overrides, merged over `config.json`. |
| `.agent-kit/product.md` | yes | Prose: what the product is, its users, plans, locales, privacy rules. |
| `.agent-kit/stack.md` | yes | Prose: languages, frameworks, code paths, and under `## Verification` the check commands, one per line. |
| `.agent-kit/teams/` | yes | Project roles and seat instructions that replace or extend the kit's (section 6). |
| `.agent-kit/state/` | no (gitignored) | Written by the kit, not by you: `/ak-save` work-state files (`<name>.md`), the quality-gate result stamps (`checks/`) and `/reflect deep`'s `reflect-deep.json`. Kept in the primary checkout so every worktree sees them. |
| `.claude/settings.json` | yes | Claude Code's project settings: plugins on or off, `env` (hook switches), attribution, permissions (section 5). |

`/ak-init` (ak-discipline) creates the `.agent-kit/` files when they are absent, adds the `.gitignore`
lines for `config.local.json`, `state/` and `.claude/worktrees/`, and imports `product.md` and
`stack.md` (and `docs/constitution.md` when present) into the project's `CLAUDE.md`, so every session
and agent loads them. It also writes a memory-placement rule into that block of `CLAUDE.md` (memories go into
this project's memory folder), and with ak-startup on adds `docs/business/raw/` to `.gitignore`.

### How the kit finds and merges it

- **Found by walking up** from the session's working folder (for a hook, the folder of the tool call) to
  the first folder that holds `.agent-kit/config.json`. A `config.local.json` alone is not found: the
  committed file must exist. The team resolver is the exception: it reads `<repo root>/.agent-kit/`
  directly.
- **Merge:** `config.local.json` is merged over `config.json`. Objects merge key by key, at any depth;
  arrays and scalars replace, never concatenate. An empty `config.local.json` counts as `{}`.

  ```json
  // config.json
  { "guardrails": { "devServers": { "ports": [3000, 4000], "commands": ["pnpm dev"] } } }
  // config.local.json
  { "guardrails": { "devServers": { "ports": [3001] } } }
  // effective
  { "guardrails": { "devServers": { "ports": [3001], "commands": ["pnpm dev"] } } }
  ```

- **Full order for teams**, lowest to highest: kit defaults, `config.json`, `config.local.json`, then a
  per-run `--set <seat>.<field>=<value>` (section 6).
- **Unparsable JSON** in either file makes the merged config read as absent: every hook passes. The
  team resolver instead stops with a schema error. Run `/kit-doctor` to find it.

### The core rule: a missing key means the asset quietly does nothing

Every hook, command and gate that needs project data does nothing when its key is absent: it never
blocks, never errors, never asks. A wrong type reads as absent too. Assets that need no project data
work without any config: the destructive-command asks, the sensitive-file guard, the secret notice.
Team workflows without a `teams` entry run the kit's default team.

Hooks ignore unknown keys. `ak-doctor` names every unknown key, nested ones too, with the closest known
key ("did you mean `git.forgeHost`?"), and the team resolver prints a warning for an unknown top-level
key. The known top-level keys are: `protectedBranches`, `branchStrategy`, `release`, `guardrails`,
`qualityGates`, `worktrees`, `git`, `review`, `iUseOrca`, `teams`, `skills`, `companions`, `context`,
`contextBudgets`, `spec`, `reflect`.

## 2. Config keys

Plugin names in the "Read by" columns: ak-guard (guard hooks), ak-git (ship, merge, sync), ak-quality
(gates), ak-discipline (doctor, init, state, context limit, reflect), ak-team (team resolver), ak-spec
(spec pipeline), ak-startup (business board).

### 2.1 Branches and releases

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `protectedBranches` | string array; an entry holding `*`, `?` or `[` is a glob whose `*` and `?` also match `/` (`release/*` covers `release/1.2/rc`), any other entry an exact name | No commit blocking from this key; `commit-pr` accepts any branch; the guard's own-worktree pass treats the `branchStrategy` branches as protected when set, else `main`, `master`, `develop` (a force push also counts the remote's default branch then) | ak-guard `block-commit-on-main`, `careful-destructive-commands` (own-worktree pass); ak-git `commit-pr`, `merge-pr`, `sync`, worktree cleanup, `ak-pr-wait --sync`; ak-discipline `ak-state status`; ak-spec `ak-check-tasks`, `ak-roadmap status` |
| `branchStrategy.development` | string: the working branch (work starts from it, PRs target it, `sync` lands it) | `origin/HEAD`, else the first `protectedBranches` entry that is a plain name, else `main` | ak-guard `block-commit-on-main`; ak-git `commit-pr`, `merge-pr`, `sync`, `release`; ak-quality `ak-check-all` (change-set base); ak-spec feature branches, `ak-resolve-change-dir`, `ak-roadmap`, `ak-verify-inputs`, `spec.implement` (PR base); ak-discipline `ak-state` |
| `branchStrategy.production` | string: the branch releases promote to | `main` | ak-guard `block-commit-on-main`; ak-git `release`, cleanup; ak-spec `ak-roadmap status`, the `ak-archive` gate |
| `release.requireCleanCI` | boolean | `true`: `/release` runs the `qualityGates.ci` gates first | ak-git `release` |

What protection means:

- **Commits and pushes.** ak-guard denies `git commit`, a push to, and a `merge`/`pull`/`rebase`/`cherry-pick`/`revert`/`am`
  on any protected branch: the `protectedBranches` entries **plus** `branchStrategy.development` and
  `.production`. So setting `branchStrategy` alone already protects those two. Fast-forwards
  (`merge --ff-only`, `pull --ff-only`) and forge merges (`gh pr merge`, `glab mr merge`) pass. With any
  protected branch set, a commit on a detached HEAD or in a directory the guard cannot resolve is denied too. This
  guard fails closed: it blocks while Node.js cannot start.
- **Deletion.** ak-git never deletes, and never removes the worktree of, the development branch, the
  production branch (`main` when unset), any `protectedBranches` entry, or `release/*` (always, listed
  or not).
- `ak-doctor` warns on a `protectedBranches` entry of only `*` (every commit denied), and when the
  first `protectedBranches` name differs from the working branch the kit takes.

```json
{
  "protectedBranches": ["main", "develop", "release/*"],
  "branchStrategy": { "development": "develop", "production": "main" },
  "release": { "requireCleanCI": true }
}
```

`/ak-init` proposes `branchStrategy` from `origin` (development = the remote's default branch,
production = a separate `main` or `master` when origin has one) and writes it on your yes.

### 2.2 Git forge

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `git.forge` | `"github"` or `"gitlab"` | Detected from the `origin` URL (after `insteadOf` rewrites): `github.com`, `github.com-<alias>` or `ssh.github.com` → GitHub; `gitlab.com` or `gitlab.com-<alias>` → GitLab; no origin or no host → GitHub (with `git.forge: gitlab` and no origin, forge commands stop); another host → GitLab when `glab auth status --hostname <host>` succeeds, else GitHub. Any other value: forge commands stop with one line naming it | ak-git `ak-forge` (every PR/MR call behind `/commit-pr`, `/merge-pr`, `/release`, `/spec.implement`); ak-discipline `ak-doctor`, `/ak-init` |
| `git.forgeHost` | string: the API host `gh` or `glab` calls | The origin host; `github.com-*` and `gitlab.com-*` SSH aliases read as `github.com` and `gitlab.com` | ak-git `ak-forge`; `ak-doctor` (GitLab checks) |
| `git.codeHealthWorkflow` | string: a GitHub Actions workflow name or file | `/run-code-health` prints "no code-health workflow configured" | ak-git `run-code-health` (GitHub only) |

Set `git.forge` and `git.forgeHost` only for a self-hosted GitLab reached through an SSH alias, or when
detection guesses wrong. `/ak-init` writes `git.forge` for a self-hosted GitLab host it detects.

```json
{ "git": { "forge": "gitlab", "forgeHost": "gitlab.example.com" } }
```

**Which GitHub account.** With gh logged in to several GitHub accounts, forge calls run as the repository's
account, not whichever one is active (that one may not see the repository: "Could not resolve to a
Repository"). It is set on your machine, not in `.agent-kit/`:

1. `github.user` in your git config. An `includeIf` picks it per folder tree, for example in `~/.gitconfig`:

   ```ini
   [includeIf "gitdir:~/work/acme/"]
     path = ~/.gitconfig-acme
   ```

   and in `~/.gitconfig-acme`:

   ```ini
   [github]
     user = my-acme-login
   ```

2. Without `github.user`, an SSH `origin` (`git@<host>:…` or `ssh://…`, after `insteadOf` rewrites, so an SSH
   alias such as `git@github-acme:` counts) names the account itself: `ak-forge` runs
   `ssh -T git@<host>` once and reads the login from GitHub's `Hi <login>!` reply, kept for 24 hours in the
   temp dir (a failed lookup, 1 hour). An HTTPS origin, or another reply, leaves the active account.

The account's token comes from `gh auth token --user <login>`; when gh has none, `ak-forge` prints one line
and uses the active account. A `GH_TOKEN` or `GITHUB_TOKEN` you set yourself wins over both. GitLab is not
covered: glab keeps one login per host.

### 2.3 Guardrails (`guardrails.*`)

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `guardrails.devServers.commands` | string array of command prefixes, matched on word boundaries | No dev-server deny | ak-guard `careful-destructive-commands` (deny: the agent is told you run that server); ak-discipline `/reflect` |
| `guardrails.devServers.ports` | number array: the ports your dev servers use | No stray-listener check | ak-guard (named in the dev-server deny reason); ak-quality Stop gate; ak-discipline `/reflect` |
| `guardrails.devServers.allowedProcessPatterns` | string array of command-line substrings | No exemptions | ak-quality Stop gate: a listener whose command line contains one is never flagged |
| `guardrails.productionDatabases` | array of `{ "toolPattern": <regex>, "projectRefs": [<string>] }` | No production-database asks | ak-guard `confirm-prod-database` |
| `guardrails.protectedConfigs` | glob array; a glob without `/` matches the file name anywhere, one with `/` the path below the project root | No config protection | ak-guard `config-protection` (ask before an edit); ak-spec `ak-check-tasks`; ak-git fixer briefs (files a fix may never loosen) |
| `guardrails.destructiveCommands` | string array of command prefixes, matched on word boundaries | Nothing extra asks | ak-guard `careful-destructive-commands` (ask wherever the prefix appears) |

Details:

- **Stray listeners.** With `ports` set, at the end of a turn ak-quality looks for listening processes
  whose folder is the main checkout or this session's worktree. A listener on another port that this
  session started blocks the turn (stop it); anyone else's is named once, never killed. Worktrees under
  `worktrees.root` are exempt.
- **Production databases.** `toolPattern` is an extended regular expression (`grep -E`) on the MCP tool
  name. A call asks when any top-level string argument equals one of `projectRefs`. A single read-only
  SQL statement (`query` or `sql` argument) passes.
- **Protected configs** are the lint, format, type-check and test configs, and their ignore files: one
  line in an ignore file switches a gate off as surely as an edited config. `/ak-init` suggests a list
  from the files at your root; it never writes it.

```json
{
  "guardrails": {
    "devServers": {
      "commands": ["pnpm dev", "pnpm preview"],
      "ports": [3000, 6006],
      "allowedProcessPatterns": ["storybook"]
    },
    "productionDatabases": [
      { "toolPattern": "^mcp__supabase__(execute_sql|apply_migration)$", "projectRefs": ["<production project ref>"] }
    ],
    "protectedConfigs": ["eslint.config.*", ".prettierrc*", ".prettierignore", "tsconfig*.json", ".github/workflows/*.yml"],
    "destructiveCommands": ["terraform destroy", "./scripts/reset-db.sh"]
  }
}
```

### 2.4 Quality gates (`qualityGates.*`)

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `qualityGates.ci` | array of `{ "name", "run", "parallel"?, "paths"? }` | `ak-check-all` prints "no quality gates configured" and succeeds | ak-quality `ak-check-all` (`/check-all`), and through it ak-git `commit-pr`, `merge-pr`, `release`, and the team lead workflow |
| `qualityGates.skippedFiles` | string array of globs | Built-in list: `*.md`, `*.txt`, `*.rst`, `*.adoc`, `*.csv`, `*.tsv`, `*.xlsx`, `*.xls`, `*.ods`, `*.pdf`, `*.docx`, `*.pptx`, `*.png`, `*.jpg`, `*.jpeg`, `*.gif`, `*.webp`, `*.avif`, `*.svg`, `*.ico` | ak-quality `ak-check-all` (the `ci` gates only) |
| `qualityGates.stop` | array of `{ "name", "run", "parallel"? }` | The Stop gate passes | ak-quality `ak-check-all --stop` and the Stop hook |
| `qualityGates.formatCheck` | command string; the changed files are appended as arguments | No format check | ak-quality `ak-check-all --stop` (runs as the gate `formatCheck`) |
| `qualityGates.postEdit` | ordered array of `{ "name", "filePattern", "run", "mode" }` | No post-edit checks | ak-quality `post-edit-gate` hook |

**`ci`: the full CI-parity set.** `ak-check-all` runs every gate from the config folder, in order,
through bash, and keeps going past failures. Consecutive gates marked `"parallel": true` run side by
side, `AK_PARALLEL_JOBS` at a time (default: half the CPUs); their output is printed whole, in config
order. Leave gates that share state (the same build folder, a database, ports) unmarked: an unmarked
gate runs alone. A gate without `run` fails. `/ak-init` proposes this list from your CI config.
`ak-check-all --changed [--base <ref>]` runs only the gates a change touches, for work before the PR: a gate
with `"paths"` (globs, the `skippedFiles` syntax) runs when a changed file matches one; a gate without it runs
on any change. The full run ignores `paths`.

**`skippedFiles`: when the full checks are skipped.** If every file in the change set (against the
development branch, plus the working tree) matches one of these globs, `ak-check-all` skips the `ci`
gates; CI on the PR still runs in full. Your list replaces the built-in one; `[]` never skips. Matching
is case-insensitive and `.gitignore`-style: `*` and `?` stay inside one folder, `**` crosses folders,
`[...]` is a class, `\` escapes the next character (`app/\[locale\]/**`); a glob without `/` matches
the file name at any depth, one with `/` the path from the repository root, a trailing `/` everything
under it. A glob that cannot compile runs every gate, with a notice.

**`stop` and `formatCheck`: the end-of-turn gate.** A turn that edited files is blocked until
`ak-check-all --stop` passes for the current files, at most twice per file state and result kind (no result,
running, failing); after that the turn ends with the findings shown. The Stop hook never runs a gate
itself: it blocks and prints the command, and the agent runs it in the background. The run happens
from the checkout root, and each `run` gets the changed files (one per line) in `AK_EDITED_FILES` and
in the file named by `AK_EDITED_FILES_FILE`. A list over 100000 bytes is too large for the environment:
a gate that reads `AK_EDITED_FILES` then fails, naming the list file; one that reads only
`AK_EDITED_FILES_FILE` still runs. `formatCheck` gets the same files as arguments. Results are
stamped in `.agent-kit/state/checks/` and reused while the files stay the same; a stamp older than 24 hours is
deleted at the next run. Keep these gates fast
and scoped to the changed files.

**`postEdit`: per-file checks after each Edit or Write.** Every matching entry runs inside the hook
(60-second hook timeout), so keep them quick.

| Field | Meaning |
| --- | --- |
| `name` | Label in the output |
| `filePattern` | A bash glob matched against the edited file's **absolute** path (`*.sh`, `*/api/*.ts`), or several separated by `\|` (`*.ts\|*.tsx`). A relative pattern like `src/*.ts` never matches; write `*/src/*.ts` |
| `run` | Runs through `bash -c` from the config folder, with the edited path in `AK_FILE`. `ak-doctor` warns about a `run` that never names `AK_FILE` |
| `mode` | `block`: a failure blocks, its output is the reason. `advise` (default, also for an unknown value): a failure adds the output to Claude's context. `fix`: an auto-fixer, result and output ignored. `note`: output always added to the context |

Output is cut to 20 lines per entry; the failures of all matching entries add up into one message.

```json
{
  "qualityGates": {
    "ci": [
      { "name": "lint", "run": "pnpm run lint", "parallel": true },
      { "name": "types", "run": "pnpm run typecheck", "parallel": true },
      { "name": "test", "run": "pnpm test" }
    ],
    "skippedFiles": ["*.md", "*.png", "docs/**"],
    "stop": [{ "name": "lint", "run": "tr '\\n' '\\0' <\"$AK_EDITED_FILES_FILE\" | xargs -0 pnpm exec eslint --no-warn-ignored" }],
    "formatCheck": "pnpm exec prettier --check --ignore-unknown",
    "postEdit": [
      { "name": "eslint", "filePattern": "*.ts|*.tsx", "run": "pnpm exec eslint \"$AK_FILE\"", "mode": "advise" },
      { "name": "bash syntax", "filePattern": "*.sh", "run": "bash -n \"$AK_FILE\"", "mode": "block" }
    ]
  }
}
```

The quality-gate hooks run only the config of the session's own repository (its checkout and its
worktrees). A cloned or foreign repository inside your folder never gets its gates run.

### 2.5 Worktrees

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `worktrees.root` | path, relative to the primary checkout (or absolute) | `.claude/worktrees` | ak-git cleanup and `sync`; ak-spec `ak-create-feature-branch`, `ak-resolve-change-dir`; ak-quality Stop gate (exempt from the listener check); ak-discipline `/reflect deep` |
| `worktrees.leftoverProcessPatterns` | string array of process command lines | A worktree with any process running inside it is kept, nothing is stopped | ak-git `ak-cleanup-worktrees` (stops a matching process inside a worktree it would otherwise remove) |

```json
{ "worktrees": { "root": ".claude/worktrees", "leftoverProcessPatterns": ["node .output/server/index.mjs", "vite preview"] } }
```

Cleanup only stops leftover processes in a clean, landed worktree it removes; never in the session's
own, and never in one with unlanded, uncommitted, recently changed or ignored local files.

### 2.6 Code review

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `review.pathChecklists` | object: glob → checklist path (relative to the config folder); globs use the `skippedFiles` syntax | Generic review only | ak-quality `code-review-semantic` (through `ak-check-all --changed-files --checklists`); ak-spec `spec.implement` security reviewer |

```json
{ "review": { "pathChecklists": { "src/api/**": "docs/review/api.md", "*.sql": "docs/review/migrations.md" } } }
```

When a change touches a matching path, the reviewer opens that checklist.

### 2.7 Teams, Orca and skill providers

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `iUseOrca` | boolean | `false`: Codex seats are rejected | ak-team `ak-resolve-team`; `ak-doctor` (Orca check) |
| `teams.<workflow>` | object (section 6) | The kit's default team | ak-team `ak-resolve-team`, called by every team skill |
| `skills.providers` | object: skill name → provider | Every skill dispatches Claude agents as written | Reserved: accepted by `ak-doctor`, but no kit skill reads it yet, so an entry has no effect |

`iUseOrca: true` lets team seats run on Codex through the Orca CLI. Code those seats see goes to
OpenAI under your OpenAI terms: turn it on only for repositories whose code may go there. A per-team
`teams.<workflow>.iUseOrca` wins over the top-level key, except that a top-level `"iUseOrca": false` in
`config.local.json` vetoes Codex for every team on that machine.

### 2.8 Companions

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `companions` | object: name → `false`, or an entry | The kit's recommended list, as is | ak-discipline `ak-doctor` (one `companion:<name>` line each) |

Companions are third-party plugins and skills the kit recommends (`ponytail`, `security-audit`,
`context7`, `archify`, `superpowers`). They are never prerequisites: the doctor installs nothing and a
companion line never fails it. `false` drops one for the project; an object adds your own or changes an
entry (shown as unvetted). Entry fields: `kind` (`plugin` or `skill`), `id` (`<plugin>@<marketplace>`,
or the skill folder name), `install` (commands to show), `why`, `source`, `vetted`.

```json
{
  "companions": {
    "archify": false,
    "my-skill": {
      "kind": "skill",
      "id": "my-skill",
      "install": ["git clone https://example.com/my-skill ~/.claude/skills/my-skill"],
      "why": "Our house review checklist"
    }
  }
}
```

### 2.9 Context limit and context budgets

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `context.warnTokens` | number (e.g. `600000`) | No warning | ak-discipline `context-limit` hook |
| `context.stopTokens` | number (e.g. `700000`) | No stop | ak-discipline `context-limit` hook |
| `contextBudgets` | object of targets, all optional | No targets; the audit still reports the measured values | ak-quality `/context-audit` |

**Context limit.** Opt-in; both keys absent means the hook does nothing. Past `warnTokens` (once per
session and agent) the model is told to propose saving the work (`/ak-save`) and continuing in a fresh
session. Past `stopTokens` every tool is denied except saving: `ak-state`, Read/Write/Edit of
`.agent-kit/state/*.md`, `AskUserQuestion` and `SendMessage`. Leave room between the two marks for the
save and a `/reflect`. With either key set, `ak-doctor` recommends `"autoCompactEnabled": false` and
`"idleCompaction": false` in your user settings, so compaction does not summarise before the handoff.

```json
{ "context": { "warnTokens": 600000, "stopTokens": 700000 } }
```

**Context budgets.** Targets `/context-audit` compares its report with. Fields: `bootTokens`,
`rootInstructionsTokens`, `skillListingTokens`, `skillDescriptionTokens`, `memoryTokens`,
`hookOutputTokensPerSession`, `autocompactTokens` (absent: compared with 400000) — token counts;
`maxRepeatedPrompt` — a count; `agentShareOfSession` — a fraction 0–1; `lowerModel` — skill or agent
name → the model you approved; `keepPlugins` — `<plugin>@<marketplace>` names never proposed for
disabling.

```json
{
  "contextBudgets": {
    "bootTokens": 40000,
    "rootInstructionsTokens": 4000,
    "agentShareOfSession": 0.5,
    "keepPlugins": ["context7@claude-plugins-official"]
  }
}
```

### 2.10 Spec pipeline and reflect

| Key | Type | Absent means | Read by |
| --- | --- | --- | --- |
| `spec.fromCodeReminder` | boolean | No reminder. `true`: in a project with commits and no `docs/phases/` (or `docs/archive/phases/`), each startup shows one line suggesting `/spec.from-code` | ak-spec `phase0-reminder` (SessionStart) |
| `reflect.extraSessionPaths` | array of absolute paths; read from `config.local.json` only | `/reflect deep` reads only the sessions of this checkout and its worktrees | ak-discipline `/reflect deep` |

`spec.fromCodeReminder: true` in `config.json` turns the reminder on for the team; `false` in `config.local.json`
turns it off for you alone. `reflect.extraSessionPaths` names the old locations of a moved
repository, whose past sessions `/reflect deep` should also read; in `config.json` it is ignored, since
the paths belong to one machine.

```json
{ "spec": { "fromCodeReminder": true } }
```

### 2.11 Deprecated names

| Old | Replacement | Status |
| --- | --- | --- |
| `teams.baux-specify` | `teams.spec-specify` | Read with a warning when the new key is absent, until the next major release |
| `teams.align` | `teams.spec-align` | Same |
| `teams.tech-investigate` | `teams.spec-tech` | Same |
| `teams.tech-investigate-feature` | `teams.spec-tech-feature` | Same |
| `.claude/teams/roles/<role>.md`, `.claude/teams/<workflow>/…` | `.agent-kit/teams/…` (same layout) | Read with a warning naming the new place, for one more release; `ak-doctor` lists each file |

## 3. Hook switches

Each switch turns one hook, or a stricter mode of it, on or off. Defaults are in the table; a `_STRICT`
mode is opt-in and adds asks or denies that become the default only in a future major release.
An ak-guard ask or deny ends with the check and the switch that turns it off (or `no off switch`), e.g.
`(ak-guard: careful-destructive-commands; HOOK_CAREFUL=off to disable)`.

| Switch | Default | Plugin | Effect |
| --- | --- | --- | --- |
| `HOOK_CAREFUL` | `on` | ak-guard | Asks before recursive `rm`, force push (not to a named branch outside the protected ones), `reset --hard`, `clean -f`, `checkout -f` / `switch --discard-changes`, `stash clear`, history rewrites and ref/reflog deletion (`reflog expire`, `gc --prune=now`, `update-ref -d`), stopping a process this session did not start (`kill`, `pkill`, `killall`, `fuser -k`), `DROP TABLE`/`DATABASE`/`SCHEMA` / `TRUNCATE`, commands nested too deep to read, and your `guardrails.destructiveCommands`. In the agent's own worktree (a linked worktree on an unprotected branch) recursive `rm` and working-tree resets pass, and in temp dirs recursive `rm`. `off` turns them all off |
| `HOOK_CAREFUL_STRICT` | `off` | ak-guard | Also asks before skipping git hooks (`--no-verify`, `commit -n`, `core.hooksPath`) and before `docker compose down -v`, `docker volume rm`/`prune`, `kubectl delete`, `npm`/`pnpm`/`yarn publish`; denies `Co-authored-by:` / `Generated with` lines in commit, merge and PR text, and `gh pr merge --squash`/`--merge` without a body, and `glab mr merge` without `--message` (or `--squash` without `--squash-message`) |
| `HOOK_DEV_SERVERS` | `on` | ak-guard | The `guardrails.devServers.commands` deny |
| `HOOK_CONFIG_PROTECTION` | `on` | ak-guard | The `guardrails.protectedConfigs` ask |
| `HOOK_CONFIG_PROTECTION_STRICT` | `off` | ak-guard | Also asks before an edit changes a `HOOK_*` entry, sets `disableAllHooks`, turns an `@agent-kit` plugin off, or loosens `protectedBranches`, `guardrails` or `qualityGates` in the kit config; and before Bash writes to those files |
| `HOOK_SENSITIVE_FILES_STRICT` | `off` | ak-guard | Also denies reading secret files (`.env*`, keys, credentials, `~/.ssh`, `~/.aws`, …) and Bash writes to `.env*` and the plugin cache. Writes to `.env*` and the plugin cache through Edit/Write/NotebookEdit or an MCP write tool are denied always |
| `HOOK_SECRET_NOTICE` | `on` | ak-guard | After a Bash command that printed a secret-shaped value, tells the model not to repeat or store it and to have it rotated |
| `HOOK_STOP_QUALITY_GATE` | `on` | ak-quality | Edit recording and the end-of-turn gate (`qualityGates.stop`, `formatCheck`, stray listeners) |
| `HOOK_STOP_QUALITY_GATE_STRICT` | `off` | ak-quality | Blocks once when the final message sets a found defect aside ("pre-existing", "out of scope", …) without a fix or a hand-off line; also when a subagent stops |
| `HOOK_POST_EDIT_GATE` | `on` | ak-quality | The `qualityGates.postEdit` checks |

`block-sensitive-files` (writes), `block-commit-on-main` and `confirm-prod-database` (switched only by `guardrails.productionDatabases`) have no switch. ak-git's worktree cleanup
and ak-spec's startup reminder have none either (the reminder has `spec.fromCodeReminder`); ak-discipline's
context-limit hook is switched by its `context.*` keys.

### Where to set them

1. **Per project, for everyone:** the `env` block of the project's `.claude/settings.json`:

   ```json
   { "env": { "HOOK_CAREFUL_STRICT": "on", "HOOK_SENSITIVE_FILES_STRICT": "on" } }
   ```

   Use `.claude/settings.local.json` (gitignored) for yourself only, or `~/.claude/settings.json` `env`
   for every project.
2. **Per user, every project:** the plugin options. In a session, `/config` (applies at once) or
   `/plugin configure ak-guard@agent-kit`; through the agent or by path (section 8), `ak-switch` lists them and
   `ak-switch <option> on|off` saves one (applies after `/reload-plugins` or in the next session). Each
   switch has a boolean option named after it in lower case: `hook_careful`, `hook_careful_strict`,
   `hook_dev_servers`, `hook_config_protection`, `hook_config_protection_strict`,
   `hook_sensitive_files_strict`, `hook_secret_notice` (ak-guard); `hook_stop_quality_gate`,
   `hook_stop_quality_gate_strict`, `hook_post_edit_gate` (ak-quality). `true` is `on`, `false` is `off`.
3. **Your shell profile:** `export HOOK_CAREFUL_STRICT=on` before starting `claude`.

**Precedence:** a `HOOK_*` environment value the hook receives (from a settings `env` block or the shell)
wins over the plugin option; the option wins over the default. Between settings files Claude Code's own
order applies (local over project over user). `/config` does not show a settings `env` value that
overrides an option; `ak-doctor`'s "hook switches" line names it.

An inline prefix (`HOOK_CAREFUL=off git reset --hard`) never reaches the hook: the hook runs in Claude
Code's environment, not in your command's.

## 4. Environment variables

Variables you may set (in a settings `env` block or your shell):

| Variable | Read by | Effect |
| --- | --- | --- |
| `AK_PARALLEL_JOBS` | ak-quality `ak-check-all`; `/reflect deep` | How many `"parallel": true` gates (or readers) run at once. Default: half the CPUs; `1` runs everything serially |
| `AK_VERBOSE=1` | ak-quality `ak-check-all` | Full gate output, also when an agent runs it |
| `AK_COMPACT_QUALITY_LOGS=1` | ak-quality `ak-check-all` | Compact gate output (a pass is one line, a failure its log path and last 30 lines), also outside Claude Code. Compact is already the default when Claude Code runs it with no terminal |
| `AK_UNATTENDED=on` | ak-guard | For runs nobody watches (a headless `claude -p`): every guard ask denies instead, with the same reason and one line to use the safer form or stop. Unset or any other value: the asks stay asks. ak-guard README, "Unattended runs" |
| `AK_BASH` | every kit command that runs your gate commands | The bash that runs `qualityGates` commands. Default: `bash` from PATH; on Windows, Git Bash at Git's default path or beside `git.exe`. A WSL launcher is never used |
| `ORCA_CLI_COMMAND` | ak-team resolver, Codex dispatch, `ak-doctor` | The Orca CLI. Default `orca-ide` (never bare `orca`: on Linux that is the GNOME screen reader). Only with `iUseOrca` |
| `CODEX_HOME` | ak-team resolver | Where Codex keeps `config.toml` (MCP servers for a Codex seat's `requires`). Default `~/.codex` |
| `CLAUDE_CONFIG_DIR` | ak-guard, ak-team resolver, `ak-doctor`, `ak-switch`, `/context-audit`, `/reflect`, `/memory-hygiene`, `/kit-update` | Claude Code's profile folder, for a second profile. Default `~/.claude`. The kit reads settings, installed plugins, `.claude.json` and transcripts from there, and guards its `plugins/` folder |

Claude Code variables the kit relies on (set in `.claude/settings.json` `env` unless noted):

| Variable | Why |
| --- | --- |
| `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1` | Needed with ak-team or ak-startup when a team has teammate seats (`/tech.audit` and `/spec.align` always do). `/ak-init` adds it; `ak-doctor` checks it |
| `CLAUDE_CODE_GIT_BASH_PATH` | Windows: point it at Git Bash's `bash.exe` when Git is in a non-standard place. Never at `System32\bash.exe` or a `WindowsApps` `bash.exe` (those start WSL). `ak-doctor` checks it |
| `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1` | Shell: fetch a private fork of the kit marketplace over HTTPS instead of SSH |
| `CLAUDE_CODE_TMPDIR` | Where Claude Code keeps its temp folder; the guards' temp-folder pass follows it |
| `ANTHROPIC_DEFAULT_OPUS_MODEL`, `ANTHROPIC_DEFAULT_SONNET_MODEL`, `ANTHROPIC_DEFAULT_HAIKU_MODEL` | Kit skills and team seats pin model aliases (`opus`, `sonnet`, `haiku`); these remap what an alias resolves to |
| `CLAUDE_CODE_PROJECT_DIR_NAME`, `autoMemoryDirectory` (setting) | Where `/memory-hygiene` finds this project's memory folder; `autoMemoryDirectory` counts only from `settings.local.json` or user settings |
| `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE` | Read and reported by `/context-audit`, which may propose a value (a percentage of the model's window; about 400000 tokens is the recommended point) |

Variables the kit sets for **your** commands:

| Variable | Set for | Value |
| --- | --- | --- |
| `AK_FILE` | `qualityGates.postEdit` `run` | Absolute path of the edited file |
| `AK_EDITED_FILES` | `qualityGates.stop` `run` | The change set's existing files, one per line (left unset over 100000 bytes) |
| `AK_EDITED_FILES_FILE` | `qualityGates.stop` `run` | Path of a file holding the same list; prefer it for large change sets |

## 5. Claude Code settings the kit expects

A project commits only these parts of `.claude/settings.json` for the kit; everything else stays its
own. `/ak-init` adds them without overwriting existing values (the attribution block it always sets).

```json
{
  "enabledPlugins": {
    "ak-core@agent-kit": true,
    "ak-team@agent-kit": true,
    "ak-spec@agent-kit": true
  },
  "env": { "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS": "1" },
  "attribution": { "commit": "", "pr": "", "sessionUrl": false },
  "permissions": { "deny": ["Read(/docs/archive/**)"] }
}
```

| Part | Why |
| --- | --- |
| `enabledPlugins` | `true` turns on a default-off plugin (`ak-team`, `ak-spec`, `ak-startup`); `"<plugin>@agent-kit": false` turns off a default-on one (`ak-guard`, `ak-git`, `ak-quality`, `ak-discipline`, pulled in by `ak-core`). Plugin IDs are the same on every machine, so the line works for everyone. Commit only plugins the public marketplace has: `ak-doctor` warns otherwise |
| `env` | `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` for teams with teammate seats (also start Claude Code inside tmux), and any `HOOK_*` switches the project wants |
| `attribution` | No AI attribution in commits and PRs. Use this object form: Claude Code before v2.1.281 rejects `"attribution": false` and skips the whole file. `ak-doctor` warns when it is not set |
| `permissions.deny` `Read(/docs/archive/**)` | With ak-spec: keeps agents out of archived spec work, which they read only through `ak-archive show <id>` when you ask. Pair it with `docs/archive/.ignore` holding the single line `*`. A Bash `grep -r` from the repository root still reaches the archive |

Never commit:

- `extraKnownMarketplaces.agent-kit`. An entry whose source differs from a user's own registration
  fails every session start with `Cannot add marketplace "agent-kit": its source doesn't match …`;
  `ak-doctor` reports it.
- A project-scope plugin install. Install kit plugins at user scope only; a project-scope row is keyed
  by folder path, so a linked worktree loads the wrong row.
- Local copies of kit components (`.claude/skills/<name>/`, `.claude/commands/<name>.md`,
  `.claude/hooks/<name>.sh` with a kit component's name): they silently win over the plugin.

User settings the kit recommends but never writes: `"autoCompactEnabled": false` and
`"idleCompaction": false` in `~/.claude/settings.json` (`$CLAUDE_CONFIG_DIR/settings.json`) when the
context-limit hook is on (section 2.9).

## 6. Teams

ak-team's resolver (`ak-resolve-team`) builds the roster for every team skill: it merges the kit's team
file with your `teams.<workflow>` config and your `.agent-kit/teams/` files, validates the result, and
fails closed (nothing is spawned) on any error.

### 6.1 The kit teams

| Workflow (`teams.<…>`) | Skill | Kit seats (role; `!` = required) | Spawn default |
| --- | --- | --- | --- |
| `spec-specify` | `/spec.specify` (ak-spec) | `ba-requirements` (business-analyst!, lead), `ux-design` (designer!), `ba-quality` (business-analyst), `ux-review` (designer) | teammate |
| `spec-align` | `/spec.align` (ak-spec) | `ba-lead` (business-analyst!), `architect-lead` (architect!) | teammate (locked) |
| `spec-tech` | `/spec.tech` (ak-spec; team file in ak-team) | `architect-infra`, `architect-quality`, `architect-perf`, `architect-refactoring` | subagent |
| `spec-tech-feature` | `/spec.tech` for features | the four above, plus `architect-feature` (architect!) | subagent |
| `spec-implement` | `/spec.implement` (ak-spec) | `architect`!, `backend-developer`, `frontend-developer`, `fullstack-developer`, `verifier`! (sonnet), `simplify-reviewer` (sonnet), `security-reviewer`!, `spec-verify` (sonnet), `exit-reviewer`! | subagent (review seats fresh) |
| `spec-challenge` | `/spec.challenge` (ak-spec) | `executor` (developer!), `breaker` (architect!), `simplicity` (architect-refactoring!) | fresh |
| `spec-from-code` | `/spec.from-code` (ak-spec) | `miner` (architect!), `verifier` (verifier!, sonnet) | subagent |
| `tech-audit` | `/tech.audit` (ak-team) | the four architect flavors | teammate (locked) |
| `team-decide` | `/team.decide` (ak-team) | `skeptic`, `pragmatist`, `critic` (architect!) | fresh |
| `board` | `/startup.board` (ak-startup) | `ceo`!, `cmo`, `cfo`, `coo`, `seo-specialist`, `cto` | subagent |

Every kit seat runs on Claude `opus` unless the table says otherwise. A `teams.<workflow>` key that names
no workflow prints a warning and is never read.

### 6.2 What a project can change

Under `teams.<workflow>`:

| Key | Meaning |
| --- | --- |
| `defaults` | Seat fields applied to every seat of the team: `runtime`, `model`, `effort`, `count`, `requires`, `fallback`, `spawn` |
| `seats.<seat>` | Fields for one seat, merged field by field over the kit seat. A seat name the kit does not have adds a seat, which must own outputs no other seat owns |
| `replace` | `true` drops every kit seat: the project defines the whole team |
| `iUseOrca` | Codex allowed for this team (wins over the top-level key) |
| `developers` | `{ "mode": "auto" \| "single" \| "split", "splitAbove": <integer ≥ 1> }`: how `/spec.implement` staffs developers (kit default `auto`, `30`: one full-stack developer up to 30 tasks, backend + frontend above). Its `--devs` flag wins |
| `assembly` | `{ "seat", "phase" }`: the lead seat and the phase it assembles in |

Seat fields:

| Field | Meaning |
| --- | --- |
| `role` | Role file name, found by the search in 6.3 |
| `instructions` | Seat instruction file, relative to the kit team file's folder; `.agent-kit/teams/<workflow>/<path>` wins when present |
| `phase` | Integer. A seat reads only outputs of lower phases; seats in one phase run in parallel |
| `lead` | `true` on at most one seat; exactly one when the team declares `assembly` |
| `required` | The seat cannot be disabled |
| `enabled` | `false` removes a non-required seat; its outputs fold into the first enabled seat of the same role |
| `runtime` | `claude` (default) or `codex` (only with `iUseOrca`). A Codex seat needs its own `model` (a Codex model id) and `effort`; a Claude model such as the default `opus` is refused |
| `model` | Claude: `opus`, `sonnet` or `haiku` (never left empty, never `fable`). Codex: a Codex model id |
| `effort` | Claude: `low`, `medium`, `high`, `xhigh`, `max`. Codex: `none`, `minimal`, `low`, `medium`, `high`, `xhigh` |
| `spawn` | Claude only: `teammate`, `subagent` or `fresh` (no `CLAUDE.md`, memory or lead history). Must be one the kit team allows: some teams lock it |
| `count`, `shards` | More than one agent for a seat, splitting its outputs by the named shards (`count` needs at least that many shards) |
| `outputs` | Files the seat owns under the skill's output folder |
| `authority` | Topics on which the seat's findings win a conflict |
| `requires` | Capabilities, each `mcp:<server>`, checked in `.mcp.json` and `~/.claude.json` (`$CLAUDE_CONFIG_DIR/.claude.json`); Codex: its `config.toml`. MCP servers from plugins and claude.ai connectors are not seen: declare the server in `.mcp.json` |
| `tools` | Tools the agent may use, stated in its prompt (a non-empty list) |
| `scope` | Globs of the repository the agent may change (a non-empty list) |
| `fallback` | Codex only: `"claude"` runs the seat on Claude when Orca is unreachable |

Lists (`outputs`, `shards`, `requires`, `scope`, `tools`) replace the kit's. An unknown key inside
`teams.<workflow>` is an error. When you define a team only in part, the kit fills the rest and the run
prints `team config partial — using defaults for: …`.

Merge order, lowest to highest: the kit team's `defaults` → the kit seat → `config.json`
`teams.<workflow>.defaults` → its seat → the same two from `config.local.json` → a per-run
`--set <seat>.<field>=<value>` (for example `--set ux-review.model=sonnet`, which some skills pass on
your request).

```json
{
  "teams": {
    "spec-specify": {
      "seats": {
        "ux-review": { "model": "sonnet", "outputs": ["2-design/accessibility.md", "2-design/i18n.md", "2-design/plan-gating.md"] },
        "ux-design": { "requires": ["mcp:nuxt-ui"] },
        "ba-quality": { "count": 2 }
      }
    },
    "spec-tech": { "defaults": { "effort": "high" } },
    "spec-implement": { "developers": { "mode": "split", "splitAbove": 20 }, "seats": { "spec-verify": { "model": "opus" } } },
    "board": { "seats": { "seo-specialist": { "enabled": false } } }
  }
}
```

Fewer agents: `"ba-quality": { "enabled": false }` folds its outputs into `ba-requirements`, giving a
1 BA + 1 UX team.

### 6.3 Project roles and seat instructions

```text
.agent-kit/teams/
├── roles/<role>.md                  the project's role, for every team
├── <workflow>/roles/<role>.md       the role for one team only (wins over roles/)
└── <workflow>/<instructions path>   a seat instruction file, at the path the kit team file names
```

The role search, first hit wins: `.agent-kit/teams/<workflow>/roles/<role>.md`,
`.agent-kit/teams/roles/<role>.md`, the old `.claude/teams/roles/<role>.md` (with a warning), then the
kit's roles. A project role **replaces** the kit's unless its frontmatter extends it:

```markdown
---
name: Architect (our stack)
extends: kit:architect
---

## Project rules

- What this project adds to the kit's architect role.
```

`extends: kit:<role>` builds on the kit role, `extends: <path from the repo root>` on any file in the
repository, `extends: <file>` on a file in the same folder. A missing target or a loop stops the run.
A new role starts from ak-team's `teams/roles/_template.md`. Every role reads `.agent-kit/stack.md` and
`.agent-kit/product.md` first: product facts go there, not in role files.

## 7. Complete examples

### 7.1 Minimal

About what `/ak-init` writes for a project on a single `main` branch with no CI to mirror (production
then defaults to `main`). Guards that need no config are already active; everything else stays off.

```json
{
  "protectedBranches": ["main"],
  "branchStrategy": { "development": "main" },
  "qualityGates": { "ci": [] }
}
```

### 7.2 A typical web app (example)

A pnpm, Next.js-style project with a `develop`/`main` flow. The commands are illustrative: use your
project's own scripts.

`.agent-kit/config.json`:

```json
{
  "protectedBranches": ["main", "develop"],
  "branchStrategy": { "development": "develop", "production": "main" },
  "release": { "requireCleanCI": true },
  "guardrails": {
    "devServers": {
      "commands": ["pnpm dev", "next dev", "pnpm start"],
      "ports": [3000],
      "allowedProcessPatterns": ["storybook"]
    },
    "productionDatabases": [
      { "toolPattern": "^mcp__supabase__(execute_sql|apply_migration)$", "projectRefs": ["<production project ref>"] }
    ],
    "protectedConfigs": ["eslint.config.*", ".prettierrc*", ".prettierignore", "tsconfig*.json", "vitest.config.*", "next.config.*"],
    "destructiveCommands": ["pnpm db:reset", "supabase db reset"]
  },
  "qualityGates": {
    "ci": [
      { "name": "lint", "run": "pnpm lint", "parallel": true },
      { "name": "types", "run": "pnpm exec tsc --noEmit", "parallel": true },
      { "name": "test", "run": "pnpm test --run" },
      { "name": "build", "run": "pnpm build" }
    ],
    "skippedFiles": ["*.md", "*.png", "*.svg", "docs/**"],
    "stop": [{ "name": "types", "run": "pnpm exec tsc --noEmit" }],
    "formatCheck": "pnpm exec prettier --check --ignore-unknown",
    "postEdit": [
      { "name": "eslint", "filePattern": "*.ts|*.tsx", "run": "pnpm exec eslint \"$AK_FILE\"", "mode": "advise" },
      { "name": "prettier", "filePattern": "*.ts|*.tsx|*.css|*.json", "run": "pnpm exec prettier --write \"$AK_FILE\"", "mode": "fix" }
    ]
  },
  "worktrees": { "root": ".claude/worktrees", "leftoverProcessPatterns": ["next start", "next dev"] },
  "git": { "codeHealthWorkflow": "Code Health" },
  "review": { "pathChecklists": { "app/api/**": "docs/review/api.md", "supabase/migrations/**": "docs/review/migrations.md" } },
  "context": { "warnTokens": 600000, "stopTokens": 700000 }
}
```

`.agent-kit/config.local.json` (one developer's machine, gitignored):

```json
{
  "guardrails": { "devServers": { "ports": [3001] } },
  "spec": { "fromCodeReminder": true }
}
```

`.claude/settings.json`:

```json
{
  "enabledPlugins": { "ak-core@agent-kit": true },
  "env": { "HOOK_CAREFUL_STRICT": "on", "HOOK_CONFIG_PROTECTION_STRICT": "on" },
  "attribution": { "commit": "", "pr": "", "sessionUrl": false }
}
```

### 7.3 A GitLab project

A project on a self-hosted GitLab reached through an SSH alias, with merge-request gates mirrored from
`.gitlab-ci.yml` and the spec pipeline on. On `gitlab.com` the `git` block is not needed: the forge is
detected from `origin`. `run-code-health` is GitHub-only, so no `codeHealthWorkflow`.

`.agent-kit/config.json`:

```json
{
  "protectedBranches": ["main", "release/*"],
  "branchStrategy": { "development": "main" },
  "git": { "forge": "gitlab", "forgeHost": "gitlab.example.com" },
  "qualityGates": {
    "ci": [
      { "name": "lint", "run": "cd coreApi && yarn lint" },
      { "name": "unit", "run": "cd coreApi && yarn test" }
    ],
    "stop": [{ "name": "lint", "run": "cd coreApi && yarn lint" }]
  },
  "teams": { "spec-specify": { "seats": { "ux-review": { "model": "sonnet" } } } }
}
```

`.claude/settings.json`:

```json
{
  "enabledPlugins": { "ak-core@agent-kit": true, "ak-team@agent-kit": true, "ak-spec@agent-kit": true },
  "env": { "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS": "1" },
  "attribution": { "commit": "", "pr": "", "sessionUrl": false },
  "permissions": { "deny": ["Read(/docs/archive/**)"] }
}
```

Plus `docs/archive/.ignore` holding `*`, and `glab auth login --hostname gitlab.example.com` on each
machine ([docs/setup.md](docs/setup.md) section 12 covers accounts and SSH aliases).

## 8. Checking your configuration

| Command | What it shows |
| --- | --- |
| `/kit-doctor` (or `ak-doctor`) | Every prerequisite; unknown config keys with the closest known one; settings the kit expects; hook switch overrides; `postEdit` entries that ignore `AK_FILE`; whether ak-guard's hooks load (`hooks load`: a canned `git reset --hard` must ask) |
| `ak-config '<jq filter>'` | The merged config as the hooks see it, e.g. `ak-config '.qualityGates'` |
| `ak-git-sync --print-config` | The branches, protected list and worktree root ak-git resolved |
| `ak-check-all --changed-files --checklists` | The change set and the `review.pathChecklists` entries it touches |
| `ak-resolve-team <workflow> --project . [--team <team file>]` | The resolved team roster, or every validation error. Teams shipped by ak-spec or ak-startup need `--team` with that plugin's `teams/<workflow>/team.json` |
| `ak-switch` | The hook switch options and their current values |

The `ak-*` commands are on the PATH of Claude Code's Bash tool only, so the agent runs them for you. Your own
terminal does not have them; call one by its installed path, for example:

```sh
"$(claude plugin list --json | jq -r '.[] | select(.id == "ak-discipline@agent-kit" and .scope == "user") | .installPath')/bin/ak-doctor"
```
