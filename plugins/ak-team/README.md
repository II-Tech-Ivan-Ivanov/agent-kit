# ak-team

Configurable agent teams: the team resolver, the architect team, and the skills that spawn a team from a resolved roster. Default off; depends on `ak-discipline`.

## Install

```bash
claude plugin install ak-team@agent-kit
```

User scope only; machine setup is in the kit's `docs/setup.md`. `/spec.tech` (ak-spec) uses the `spec-tech` team files and architect plumbing shipped here.

## Skills

| Skill                           | Invoked by                | What it does                                                                                              |
| ------------------------------- | ------------------------- | --------------------------------------------------------------------------------------------------------- |
| `agent-team-lead-workflow`      | model                     | The lead's order of work: dispatch from the roster, validate, a verifier (commits, scope, claims, the change's checks at one SHA), security/perf review by a new Opus subagent, the full check set once right before the PR, who ships |
| `spawn-team-with-command-model` | model                     | Every seat's model comes from `team.resolved.json` and is passed explicitly at every spawn                |
| `tech.audit`                    | user (`/tech.audit`)       | The resolved architect team audits the codebase, cross-reviews, and the lead writes a fix queue; a re-run marks each row of the newest earlier fix queue fixed (commit cited), open, won't-fix or resurfaced, with the counts at the top of `00-overview.md` |
| `team.decide`                   | user only (`/team.decide`) | Three fresh agents (team `team-decide`: `skeptic`, `pragmatist`, `critic`) each give a blind view on one decision that is expensive to undo; the lead writes `docs/decisions/<date>-decide-<slug>.md`: pick, runner-up and when it would win, strongest argument against, cheapest hedge, `Kill criteria:`, `Review on: <date> · open`, `Supersedes` when it replaces a decision, every dissent. You decide |
| `tech.investigate`              | user only (`/tech.investigate`) | Deprecated stub: tells the user to type `/spec.tech` (ak-spec); removed in the next major release |

## Team files

| Path                                   | What it is                                                                                     |
| -------------------------------------- | ---------------------------------------------------------------------------------------------- |
| `teams/roles/architect*.md`            | The architect role and its four flavor roles (infra, perf, quality, refactoring), each `extends: architect.md` |
| `teams/roles/{ceo,cfo,cmo,coo,cto,seo-specialist}.md` | Generic officer roles for ak-startup's board team; sources come from the seat instructions and `.agent-kit/product.md` |
| `teams/roles/{business-analyst,designer,product-owner}.md` | ak-spec's spec roles; `product-owner` is read by `/spec.roadmap` in the main session (no team) |
| `teams/roles/{backend,frontend,fullstack}-developer.md` | ak-spec's `spec-implement` developers, each `extends: developer.md` (worktree, frozen requirements, completion report) |
| `teams/roles/verifier.md`              | Proves work from the repository and gate output at one SHA, never from the builder's report; Branch checks for the lead workflow's step 3 (also on uncommitted work, `Branch: uncommitted`) and ak-spec's `verifier` seat; also the role of `spec-verify` |
| `teams/roles/_template.md`             | Skeleton for a new role file                                                                   |
| `teams/architect-team/base.md`         | Shared orchestration pattern for both skills; `architect-feature.md` is the research lead; `architect-findings.md` is every flavor seat's instructions (the findings-file shape: `path:line` Location and a verbatim Evidence line, checked by `ak-check-citations`) |
| `teams/spec-tech/team.json`     | Default team: four architects in one phase                                                     |
| `teams/spec-tech-feature/team.json` | Default team: `architect-feature` (lead) first, then the four architects                   |
| `teams/tech-audit/team.json`           | Default team: four architects in one phase                                                     |
| `teams/team-decide/team.json`, `view.md` | Default team: `skeptic`, `pragmatist`, `critic` (role `architect`, Opus, `fresh`, locked to `fresh` or `subagent`: no seat can message another); `view.md` is every seat's lens and reply shape |
| `references/blind-first-round.md`      | The blind first round of ak-spec's `/spec.align` (it lives here beside the team files): blind prompts, no relay, frozen `## Positions`, dissent recorded |
| `agents/advisor.md`                    | The agent of every Claude seat of `/team.decide` and `/startup.board` with `spawn` `subagent` or `fresh` (`subagent_type: "ak-team:advisor"`): tools Read, Grep, Glob, WebSearch, WebFetch only, so it writes and runs nothing; `omitClaudeMd: true`; `maxTurns: 30` |
| `agents/fresh-reviewer.md`             | The agent of every other `spawn: "fresh"` seat (`subagent_type: "ak-team:fresh-reviewer"`): tools Read, Grep, Glob, Write, Skill; `omitClaudeMd: true`, so no `CLAUDE.md`, memory or lead history; `maxTurns: 30` (tested on Claude Code 2.1.332), so a looping review stops and the lead resumes it once |
| `runtimes/claude.md`, `runtimes/codex.md` | How the lead spawns a Claude seat (per `spawn`: teammate, subagent or fresh), and the preamble of every Codex seat's brief; *Advisory seats* (`outputs: []`): reply-only, no output files |
| `workflows/investigation-gather-engine.js` | Workflow script for `/spec.tech`'s workflow mode; launched by path, roster in `args.team`      |

