# agent-kit

agent-kit is a Claude Code plugin marketplace that makes agents work by your team's rules in your
repositories. Hooks block or ask before risky actions, work reaches protected branches only through pull
requests that pass the same checks CI runs, and skills carry the working discipline, agent teams, a
specification pipeline and a startup toolkit. Each project sets its rules in one file,
`.agent-kit/config.json`; a rule whose key is absent does nothing.

## Install

agent-kit runs on Linux, macOS and Windows: its hooks and commands are TypeScript run by Node.js. Install the
[requirements](#requirements) first (Node.js 24+, Claude Code 2.1.139+, git): without it (or on an older one) the two
fail-closed guards block every edit and Bash command, and the other hooks check nothing. Then, once per machine:

```sh
claude plugin marketplace add II-Tech-Ivan-Ivanov/agent-kit
claude plugin install ak-core@agent-kit
```

`ak-core` has no files of its own. It pulls in the four default plugins: `ak-guard`, `ak-git`,
`ak-quality` and `ak-discipline`. Install at user scope only, never with `--scope project`: a
project-scope install is keyed by folder path and hides the plugins in git worktrees.

Then, in each repository, start Claude Code and run `/ak-init`. It writes `.agent-kit/config.json`
(proposing the branch strategy from `origin` and the quality gates from your CI config, both on your
yes), `.agent-kit/product.md` and `stack.md`, the `.claude/settings.json` lines, and the `CLAUDE.md`
imports that give every agent the project context. It ends by running `ak-doctor`.

The optional plugins `ak-team`, `ak-spec` and `ak-startup` are off by default. Install them once per
machine, then enable them in the project's committed `.claude/settings.json` (`/ak-init` adds the lines
for the ones you pick):

```sh
claude plugin install ak-spec@agent-kit   # pulls in ak-team
```

```json
{ "enabledPlugins": { "ak-team@agent-kit": true, "ak-spec@agent-kit": true } }
```

`"<plugin>@agent-kit": false` there turns a default plugin off for that project. `/kit-update` updates
every enabled kit plugin that is behind.

## What's inside

| Plugin          | Default | Purpose                                                                    |
| --------------- | ------- | -------------------------------------------------------------------------- |
| `ak-guard`      | on      | Hooks that deny or ask before risky tool calls                              |
| `ak-git`        | on      | Branch, PR, merge and worktree flow for GitHub and GitLab                    |
| `ak-quality`    | on      | CI-parity checks, per-edit and end-of-turn gates, session cost audit        |
| `ak-discipline` | on      | Working rules, project setup, saved work state, the setup doctor            |
| `ak-team`       | off     | Configurable agent teams, codebase audit, decision review                   |
| `ak-spec`       | off     | Specification pipeline from roadmap to merged pull request                  |
| `ak-startup`    | off     | Advisory board, business record and numbers for a startup                   |

Skills marked *auto* load on their own when the situation calls for them; the others are commands you
type.

### ak-guard

Hooks that stop an agent's accidents before they happen. They read the rules from
`.agent-kit/config.json`.

| Hook                 | What it does                                                                                                                                                                                                                    |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Protected branches   | Denies `git commit`, `push`, `merge`, `pull`, `rebase`, `cherry-pick`, `revert` and `am` that would change a branch in `protectedBranches` or `branchStrategy`. Fast-forwards and `gh pr merge` / `glab mr merge` pass: protected branches change only through a PR or MR. |
| Destructive commands | Asks before recursive `rm`, `git push --force`, `reset --hard`, `checkout .`, `clean -f`, history rewrites, `DROP` / `TRUNCATE`, killing a process the session did not start, and every prefix in `guardrails.destructiveCommands`. Cleanup inside the agent's own worktree passes. Denies starting a dev server listed in `guardrails.devServers.commands`. |
| Sensitive files      | Denies writes to `.env*` files (not `.env.example`) and to the Claude Code plugin cache, also through MCP tools and symlinks.                                                                                                   |
| Config protection    | Asks before an edit to a file matching `guardrails.protectedConfigs`, so an agent cannot loosen a lint or type config to get green.                                                                                             |
| Production databases | Asks before an MCP call that targets a database listed in `guardrails.productionDatabases`. A single read-only SQL statement passes.                                                                                            |
| Secret notice        | Scans each Bash command's output for API keys, tokens and private keys. On a hit it tells the agent not to repeat or store the value and to have you rotate it. Never blocks.                                                  |

