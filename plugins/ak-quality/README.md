# ak-quality

Project quality gates for Claude Code: a CI-parity `check-all` skill, an end-of-turn gate that
ends a turn that edited files only once the project's stop gates passed on them (run in the background), and a `context-audit` of what sessions
load and spend.

Install (user scope only): `claude plugin install ak-quality@agent-kit`.

## What it adds

| Asset                          | Kind               | What it does                                                                                  |
| ------------------------------ | ------------------ | --------------------------------------------------------------------------------------------- |
| `check-all`                    | skill              | Calls `ak-check-all` with its arguments (`/check-all --changed`) and relays its report. Report only, no fixes. |
| `bin/ak-check-all`             | executable         | Runs every `qualityGates.ci` gate in order (consecutive `"parallel": true` gates side by side); a docs/data/image-only change skips them all (CI on the PR stays the full run). `--stop` runs the `qualityGates.stop` gates and the format check instead (the agent starts it in the background) and keeps a stamp for the current files (below); `--stamp` prints its path. `--changed-files [--base <ref>] [--checklists]` prints that change set, or the `review.pathChecklists` entries it touches, instead. `--changed [--base <ref> \| --files <file>]` runs only the `ci` gates the change set (or the listed files: repository paths, an absolute path inside the checkout read as one) touches: a gate with `paths` when a changed file matches one of its globs, a gate without `paths` on any change; same output, no stamp. |
| `bin/ak-config`                | executable         | `ak-config <jq-filter>`: the filter over the merged `.agent-kit/config.json`, found walking up from the current folder; nothing when absent. |
| `fixing-found-bugs`            | skill              | A defect noticed during other work is fixed in the current scope, never parked.               |
| `code-review-semantic`         | skill (model-only) | Semantic review rules; change set and per-path checklists from `ak-check-all --changed-files`. |
| `context-audit`                | skill              | Runs `ak-context-audit`, saves the report, turns top savings into proposals.                  |
| `bin/ak-context-audit`         | executable         | Read-only transcript audit: boot context by category with headroom, MCP servers, skills, spend, agents, skill and lower-model candidates. |
| `src/hooks/record-edits.ts`        | PostToolUse hook   | Records each Edit/Write path for the Stop gate (a subagent's apart until it stops).           |
| `src/hooks/post-edit-gate.ts`  | PostToolUse hook   | Runs matching `qualityGates.postEdit` entries on each edited file; blocks or advises per mode. |
| `src/hooks/stop-quality-gate.ts` | Stop, SubagentStop, SessionStart (seeds the since-last-stop stamp) | Ends a turn that edited files only with a passing `ak-check-all --stop` stamp for the current files; runs no gate itself; flags stray ports. |

## Config keys read (`.agent-kit/config.json`, `config.local.json` merged over it)

- `qualityGates.ci` — `[{name, run, parallel?, paths?}]` (`paths`: globs in the `skippedFiles` syntax, read only by `ak-check-all --changed`), run by `ak-check-all` from the config directory, in order. Consecutive gates marked `"parallel": true` form a group that runs `AK_PARALLEL_JOBS` at a time (default half the CPUs, `1` = serial); each one's output is buffered and printed whole in config order. An unmarked gate runs alone, after everything before it, so leave gates that share state (the same build folder, a database, ports) unmarked; when only files matching `qualityGates.skippedFiles` changed, the gates are skipped (CI on the PR stays the full run).
- `qualityGates.skippedFiles` — string array of globs (for example `"*.md"`, `"*.png"`, `"docs/**"`): if a change set contains only files matching these patterns, the full checks are skipped. Absent → the script's built-in list (`*.md`, `*.txt`, `*.pdf`, `*.png`, `*.svg` and the other documentation, data and image types); `[]` never skips. Matching is case-insensitive and `.gitignore`-style: `*` and `?` stay inside one folder, `**` crosses folders, `[...]` is a class, `\` escapes the next character (`app/\[locale\]/**`); a glob without `/` matches the file name at any depth, one with `/` the path from the repository root, a trailing `/` everything under it. A glob bash cannot compile (`[z-a]`) runs every gate, with a notice.
- `qualityGates.stop` — `[{name, run, parallel?}]`, the gates a turn that edited files must pass before it ends
  (see "Stop gates" below). `ak-check-all --stop` runs them from the checkout root, `"parallel": true` as for `ci`;
  each `run` gets the change set's existing files (vs the development branch plus the working tree, unique,
  one per line) in `AK_EDITED_FILES` and in the file named by `AK_EDITED_FILES_FILE`; gates may prefer the
  file. A list over 100000 bytes is too large for the environment: a gate that reads `AK_EDITED_FILES` fails, naming the
  cause and the list file; one that reads only `AK_EDITED_FILES_FILE` still runs.