Every kit role lives here, whichever plugin's team uses it. Every role file starts by reading `.agent-kit/stack.md` and `.agent-kit/product.md` when present; product facts live there, not in the kit. Agents that load the project's `CLAUDE.md` already have both through its imports (ak-discipline `/ak-init` writes them); the runtime brief (`runtimes/claude.md` step 1) asks only the seats that skip `CLAUDE.md` (fresh and advisor seats, and Codex seats) to read them.

## Executables

`bin/ak-resolve-team` (on the PATH while the plugin is enabled):

```
ak-resolve-team <workflow> --project <repo root> [--team <team.json>] [--worktree <path>]
                [--via-workflow] [--set <seat>.<field>=<value> ...]
ak-resolve-team --print-config-keys
```

- Merges, lowest to highest: built-in seat defaults → the kit team's `defaults` → the kit seat → project `teams.<workflow>.defaults` → project seat → the same two from `config.local.json` → `--set`. Objects merge key by key; lists replace; `replace: true` drops the kit seats.
- Validates every rule and reports all errors at once: `error: <Rule>: <message>` lines, then `team <workflow>: N error(s); nothing to spawn`, exit 1, nothing on stdout.
- On success prints the resolved JSON on stdout, any `warning:` lines (partial config, Orca fallback, a file read from the old `.claude/teams/`, an unknown top-level config key, an unknown `teams.<workflow>` key, Bash next to Grep or Glob in `tools`) and the one-line summary on stderr, exit 0.
- Seat fields beyond the model: `spawn` (`teammate` default, `subagent`, `fresh`; Claude only), `effort` (Claude `low`…`max`, Codex `none`…`xhigh`), `tools`, `scope` (globs the seat may change); the kit team file may lock `spawn` with `spawnOptions` (`tech-audit` and `spec-align` lock every seat to `teammate`; `spec-implement` locks its code-writing seats to `subagent` or `teammate`; `team-decide` locks every seat to `fresh` or `subagent`). Team field `developers: { mode: auto|single|split, splitAbove: N }`.
- `--team` points at another kit team file (tests); `--worktree` is the pipeline worktree Orca must know (Codex seats); `--via-workflow` refuses Codex seats, since a Workflow script's `agent()` is Claude-only.

Resolved JSON: `workflow`, `teamFile`, `project`, `iUseOrca`, `developers`, `phases`, `assembly`, `disabled`, `warnings`, and `agents[]` with `agent`, `seat`, `role`, `roleFile`, `readFirst`, `instructionsFile`, `phase`, `lead`, `runtime`, `model`, `effort`, `spawn`, `tools`, `scope`, `authority`, `requires`, `fallbackFrom`, `shards`, `outputs` and `folded[]` (`seat`, `instructionsFile`, `phase`, `outputs`).

Lookup, first hit wins:

- role file: `<project>/.agent-kit/teams/<workflow>/roles/<role>.md`, `<project>/.agent-kit/teams/roles/<role>.md`, the old `<project>/.claude/teams/roles/<role>.md` (one more release, with a warning), `<dir of the team file>/roles/<role>.md`, `<dir of the team file>/../roles/<role>.md`, then ak-team's own `teams/roles/<role>.md`; no hit is an error naming every searched path;
- instruction file: `<project>/.agent-kit/teams/<workflow>/<instructions>`, the old `<project>/.claude/teams/<workflow>/` (one more release, with a warning), then relative to the team file's folder;
- `extends:` in a role file's frontmatter: `kit:<role>` (the kit's role), a path from the repo root, or a file in the same folder; the chain lands in `readFirst`, root first; a missing target or a loop is an error.
- every role, instruction and `readFirst` file must lie inside the repository, the team file's parent folder or ak-team's `teams/`; a role name (or `kit:<role>`) with `/` or `..` is an error.

