# Hooks and bins in TypeScript (Node.js 24+)

The kit's hooks, and the `bin/` scripts as they are ported, are TypeScript run by Node's own type stripping: no
build step, no bundler, nothing compiled is committed. Node 24+ is required on every machine (`ak-doctor`:
`Node.js >= 24`).

## Layout (per plugin)

| Path | What |
|---|---|
| `src/package.json` | `{"type": "module"}`: every `.ts` under `src/` is an ES module (for Node and for `tsc`) |
| `src/lib.ts` | Shared library, which replaced the bash `hooks/_lib.sh` (config with `config.local.json` merged, branch globs, secret shapes, `normpath`/`fsPath` (Git Bash `/c/x` form for matching, native `C:/x` for `fs`), the shell-command readers, `git()` and other `spawnSync` calls with argument arrays (a Windows `.cmd`/`.bat`, npm's `claude.cmd`, through `cmd.exe` with quoted arguments: `cmdShim()`; never `shell: true`), `gitBash()` (the bash a command string or a non-node bin runs in: `AK_BASH`, else Git Bash on Windows, never the WSL launcher), processes per OS (`procSource()`: `/proc` and `ss` on Linux, `lsof` and `ps` on macOS, `netstat` and PowerShell on Windows, where no other process's cwd, environment or start time can be read), `deny`/`ask`/`context` output, the dispatcher; unit tests in `tests/ts/`, gate `ts-unit`). Identical in every plugin: edit `scripts/lib.canonical.ts`, then copy it over every `plugins/*/src/lib.ts` (gate `lib-identical`) |
| `src/hooks/main.ts` | The plugin's check table: `{ "<check>": { events: [...], run } }`, in hooks.json order |
| `src/hooks/<check>.ts` | One check, ported from `hooks/<check>.sh`; line 1 a `//` comment, lines 2–4 the `.sh` header (event, matcher, decisions, `writes:`, switch) as `//` lines (gate `hook-headers`; the runner reads `writes:`) |
| `hooks/main.mjs` | Launcher, identical everywhere (`scripts/hooks-main.canonical.mjs`): on a Node older than 24 prints one stderr line and exits 1 (so it imports `node:module` whole, never a named export an old Node lacks); else turns Node's compile cache on, then `import()`s `../src/hooks/main.ts` |
| `src/bin/<name>.ts` | A ported bin; `src/bin/_<helper>.ts` holds the plugin's bin helpers (they replaced `_git-common.sh`, `_kit-common.sh`, `_spec-common.sh`; the bash `_compact.sh` lives on as `scripts/_compact.sh` for `scripts/ci-local.sh`) |
| `skills/<skill>/scripts/<name>.mts` | A skill's script, run as `node "${CLAUDE_PLUGIN_ROOT}/skills/<skill>/scripts/<name>.mts"` from its SKILL.md: `.mts` is an ES module without a `package.json` (Node and `tsc` both read it so), and imports `../../../src/lib.ts`. Typechecked with `src/` |
| `bin/<name>` | Launcher, identical for every ported bin (`scripts/bin-launcher.canonical`, mode 755): runs `../src/bin/<its own name>.ts`. Same name as the bash script it replaces, so skills and tests call it unchanged, through PATH or a symlink. The one exception is ak-discipline's `bin/ak-doctor`: an sh preflight that reports a missing or old `node` (which no node launcher can), then runs `src/bin/ak-doctor.ts` |

Imports between `.ts` files name the `.ts` extension (`import { deny } from "../lib.ts"`); only erasable
TypeScript (no `enum`, `namespace` or parameter properties: `erasableSyntaxOnly`). Node does not strip types under
a `node_modules` path; the plugin cache (`~/.claude/plugins/cache/...`) is not one. The compile cache goes to
`$CLAUDE_PLUGIN_DATA/node-compile-cache` when Claude Code sets it, else the OS temp dir; it makes a warm start
about as fast as plain JavaScript.

## Running

`hooks.json` registers a TypeScript hook in exec form, with no `shell` field:

```json
{ "type": "command", "command": "node", "args": ["${CLAUDE_PLUGIN_ROOT}/hooks/main.mjs", "<event>", "<check>"], "timeout": 10 }
```