- `qualityGates.formatCheck` — a command run with the stop gates (as the gate `formatCheck`); the same paths are appended as arguments.
- `qualityGates.postEdit` — ordered `[{name, filePattern, run, mode}]`, checked after every Edit/Write, inside the
  hook (60 s hook timeout, no time limit of its own), so keep them quick per-file checks; `ak-doctor` warns about an
  entry whose `run` never names `AK_FILE` (it checks more than the edited file):
  - `filePattern` is a bash glob matched against the edited file's absolute path (`*.sh`, `*/api/*.ts`),
    or several globs separated by `|` (`*.ts|*.tsx`): the first matching glob selects the entry,
    empty segments are ignored. A relative pattern like `src/*.ts` never matches; write `*/src/*.ts`.
  - `run` executes via `bash -c` from the config directory, with the edited path in `AK_FILE`.
  - `mode`: `block` (failure blocks the edit with the output as the reason), `advise` (default;
    failure adds the output to Claude's context), `fix` (an auto-fixer: failure and output ignored),
    `note` (output always added to the context). An unknown `mode` value silently acts as `advise`.
  - Every matching entry runs and failures accumulate into one block reason or context (a
    first-failure-stops dispatch, like the consumer hook this replaced, hid the later ones).
  - Output is cut to 20 lines per entry (`… (truncated)`) and mirrored to stderr.
- `guardrails.devServers.ports` — allowed listener ports; when set, any other listener whose cwd is inside the main checkout or this session's own worktree blocks the turn when this session started it (`CLAUDE_CODE_SESSION_ID` in its environment); anyone else's listener (the user's server, another session's) never blocks and is named once per session, never with a kill (other worktrees are exempt).
- `guardrails.devServers.allowedProcessPatterns` — command-line substrings; a listener whose command contains one is exempt.
- `worktrees.root` — worktree directory (default `.claude/worktrees`), exempt from the listener check.
- `review.pathChecklists` — `{ "<glob>": "<checklist path>" }` for `code-review-semantic`; globs have the `skippedFiles` syntax, checklist paths are relative to the config directory. `ak-check-all --changed-files --checklists` prints the entries a change set touches.
- `contextBudgets` — optional per-project targets that `context-audit` compares the report with.

Common `filePattern` values (the `run` column is an example; use the project's own tools):

| Stack          | `filePattern`              | Example `run`                         |
| -------------- | -------------------------- | ------------------------------------- |
| TS / TSX-React | `*.ts\|*.tsx`              | `npx eslint "$AK_FILE"`               |
| Vue            | `*.vue`                    | `npx eslint "$AK_FILE"`               |
| Svelte         | `*.svelte`                 | `npx prettier --check "$AK_FILE"`     |
| Python         | `*.py`                     | `ruff check "$AK_FILE"`               |
| Go             | `*.go`                     | `test -z "$(gofmt -l "$AK_FILE")"`    |
| Shell          | `*.sh\|*.bash`             | `shellcheck "$AK_FILE"`               |
| JSON / YAML    | `*.json\|*.yaml\|*.yml`    | `npx prettier --check "$AK_FILE"`     |
| CSS            | `*.css\|*.scss`            | `npx stylelint "$AK_FILE"`            |

A missing key means that part does nothing. No config at all: every asset is a no-op.

## Stop gates

Slow gates never run inside a hook, where the hook timeout would cut off a long suite. Instead:

1. A turn that edited files (the Edit/Write record plus files changed outside it, such as sed or scripts,
   since the last stop in the session's own checkout; a worktree session leaves the primary checkout's to its
   own sessions) ends only with a passing stamp for the current files of each edited checkout that has
   `qualityGates.stop` or `.formatCheck`. Turns without edits skip this.
2. With no stamp the Stop hook blocks and prints the exact command, which the agent starts with the Bash tool's
   `run_in_background: true`: `cd <checkout> && <plugin>/bin/ak-check-all --stop` (no time limit; a background
   shell keeps running after a subagent's last message; not `&` or `nohup`: a run stops when its caller exits). A running stamp blocks with "wait for ak-check-all"; a
   failing one names the failed gates and the log. A passing one lets the turn end. Another checkout (not the
   session's own) whose files changed in the last 2 minutes, such as a worktree a background agent still builds
   in, does not block: it is named "busy, checked when its work settles" and checked at a later stop.
   Another worktree that is locked (Claude Code locks an isolated agent's worktree while the agent lives;
   `git worktree list` shows `locked`) is its agent's to gate: its edits, handed over or recorded, never block the
   lead; it is named "its agent holds the worktree" and checked at the first stop after the lock goes or its agent
   finished (a lock whose `(pid N` is gone is stale). The lock names the lead's process, so it outlives its agent:
   once Claude Code marks the agent finished (`"finished": true` in the session's
   `subagents/agent-<id>.meta.json`), the lead gates the worktree.
   The session's own checkout waits the same way when its files change outside this session: a file changed
   since the last stop that the session neither edited (Edit/Write/NotebookEdit in its transcript) nor wrote
   during one of its own Bash calls (the file's time inside the call's transcript timestamps) means another
   agent or an editor works there. The stop reports it once per turn ("files in this checkout are changing
   outside this session … agents must use their own worktree (rule)") and ends; the checkout's paths are kept
   and gated at a later stop, once the changes stop. Without a transcript, or one whose last 2000 lines do not
   reach back to the last stop, every change counts as the session's own and blocks as above.
3. The hook blocks at most twice per file state and result kind (no stamp, running, failing), then lets the turn
   end with the findings as a `systemMessage` that names the kind: "gates still failing after 2 blocks for these
   files" (the `fixing-found-bugs` rule applies), or "gates still running" / "no stop-gate result" after 2 blocks,
   whose paths are kept, so the failing result a run ends with still gets its own two blocks. A fix changes the
   files, so the next stop starts a new count.
   Its other findings (stray listeners, the excuse backstop) still block once per turn.

Stamps live in the primary checkout's `.agent-kit/state/checks/` (the folder holds a `.gitignore` of `*`, so it
never changes the state it describes): `<hash>.json` (`{result: "pass"|"fail", failed: [names], log}`),
`<hash>.log` (the run's output), `<hash>.files` (the list) and, while a run goes, `<hash>.lock` (`<pid> <start time>`, the start time as `ps -o lstart` prints it). The
lead, its agents in other worktrees and the hook share it; a stamp outlives the agent that started the run, and
a stamp older than 24 hours is deleted at the next run.

- **File-state hash.** One `git hash-object` over: the `HEAD` tree id (the empty tree before the first commit),
  `git diff --binary` of every tracked path against it (staged and unstaged alike), each untracked, non-ignored
  file's name and blob hash, and the merged `qualityGates.stop`/`.formatCheck` config (so a `config.local.json`
  change counts). It writes no git object, index or file. Ignored files (build output, `node_modules`) do not count.
- **One run per file state.** The lock is written whole, then hard-linked into place (atomic; fails when it
  exists). A second caller waits for that pid, then reuses its stamp; a lock whose pid is dead, or names a
  process started at another time (the pid was reused after a killed run), is stale and is taken over, and the Stop
  hook reads it as no run. A file state that already has a stamp reuses it (delete the stamp to run again).
- **Process group.** The gates run in a process group of their own (job control). Stopping the run (TERM, INT,
  HUP), its caller exiting, or the end of the run kills the whole group (TERM, KILL 5 s later), so no test
  server or worker outlives it; a watchdog inside the group does the same when the run is killed outright
  (KILL). A stopped run writes no stamp.
- If files change during the run (an edit, or a gate writing files git does not ignore), the run says so: its
  stamp is for the state it started on, and the hook asks for a new run.

The hooks run only the config of the session's repository family: the checkout the session runs in
and its worktrees (same git common dir). An edited file in a cloned or foreign repository, even one
inside the session's folder, gets no `postEdit` or `stop` gates from that repository's config.

## context-audit

`ak-context-audit [--json] [--since YYYY-MM-DD]`, run from the project root or any of its worktrees.

- **Input:** Python 3, standard library only. It reads the project's transcripts under
  `$CLAUDE_CONFIG_DIR/projects` (default `~/.claude/projects`). That covers the primary folder, the
  worktree folders, and each session's `subagents/` files.
- **Output:** stdout only. It writes nothing else.

Report sections:

- **Session-start context.** The boot median and mean. Tokens, `% window` and estimated USD per
  category, loaded versus deferred, with headroom before autocompact. Instructions by file. Hook
  output per session.
- **MCP servers.** Per server: boot tokens now, tokens if all its tools load, calls, and a flag.
- **Skills.** The largest skill-listing entries with uses and a flag, plus a tail line.
- **Spend** (API-equivalent USD, not the subscription bill).
  - Grouped by session, day, ISO week, month and model.
  - `cost-state` is the authority. A session without one is a transcript-priced lower bound.
- **Agents.** Subagents and teammates (found by `teamName`), with tokens and USD each, and a
  per-lead rollup. These figures are shares and lower bounds. They are already inside the session
  totals.
- **Skill candidates.** Repeated prompts, and skill invocations with their re-invocation counts.
- **Lower-model candidates** (heuristic). Each one is proposed to the user, never applied.
- **Compaction.** Auto compactions by model and month, with the median and max tokens before each
  one, and the `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE` setting translated into tokens.
- **Plugin usage.** For each plugin: boot tokens, sessions that loaded it, skill uses, MCP calls,
  agent spawns and hook runs, with a flag for unused ones. Signals it cannot measure are named.
- **Top savings.** A ranked shortlist.

Safety rails:

- It prints the version it was validated against and the parse coverage, and warns below 95%.
- It warns about records older than 2.1.307, whose subagent usage is a placeholder.
- It never crashes on a bad line.
- A missing transcript folder gets a clear message and exit code 1.

Rules and per-project budgets (`contextBudgets` in `.agent-kit/config.json`):
[`skills/context-audit/rules.md`](skills/context-audit/rules.md). The skill runs the script, then
three `opus` review subagents (project skills, kit plugins, third-party plugins), and merges both
into one proposal list.

## Switches

- `HOOK_STOP_QUALITY_GATE=off` — disables `record-edits.ts` and the Stop gate.
- `HOOK_POST_EDIT_GATE=off` — disables `post-edit-gate.ts`.
- `HOOK_STOP_QUALITY_GATE_STRICT=on` (opt-in) — excuse backstop for the `fixing-found-bugs` skill:
  the Stop gate blocks once when the final message sets a found defect aside ("pre-existing", "out
  of scope", "product decision", "third-party", "known issue", "noted but", …) outside code, backticks and double quotes and
  with no commit sha (7-40 hex characters with a letter a-f; a digits-only CI run or issue id is not one) or `Found, needs your call` / `Found, out of reach` on that line. A line followed by a numbered question with a
  recommended option ("4. Fix it now? Recommended: yes"), a bold `What …:` / `How …:` explanation bullet,
  `third-party` with no set-aside word (cannot, won't, upstream, not ours, …) and a negated or descriptive use
  ("no known issues", "nothing here is out of scope", "the pre-existing test still passes", "kept the pre-existing
  behaviour"; not "no known issues besides …", "kept the pre-existing bug", "the pre-existing tests still fail") pass. It also runs
  when a subagent stops (`SubagentStop`, the only check there: the gates stay on the session's Stop).

Set them in `.claude/settings.json` `env` or your shell profile; an inline prefix on a command never
reaches the hook. To set one once for every project, use the plugin options instead:
`/plugin configure ak-quality@agent-kit` (or `claude plugin configure`), options `hook_stop_quality_gate`,
`hook_post_edit_gate` (false = the switch's `off`) and `hook_stop_quality_gate_strict` (true = `on`).
A `HOOK_*` value in a settings `env` block wins over the option.

The stop-gate findings block at most twice per file state and result kind (above); the other Stop findings block at most
once per turn: if they still fail after the retry, the hook reports them on stderr and lets the turn end.