`--team` defaults to ak-team's `teams/<workflow>/team.json`; ak-spec and ak-startup pass their own team files. Each skill names where it saves the roster (`<scratchpad>/team.resolved.json`, never the output folder).

`bin/ak-check-citations [--root <repo root>] [--list | --dups] <findings.md>...`: for each `### Finding` under `## Findings` (headings inside a code fence do not count; an unclosed fence fails), every `path:line` or `path:start-end` in its Location line (any characters but backtick, space, comma and colon, so `pages/[id].vue:5` counts; a `[`, `(` or `**` around a cite is dropped) exists under the root and lies inside the file, and its Evidence snippet (the first backtick span, or a double-backtick span for a line holding a backtick, whitespace-normalized) is found in a cited file. One `FAIL <file>:<line> <finding>: <reason>` line per broken citation, exit 1; a file without findings passes, but `### Finding` headings in a file with no `## Findings` section fail; exit 2 on a usage error. `--list` checks nothing and prints one tab-separated row per finding: file, heading line, title, Location, Severity, normalized Evidence, `{#…}` anchor (empty when none) (`/tech.audit` builds its fix queue from them). `--dups` checks nothing and prints `<fileA>\t<lineA>\t<fileB>\t<lineB>` for each pair of findings whose first cited path is the same and where one lower-cased Evidence contains the other (`/tech.audit`'s dedup candidates).

`bin/ak-evidence-status [--root <repo root>] <rows.tsv>`: `/tech.audit`'s follow-through. Per `<file>[,<file>…]\t<evidence>` row, `<files>\tpresent` when the whitespace-normalized evidence is in one of the files (all its whitespace, newlines included, squeezed, so evidence may span lines), else `<files>\tgone\t<sha> "<subject>"` (the newest `git log -S` hit, spacing ignored) or `<files>\tgone\tcommit not found`. The evidence is passed to git as an argument, never as shell text. Exit 2 on a usage error or an empty evidence.

`bin/ak-audit-dir --root <repo root> [<topic words>...]`: creates `/tech.audit`'s `docs/tech-audit/<DD_MM_YYYY>-<slug>/` (`-2`, `-3`… later the same day; slug `topic-<cksum>` for a topic with no a-z0-9, `general-audit` for no topic) and prints `{"dir", "prev", "legacy"}`: `prev` is the newest earlier `fix-queue.md` of the same slug (by the date in the folder name, then the suffix), under `docs/tech-audit/` or the old `docs/audit/` (`legacy: true`), or `null`.

## Config keys read

| Key / input                              | Read by            | Absent means                                                 |
| ---------------------------------------- | ------------------ | ------------------------------------------------------------ |
| `teams.<workflow>` (`.agent-kit/config.json`, `config.local.json`) | `ak-resolve-team` | Kit default team                       |
| `.agent-kit/teams/` role and instruction files | `ak-resolve-team` | Kit roles and instructions                           |
| `iUseOrca` (global; `teams.<workflow>.iUseOrca` wins, except that a top-level `false` in `config.local.json` vetoes Codex for every team) | `ak-resolve-team` | `false`: Codex seats are rejected          |
| `.mcp.json`, `${CLAUDE_CONFIG_DIR:-~}/.claude.json` `mcpServers` and `projects[<project>].mcpServers` | `ak-resolve-team` (`requires: mcp:<name>`, Claude seats; servers from plugins and claude.ai connectors are not seen, so declare the server in `.mcp.json`) | Capability missing |
| `${CODEX_HOME:-~/.codex}/config.toml` `[mcp_servers.<name>]` | `ak-resolve-team` (Codex seats) | Capability missing   |
| `$ORCA_CLI_COMMAND`                      | `ak-resolve-team`, Codex dispatch | `orca-ide` (never bare `orca`)                 |

An unknown top-level key is a resolver warning (other plugins own the other keys; `ak-doctor` lists it); an unknown key inside a `teams.<workflow>` object is an error; a `teams.<workflow>` naming no workflow warns.

## Switches

None. The plugin ships no hooks.