Exec form (`args` present) spawns `node` straight from PATH with no shell on any OS, so Windows needs neither Git
Bash nor PowerShell for it, and Claude Code substitutes `${CLAUDE_PLUGIN_ROOT}` into each `args` element as a plain
string (no quoting, a space in the path is safe); `node.exe` is a real executable, which exec form requires on
Windows. Claude Code also exports `CLAUDE_PLUGIN_ROOT`, `CLAUDE_PLUGIN_DATA` and `CLAUDE_PROJECT_DIR` to the hook in
both forms. A shell-form command would run under `sh -c`, Git Bash on Windows, or PowerShell where Git Bash is
missing. Source: Claude Code hooks reference, "Exec form and shell form" and the command hook fields
(https://code.claude.com/docs/en/hooks; `claude plugin validate --strict` accepts it on the CI-pinned 2.1.332).

`runHooks()` reads stdin
once, runs the named checks (none named: every check of the plugin registered for `<event>`) in-process, and
prints their result: one check's output byte for byte; several combined as Claude Code combines separate hooks
(exit 2 wins, then `permissionDecision` deny > ask > allow with the winning reasons joined, `decision: "block"`,
`additionalContext` and `systemMessage` joined). A check that throws fails open (a stderr line, exit 0); a guard
that must fail closed catches and denies itself.

Setup: `npm ci` at the kit root (TypeScript and `@types/node`, dev only). `npm run typecheck` (gate `ts-typecheck`).

## Port a hook

1. Mark it ported: change its `hooks.json` entry from `"command": "${CLAUDE_PLUGIN_ROOT}/hooks/<check>.sh"` to
   `"command": "node", "args": ["${CLAUDE_PLUGIN_ROOT}/hooks/main.mjs", "<event>", "<check>"]` and drop `"shell"`
   (one per registration; keep matcher, timeout, statusMessage). That registration is the runner's per-hook switch: `scripts/test-hooks.sh` then runs
   the hook's fixtures against `hooks/main.mjs`, an unported hook still runs as its `.sh`.
2. RED: add the check to `src/hooks/main.ts` as a stub (or not at all) and run
   `scripts/test-hooks.sh tests/hooks/<plugin>/<check>`: its deny/ask/context fixtures fail.
3. GREEN: write `src/hooks/<check>.ts` from the `.sh`, line by line. Values read with `jq -r` into `$(...)` go through
   `text()` (null/false empty, trailing newlines cut); config through `akConfig()` + `at()`; output through
   `deny()`/`ask()`/`context()` (pretty JSON as `jq` prints it) or `compact()` for a `jq -c` hook; a literal `printf`
   JSON stays a literal string. Every fixture passes unchanged: never edit a fixture to make a port pass (a fixture
   that is wrong goes to the controller).
4. Delete `hooks/<check>.sh`. The fixtures keep naming `plugins/<p>/hooks/<check>.sh`: that is the hook's name, the
   runner maps it to `src/hooks/<check>.ts`. Update the `reference.yaml` row key (`<p>/<check>.ts`), the plugin
   README and SPEC rows, and the plugin's CHANGELOG under `## Unreleased`.
5. Gates: `scripts/ci-local.sh` (also `hook-mutate`: each `deny(`/`ask(` call of `src/hooks/*.ts` is replaced by a
   no-op, one at a time, and a fixture must turn red).

## Port a bin

The bin's existing suite under `tests/<x>/` (`tests/README.md` names it) is the spec: keep the CLI, env vars,
stdout/stderr lines and exit codes identical. Write `src/bin/<name>.ts` (header comment as the bash file had),
copy `scripts/bin-launcher.canonical` over `bin/<name>` (keep mode 755), run the suite. Port the plugin's
`_*.sh` helper once into `src/bin/_<helper>.ts`; shared needs (config, branch globs, git) come from `src/lib.ts`.
A bin whose interface is jq (`ak-config <jq-filter>`) still runs jq for that filter. `ak-quality`'s `ak-config` is
the worked example. A bin a `hooks.json` runs (ak-git's `ak-cleanup-worktrees`) registers in exec form on its
launcher (`"command": "node", "args": ["${CLAUDE_PLUGIN_ROOT}/bin/<name>", ...]`), is run by the runner through
`node`, and its header is read from `src/bin/<name>.ts`. A test or fixture that starts a bin as `bash <bin>` breaks
once the bin is a launcher: it calls the bin itself.

## Fixtures

- `scripts/test-hooks.sh` (Linux CI, every mode): `--ported` runs only the ported hooks' fixtures; coverage, entry
  checks, `--mutate`, `--red-on-base` and `--windows-jq` cover ported hooks too (`tests/README.md`).
- `node scripts/run-hook-fixtures.mjs [case.json | dir ...]` (gate `hook-fixtures-node`: the CI `gates` job on
  Linux, the `platforms` job on macOS and Windows): the ported hooks' fixtures with the same decision rules and sweeps, without
  bash's coverage, entry, TMPDIR-writes, mutate and red-on-base checks. Setup lines run in bash (Git Bash on
  Windows; `AK_BASH` overrides).