Opt-in strict mode (`HOOK_<NAME>_STRICT=on`) adds more: reads of secret files (`.env*`, keys,
credentials) denied, an ask before an agent switches a guard off or loosens the kit config, an ask
before `--no-verify` and data-wiping or publishing commands, and a deny for commits and PRs carrying
`Co-authored-by:` or `Generated with` lines. Switches (`HOOK_CAREFUL=off`, `HOOK_SENSITIVE_FILES_STRICT=on`, …)
go in the project's `.claude/settings.json` `env` block, or once for all projects in
`/plugin configure ak-guard@agent-kit`.

### ak-git

Work moves from a branch to a merged PR and the checkout cleans up after it. The forge comes from the
`origin` URL (or `git.forge`): GitHub through `gh`, GitLab through `glab`.

| Command / hook                 | What it does                                                                                                                                                                                                               |
| ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/commit-pr`                   | Moves uncommitted work off the default branch onto a new branch, runs `/check-all`, commits, pushes and opens a PR. Stops at the PR unless you asked to ship, merge or land.                                               |
| `/merge-pr`                    | Runs only when you ask to merge or ship. Waits for CI, fixes failing checks at the root cause (bounded), merges only the commit that went green, deletes the remote branch, then runs `/sync`. GitHub: a squash with a conventional subject. GitLab: the project's merge method and squash setting. |
| `/sync`                        | Fast-forwards the primary checkout and the current worktree to the default branch, deletes branches whose work has landed, removes idle landed worktrees. `--dry-run` previews.                                            |
| `/release`                     | Opens the promotion PR from the development branch to the production branch, after checking a clean checkout and green gates. Never merges.                                                                               |
| `/run-code-health`             | Dispatches the project's GitHub code-health workflow (`git.codeHealthWorkflow`); `watch` follows it to the end. GitHub only.                                                                                               |
| `worktree-coordination` (auto) | Reads branch, worktree and status before any branch or worktree operation; asks before destructive or shared-state changes.                                                                                                |
| Session-start cleanup          | Removes clean worktrees whose work has landed and reports the ones that still hold work. In the terminal those show with Keep / Ship / Delete buttons.                                                                     |

### ak-quality

The project's own checks, run where they cannot be skipped.

| Command / hook                | What it does                                                                                                                                                                                                 |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `/check-all`                  | Runs every `qualityGates.ci` gate in order, side by side where a gate is marked `parallel`, and reports. A change of only docs or images skips them. Reports, never fixes.                                   |
| `/context-audit`              | Reads the project's session transcripts: what loads at session start, spend in API-equivalent USD, agents, skill and lower-model candidates. Turns the top savings into proposals.                           |
| `fixing-found-bugs` (auto)    | A defect noticed during other work is fixed in the current scope, not parked as "pre-existing" or "out of scope".                                                                                            |
| `code-review-semantic` (auto) | Reviews open the files and trace the logic instead of counting grep hits; per-path checklists from `review.pathChecklists`.                                                                                  |
| Post-edit gate                | After each edit, runs the `qualityGates.postEdit` entries whose `filePattern` matches the file. `block` stops the agent with the output, `advise` adds it to the context, `fix` runs an auto-fixer.          |
| Stop gate                     | A turn that edited files ends only after `qualityGates.stop` and `formatCheck` passed on the current files. The agent runs them in the background; the hook reads the result and runs no gate itself. It also flags a dev server the session left listening on a port outside `guardrails.devServers.ports`. |

### ak-discipline

Rules for how an agent works, plus project setup and work state that survives a restart.

| Command / hook                       | What it does                                                                                                                                                                                         |
| ------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/ak-init`                           | Sets up a repository for the kit (see [Install](#install)).                                                                                                                                          |
| `/kit-doctor`                        | Runs `ak-doctor`: tools and versions, plugin installs, the forge CLI, the project config (an unknown key gets the closest known one). Each line that is not `ok` names its fix.                         |
| `/kit-update`                        | Updates every enabled kit plugin that is behind, prints each CHANGELOG range, runs the doctor. `check` only reports.                                                                                 |
| `/kit-issue`                         | Drafts a bug report or idea with live facts (versions, doctor lines), searches for duplicates, shows the draft and files it to this repository with `gh` on your yes.                                 |
| `/reflect`                           | Session close-out: traces each problem to the rule file that should have prevented it, proposes fixes, writes durable lessons. `/reflect deep` does it across the project's recent sessions.          |
| `/aside`                             | Answers a side question read-only, then resumes the task.                                                                                                                                             |
| `/ak-save`, `/ak-resume`             | Saves where the work stopped (next step, what was done with evidence, what failed and must not be retried, open questions) to `.agent-kit/state/<branch>.md`, and resumes from it in a fresh session. |
| `/ak-status`                         | Every open piece of work in one table: saved states, worktrees, branches with uncommitted, unpushed and PR state. You pick an action per row.                                                        |
| `clarify-first` (auto)               | Every assumption, contradiction or unrequested requirement becomes a numbered question with a concrete scenario, asked before the work goes on; answers are recorded.                               |
| `loop-check` (auto)                  | Before an unattended loop: a machine-checkable exit, a must-not list, a retry cap, an independent judge and a recorded blocked state.                                                                 |
| `vet-external-agent-content` (auto)  | Before you adopt third-party skills, hooks, plugins or MCP configs: scans them for prompt injection, hidden unicode and config-surface attacks, and lists every hook they register.                    |
| Context limit (opt-in)               | Past `context.warnTokens`, asks the agent to save state for a fresh session; past `context.stopTokens`, denies every tool except saving state.                                                       |

### ak-team

Agent teams whose seats, models and tools a project configures in `teams.<workflow>`. Teammate seats run
in tmux panes; seats can also run as subagents, as fresh agents without the project memory, or on Codex
through Orca (`iUseOrca`).

| Command / skill                         | What it does                                                                                                                                                                                       |
| --------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/tech.audit`                           | Four architects (infra, performance, quality, refactoring) audit the codebase and cross-review; the lead writes a fix queue under `docs/tech-audit/`. Every finding cites `path:line` with verbatim evidence, checked against the code. A re-run marks each earlier row fixed, open, won't-fix or resurfaced. |
| `/team.decide`                          | Three fresh agents (skeptic, pragmatist, critic) each give a blind view on one decision that is expensive to undo. The lead writes a record under `docs/decisions/`: pick, runner-up, strongest argument against, kill criteria, review date, every dissent. You decide. |
| `agent-team-lead-workflow` (auto)       | The lead's order of work: dispatch from the roster, verify each result from the repository at one commit, run the full check set, security and performance review.                                |
| `spawn-team-with-command-model` (auto)  | Every seat's model comes from the resolved roster and is passed at every spawn.                                                                                                                   |
| `ak-resolve-team`                       | Merges the kit's default team with the project's overrides and validates the roster, reporting every error at once, before anything spawns.                                                       |

### ak-spec

A specification pipeline that turns a feature request into a merged pull request. Each change lives in
`docs/changes/<slug>/` on its own branch and worktree.

| Command                    | What it does                                                                                                                                                                                         |
| -------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/spec.roadmap`            | The product owner plans phases, epics and change requests with you; edits go on a plan branch, only what you accepted.                                                                               |
| `/spec.from-code`          | Writes phase 0 from an existing codebase: you confirm the functional areas, then one agent per area writes its requirements with `path:line` evidence for each.                                     |
| `/spec.specify`            | A business-analyst and UX team writes the feature specification: stories, acceptance criteria, edge cases.                                                                                           |
| `/spec.tech`               | The architect team investigates the change from four angles; the lead writes the technical overview.                                                                                                 |
| `/spec.align`              | The BA lead and the architect lead each take positions blind, then negotiate once; the alignment record keeps every dissent and who decided it.                                                     |
| `/spec.challenge`          | Three fresh agents attack the task plan before the build: can each task be built as written, what breaks on the worst day, what nobody asked for. You decide each finding.                          |
| `/spec.implement`          | From an aligned change to a PR: task plan, developers in their own worktrees, a verifier per developer branch, gates at a recorded commit, simplify and security review, acceptance check. Stops at the PR unless you asked to ship. Needs the `security-audit` companion plugin. |
| `/spec.verify`             | One fresh agent grades every acceptance criterion and edge case at HEAD: covered by a passing test, by code only, or a gap. A gap blocks the PR until fixed or accepted by name.                      |
| `/spec.archive`            | Archives merged changes, epics or phases; for blocked work it lists what blocks it. Agents read archived work only when you ask.                                                                     |
| `implementation-from-spec` (auto) | Before implementation starts, the scoped spec documents are read in full.                                                                                                                      |
| Session-start reminder     | In a repository with commits and no phases yet, one line suggests `/spec.from-code`. `spec.fromCodeReminder: false` turns it off.                                                                   |

### ak-startup

Business decisions for a startup, kept in `docs/business/` and `docs/decisions/`. Facts come from
`.agent-kit/product.md` and the business record.

| Command             | What it does                                                                                                                                         |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/startup.board`    | Six advisory seats (CEO, CFO, CMO, COO, CTO, SEO) give independent positions; the facilitator writes a decision record with kill criteria and a review date. It never acts. |
| `/startup.validate` | Tests one idea one question at a time, each answer marked evidence or assumption; ends with GO, NEEDS EVIDENCE or NO-GO.                               |
| `/startup.research` | Market, competitor, investor or vendor research; every finding labelled and sourced.                                                                |
| `/startup.record`   | Keeps each business fact in one place in `docs/business/record/company.md`; files raw material; counts customer interview evidence.                   |
| `/startup.numbers`  | Runway, unit economics and bottom-up market size, computed by a script, not estimated by the model.                                                  |
| `/startup.doc`      | Writes a one-pager, problem brief, product strategy, value proposition or press-release test from a template, or grades an existing one.              |
| `/startup.brand`    | A resumable positioning and voice interview; rejects lines a rival could use unchanged. Writes a brandbook.                                           |
| `/startup.launch`   | A launch plan with one success metric, side-effect checks, a stop threshold and a 90-day retention check. Copy drafts only on request, never sent.     |
| `/startup.checkin`  | Lists decision, idea and launch reviews that are due, the last assignment, and sets one dated assignment.                                            |

## Requirements

agent-kit runs on Linux, macOS and Windows. `/kit-doctor` checks every line below and names the fix.

| Tool                         | Needed for                                    | Notes                                                                                                   |
| ---------------------------- | --------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| Claude Code CLI 2.1.139+     | everything (hooks run `node` directly)        |                                                                                                         |
| Node.js 24+                  | every hook and kit command                    | Linux: your distro or NodeSource; macOS: `brew install node@24`; Windows: `winget install OpenJS.NodeJS.LTS` |
| git                          | every hook and kit command                    | Windows: Git for Windows                                                                                |
| bash 4.4+                    | your `qualityGates` commands, Claude Code's Bash tool | macOS: `brew install bash` and keep Homebrew first on PATH (Apple's `/bin/bash` is 3.2). Windows: Git Bash, which Claude Code requires there |
| jq 1.6+                      | `ak-config` filters, the skills' jq commands  | Windows: `winget install jqlang.jq`                                                                     |
| gh or glab                   | `/commit-pr`, `/merge-pr`, `/sync`, `/release` | gh for GitHub, glab for GitLab                                                                          |
| Python 3                     | `/reflect`, `/context-audit`                  |                                                                                                         |
| ripgrep                      | `vet-external-agent-content` scans            |                                                                                                         |
| tmux                         | teammate seats in `ak-team`                   | Windows: WSL only                                                                                       |

On native Windows the kit cannot see which folder a program runs in, so session-start cleanup lists
landed worktrees instead of removing them and the forgotten-dev-server check is off. WSL has neither
limit.

## Configuration

`.agent-kit/config.json` is committed; `.agent-kit/config.local.json` (gitignored) is merged over it
per machine. An example:

```json
{
  "protectedBranches": ["main", "develop"],
  "branchStrategy": { "development": "develop", "production": "main" },
  "qualityGates": {
    "ci": [
      { "name": "lint", "run": "npm run lint", "parallel": true },
      { "name": "typecheck", "run": "npx tsc --noEmit", "parallel": true },
      { "name": "test", "run": "npm test" }
    ],
    "stop": [{ "name": "typecheck", "run": "npx tsc --noEmit" }],
    "postEdit": [
      { "name": "eslint", "filePattern": "*.ts|*.tsx", "run": "npx eslint \"$AK_FILE\"", "mode": "advise" }
    ]
  },
  "guardrails": {
    "protectedConfigs": ["eslint.config.*", "tsconfig.json"],
    "destructiveCommands": ["terraform destroy"],
    "devServers": { "commands": ["npm run dev"], "ports": [3000] }
  },
  "context": { "warnTokens": 600000, "stopTokens": 700000 }
}
```

| Key                              | What it sets                                                                                          |
| -------------------------------- | ----------------------------------------------------------------------------------------------------- |
| `protectedBranches`              | Branches that change only through a PR or MR; names or globs (`release/*`).                           |
| `branchStrategy`                 | The branch work starts from and PRs target (`development`), and the branch releases promote to (`production`). |
| `qualityGates.ci`                | The gates `/check-all` and `/commit-pr` run: the same commands as CI.                                  |
| `qualityGates.stop`              | Gates a turn that edited files must pass before it ends; the edited files arrive in `AK_EDITED_FILES`. |
| `qualityGates.postEdit`          | Quick per-file checks after each edit; the file arrives in `AK_FILE`.                                  |
| `guardrails.protectedConfigs`    | Globs of config files an edit asks about.                                                             |
| `guardrails.destructiveCommands` | Extra command prefixes that ask before running.                                                       |
| `guardrails.devServers`          | Dev-server commands the agent must not start, and the ports allowed to stay open.                      |
| `guardrails.productionDatabases` | `{ toolPattern, projectRefs }` entries whose MCP calls ask first.                                      |
| `context`                        | Token counts at which the agent saves state and then stops.                                           |
| `git.forge`, `git.forgeHost`     | `github` or `gitlab`, and the API host of a self-hosted GitLab.                                        |
| `teams.<workflow>`               | Per-project team overrides for `ak-team`, `ak-spec` and `ak-startup`.                                  |

The other keys (`worktrees`, `review`, `release`, `spec`, `companions`, `contextBudgets`, `iUseOrca`,
`reflect`) are described in the README of the plugin that reads them.

## More

- [docs/setup.md](docs/setup.md): full machine and project setup, GitLab accounts, updates.
- `plugins/<plugin>/README.md`: every hook, skill, script, config key and switch of one plugin.
- [CONTRIBUTING.md](CONTRIBUTING.md): how to propose changes.
- [LICENSE](LICENSE): MIT.
