# Resolver tests

`scripts/test-resolver.ts` runs `plugins/ak-team/bin/ak-resolve-team` against every case folder here
(spec §5.6). `node scripts/ci-local.ts resolver` runs it as a CI gate.

## Case folder

One case per folder: `tests/resolver/<case>/`. Folders starting with `_` are shared data, not cases.

| File                | Required | Meaning                                                                                    |
| ------------------- | -------- | ------------------------------------------------------------------------------------------ |
| `team.json`         | no       | Replaces the kit default team (`_kit/teams/spec-specify/team.json`, the spec §5.2 team)    |
| `kit-team`          | no       | One line: a real kit team file, from the repo root; the case resolves its workflow with it |
| `config.json`       | no       | Written to `<project>/.agent-kit/config.json`; omitted = the no-project-config case        |
| `config.local.json` | no       | Written to `<project>/.agent-kit/config.local.json`                                        |
| `mcp.json`          | no       | Written to `<project>/.mcp.json`                                                           |
| `project/`          | no       | Copied over the project root (project role or instruction files)                           |
| `kit/`              | no       | Copied over the kit copy (extra team-folder role files)                                    |
| `home/`             | no       | Copied over `$HOME` (`.claude.json`, `.codex/config.toml`)                                 |
| `args`              | no       | Extra resolver arguments, one per line (`--set`, `--via-workflow`, `--worktree`)           |
| `env`               | no       | Extra environment for the resolver, one `NAME=value` per line (`CLAUDE_CONFIG_DIR`)        |
| `orca`              | no       | Fake Orca: line 1 `up` or `down`, further lines = registered repo paths; omitted = `down`  |
| `expected.json`     | one of   | Exact resolved JSON on stdout; exit 0                                                      |
| `errors.txt`        | the      | Exact list of `error: ` lines on stderr (prefix stripped); exit 1 and empty stdout         |
| `stderr.txt`        | three    | Each non-empty line must appear in stderr (summary line, warnings)                         |

Placeholders in every file except the JSON configs: `{{KIT}}`, `{{PROJECT}}`, `{{HOME}}`,
`{{ORCA}}` (the fake Orca script path), `{{AKTEAM}}` (the real `plugins/ak-team`, the last role
fallback) and `{{ROOT}}` (the repository root).

## Runner semantics

- Each case gets a fresh temp dir holding a copy of `_kit/`, an empty project and an empty home.
- The resolver runs under `env -i` with only `PATH`, `HOME`, `ORCA_CLI_COMMAND` (pointing to
  `_bin/fake-orca.ts`), the fake Orca's mode and repo list and the case's `env` lines, as
  `ak-resolve-team spec-specify --project <project> --team <kit team.json> <args>` (with `kit-team`: that
  file's workflow and path).
- A case with none of `expected.json`, `errors.txt` or `stderr.txt` fails. The run fails when any case
  fails or no case ran.
- After the cases, the run resolves a project whose config has a `teams.<workflow>` key for every
  `plugins/*/teams/*/team.json`; any "names no kit workflow" warning fails it (add the id to `WORKFLOWS` in
  the resolver). Then, where the kit spec is present (skipped with a notice elsewhere), the top-level
  keys of its §4.1 must equal `--print-config-keys` (the list `ak-doctor` checks against too).
