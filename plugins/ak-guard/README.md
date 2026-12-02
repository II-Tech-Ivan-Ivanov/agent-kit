# ak-guard

Install: `claude plugin install ak-guard@agent-kit` (default on in the agent-kit marketplace).

PreToolUse guard hooks for Claude Code sessions, plus one PostToolUse notice. Every hook fails open (no `node` → pass) but `block-sensitive-files` and `block-commit-on-main`, which block while `node` cannot start or is older than 24, and deny when their check throws; each reads the
project profile `.agent-kit/config.json` (merged with `config.local.json`) found by walking up from the
session's working directory. A missing config key means that rule does nothing.

| Hook                              | Matcher      | Decision | Config keys read                                                   | Switch                                |
| --------------------------------- | ------------ | -------- | ------------------------------------------------------------------ | ------------------------------------- |
| `block-sensitive-files.ts`        | `Edit\|Write\|NotebookEdit`, `mcp__.*`, strict: `Read\|Grep\|ReadMcpResourceTool`, `Bash` | deny     | none — writes to `.env*` (not a template: `.env.example`, `.sample`, `.template`, `.dist`, also `.env.local.example`; file names in any letter case, as macOS and Windows file systems match them) and under `~/.claude/plugins/` (also `$CLAUDE_CONFIG_DIR/plugins/`; any regular file directly in it, Claude Code's plugin registry, passes; its `cache` and `marketplaces` folders, every other existing folder there and anything below a folder stay denied; a new empty folder passes); strict: reads of secret files | `HOOK_SENSITIVE_FILES_STRICT=on` |
| `block-commit-on-main.ts`         | `Bash` (every call; also behind `env`/`nice`/`timeout`/… and in `sh -c`) | deny | `protectedBranches` (names or globs: `release/*`), `branchStrategy.development`/`.production`; all absent → the whole hook passes | none                                  |
| `careful-destructive-commands.ts` | `Bash`       | ask, deny | `guardrails.devServers.commands` (deny), `.ports` (named in the reason); `guardrails.destructiveCommands` (ask) | `HOOK_CAREFUL=off`, `HOOK_DEV_SERVERS=off`, `HOOK_CAREFUL_STRICT=on` |
| `config-protection.ts`            | `Edit\|Write\|NotebookEdit`, strict: `Bash` | ask      | `guardrails.protectedConfigs` (globs; no `/` → basename, with `/` → path below the project root); strict: built-in guard files | `HOOK_CONFIG_PROTECTION=off`, `HOOK_CONFIG_PROTECTION_STRICT=on` |
| `confirm-prod-database.ts`        | `mcp__.*`    | ask      | `guardrails.productionDatabases[]` `{ toolPattern, projectRefs }`  | none                                  |
| `post-bash-secret-notice.ts`      | PostToolUse `Bash` | context only | none                                                     | `HOOK_SECRET_NOTICE=off`              |

Every ask or deny reason ends with the check that gave it and what turns it off: `(ak-guard: careful-destructive-commands; HOOK_CAREFUL=off to disable)`, or `no off switch` (`block-commit-on-main`, `confirm-prod-database` and the `block-sensitive-files` write deny).

Details:

- **Protected branches change only through a PR/MR**, in every mode. Protected: the `protectedBranches` names and
  globs plus `branchStrategy.development` and `.production`. Denied: `git commit` on one; a `git push` whose
  destination is one (`<src>:<b>`, `+<src>:<b>`, `refs/heads/<b>`, the name `<b>`, `HEAD` while on it, `--delete <b>`
  or `:<b>`, a bare `git push` whose `@{push}` target or current branch is one, `--all`/`--branches`/`--mirror` or a
  `*` refspec while a local branch is one); and on one, `git merge`, `pull`, `rebase` (also `rebase <upstream> <b>`),
  `cherry-pick`, `revert` and `am`. Passed: `merge --ff-only`, `pull --ff-only`, a `git merge origin/<same branch>`
  that fast-forwards (ak-git-sync's catch-up), `--abort`/`--quit`, `cherry-pick`/`revert -n`, `git fetch`, and the
  forge merges (`gh pr merge`, `glab mr merge`, `ak-forge pr merge`), which go through the PR/MR. The message for
  `push`, `merge`, `pull`, `rebase`, `cherry-pick`, `revert` and `am`: "Protected branch <b> changes only through a
  PR/MR: work on a branch in your own worktree (/commit-pr moves work there)." A `git commit` gets its own: "Blocked
  git commit on protected branch '<b>' (<dir>). Work must happen on a feature branch. Work parked on '<b>' ships with
  /commit-pr; otherwise create one: `git checkout -b feat/your-feature`." A denied `pull` or `merge` adds: "To catch up with the remote, `git pull --ff-only` passes." Commands a script runs (ak-git-sync's own `git merge --ff-only`) are not seen.
  Every git command in the command is checked in its own target: its `git -C <dir>`
  options, else the `cd <dir>` before it (after `&&` or `;`; one inside `( … )` ends with the subshell), else the
  session directory. Earlier `NAME=value` assignments are expanded, `NAME=value cd <dir>` still counts, and `~`,
  `$HOME`, Windows paths and quoted paths with spaces resolve. Git options before `commit` (`-c k=v`, `--no-pager`)
  do not hide it, nor does a leading `if`, `while`, `until` or `!`. A `git checkout`/`git switch` earlier in the
  command moves the commits after it in that target: `-b`/`-B`/`-c`/`-C`/`--orphan <name>` to that branch, a
  protected branch name to it; a path or another name leaves the branch as it is. `--git-dir`, `--work-tree`,
  `GIT_DIR=` or `GIT_WORK_TREE=` make the target unresolved, which is
  denied, and so does a `cd` to `$(…)`, `pushd`/`popd`, or a `cd` after `||` or `|`. A `git commit` on a
  detached HEAD or outside a repository is denied once any branch is protected; the other git commands pass there
  (there is no branch for them to change). A command word with an expansion left (`$GIT commit`)
  counts as git, and a command nested deeper than the guard reads (below) denies once any branch is protected.
- **Sensitive files.** The write deny (on by default) also covers NotebookEdit, MCP tools that write
  (a write verb such as `write`, `edit`, `move` in the tool name, or `content`/`edits` in the
  arguments; paths from `path`, `paths`, `file_path`, `filePath`, `file`, `filename`,
  `notebook_path`, `source`, `destination`, and `file://` URIs in `uri`, `uris`, `url`, `resource`)
  and the file a symlink points at (resolved in Node). Other MCP tools
  and `ReadMcpResourceTool` count as reads (strict only).
- **Destructive commands.** The asks need no config: recursive `rm` (any flag order, `--recursive`,
  `\rm`, `/bin/rm`), `git push --force` (also `-f` in a flag cluster, a `+<ref>` refspec and `--mirror`)
  unless every branch it writes is a literal branch outside the protected ones (`protectedBranches` and
  `branchStrategy`; none set: `main`, `master`, `develop` and the remote's default branch): `git push --force origin
  HEAD:<your-branch>`, or a bare force push from your own branch, passes anywhere; `--mirror`, `--all`/`--branches`,
  `--tags`, a tag, a `*` refspec, a destination with an expansion left or a detached HEAD asks,
  `reset --hard` (wherever `--hard` stands), `checkout .`/`restore .` (also `./`, `:/`, `*`, after options or `--`;
  not `restore --staged` alone), `checkout -f`/`--force` and `switch --discard-changes`/`-f` (they drop uncommitted
  changes), `clean -f`, `filter-branch`, `filter-repo`, `reflog expire`, `gc --prune=now`, `update-ref -d`,
  `stash clear`, `DROP TABLE`/`DATABASE`/`SCHEMA`, `TRUNCATE`. A line whose every recursive `rm` names only relative build-artifact
  paths (`node_modules`, `dist`, `build`, `.next`, `target`, `coverage`, `__pycache__`, …) at or below the session
  dir passes, also before another command (`rm -rf node_modules && npm ci`). Every guard reads the command once, as bash splits it
  (quotes, `\` escapes, `$'…'`, comments, continuations, `$(…)`, `$((…))`, heredoc tags as whole words; space and tab
  are the blanks; CRLF line ends read as LF). Heredoc bodies are data unless fed to a shell (a command on the
  heredoc's line, one it pipes into or one around it names a shell, `eval`, `at`/`batch` or `source /dev/stdin`, quoted
  or not, or has a command word with an expansion left: `bash <<EOF`, `"bash" <<EOF`, `$SHELL <<EOF`,
  `env X=1 bash -eu <<EOF`, `cat <<EOF | sudo sh`; a body that never closes is read). The code a command hands a
  shell (`sh`/`bash`/`zsh` `-c` payloads, `cmd /c`, `powershell -Command`, `pwsh -c`, `eval`, a here-string or
  heredoc fed to one) is read the same way, 3 levels deep; deeper nesting, or `$(…)` more than 8 deep, asks. Quoted
  text with blanks (a commit message) is one word, never a command, except SQL client (`psql`, `mysql`, `mariadb`,
  `sqlite3`, `sqlcmd`, `duckdb`, `clickhouse-client`) arguments. Git options before the subcommand
  (`git -C <dir> reset --hard`, `--git-dir <dir>`) do not hide it, nor does a quoted or escaped word with no space
  (`git reset "--hard"`, `$'.'`, `\.`). Each `guardrails.destructiveCommands` entry is a
  command prefix (word boundaries, like `devServers.commands`) that asks wherever it appears, e.g.
  `["terraform destroy", "./scripts/reset-db.sh"]`; absent, nothing extra asks.
- **Stopping a process.** One rule: a `kill` passes only when every target is a literal PID whose process carries
  this session's `CLAUDE_CODE_SESSION_ID` in its environment, a `%job` or `$!`; a process group (`-N`, also `-$!`),
  `0` and `-1` (every process) ask. `pkill`/`killall` pass only when the pattern is literal (a signal is the only option read; `pkill`
  also takes `-f`, `-x`, `-i`) and every `pgrep` match is this session's; `fuser -k` only when every process
  `fuser` names is. Anything else asks: a `$VAR` (but one a plain `VAR=value` earlier on the line sets:
  `P=x; pkill -f "$P"`), `$(…)`, an empty pattern, another option, `xargs` or `parallel` (the targets come from
  another command). The wrappers read: `sudo`, `env`, `timeout`, `nohup`, `nice`, `find -exec`. `kill -0`/`-l` pass;
  redirections (`2>/dev/null`) are no targets; a quoted pattern goes to `pgrep` as bash passes it (`'sleep 3$'`: a
  `$` in single quotes is an anchor). macOS hides some processes' environment (`/bin/sleep`): the nearest parent
  whose environment shows decides, and an orphan (parent 1) asks.
- **The agent's own scope.** In a linked worktree (never the primary checkout) whose branch is not in
  `protectedBranches` (names or globs) or `branchStrategy` (none set: `main`, `master`, `develop`), recursive `rm` of paths inside it and
  `reset --hard`, `checkout .`/`restore .`, `checkout -f`, `switch --discard-changes`, `clean -f` and `filter-branch`
  of the current branch pass
  without asking; so does recursive `rm` in a temp dir (made by `mktemp` in the same command, under
  Claude Code's `/tmp/claude-<uid>` or `$CLAUDE_CODE_TMPDIR/claude-<uid>`, or in a per-user `$TMPDIR`).
  The worktree is the one holding the session cwd, or the one a leading `cd <dir> &&` enters. Paths
  follow `NAME=value`, `NAME=$(mktemp ...)` and each plain `cd <dir>` on the line; a temp dir inside the
  session's own project does not count. Still asked there: shared git state (a force push the rule above does not pass, `reflog
  expire`, `gc --prune=now`, `update-ref -d`, `filter-repo`, `filter-branch` with rev-list arguments, `stash clear`:
  every worktree shares one stash list),
  `git -C` or a `cd` out of the worktree, a work tree moved by `--work-tree`, `GIT_DIR` or `GIT_WORK_TREE`, a cd the guard cannot follow (after `||` or `|`, `cd -`, an
  unknown dir, or after a test such as `test -d $T && cd $T;` once that `&&`-chain ends), the worktree or temp root itself, globs at its top, unresolved or empty variables, `..` or
  symlinks leading out, a symlink made on the line (`ln`), `rm` through `xargs`/`find -exec`/`sudo`,
  and a shell `-c` or `eval` payload that runs `rm` or `git`. Secrets, the plugin cache and guard
  config keep their rules everywhere.
- **Strict mode (opt-in, `HOOK_<NAME>_STRICT=on`).** New asks and denies ship off and become the
  default in a later release, announced in its CHANGELOG:
  - `block-sensitive-files.ts` denies reading secret files: `.env*` (not a template such as `.env.example`), `*.pem`,
    `*.key`, SSH private keys (`id_rsa*`, `id_ed25519*`, … but not `*.pub`), `.netrc`, `.pgpass`,
    `.npmrc`, `.pypirc`, `.git-credentials`, `credentials.json`, `client_secret*.json`,
    `.aws/credentials`, `.kube/config`, `.docker/config.json`, and the directories `.aws`, `.kube`,
    `.docker`, `.ssh`, `.gnupg` (or a directory inside one, also through a symlink; a single file
    inside keeps the file rules, so `id_rsa.pub` passes). It checks the Read tool, Grep (`path`,
    and a `glob` whose brace alternative matches a secret name but no ordinary one: `.env*`,
    `*.{env,ts}`, `[.]env` deny; `*`, `*.json` pass), MCP tools that do not write,
    literal paths in Bash (`cat`, `head`, `source`, `grep`, `<`, …; the pattern or program of `grep`, `rg`,
    `awk`, `sed` and `jq` is no path) and symlink targets, and also
    denies Bash writes (`>`, `tee`, `sed -i`, `cp`/`mv` target) to `.env*` and the plugin cache.
  - `config-protection.ts` asks before an edit changes any `HOOK_*` entry, sets
    `"disableAllHooks": true` or sets an `@agent-kit` plugin to `false` in `enabledPlugins` in
    `.claude/settings.json` or `settings.local.json` (project, `~/.claude` or `$CLAUDE_CONFIG_DIR`), before an edit to `.agent-kit/config.json` or
    `config.local.json` removes or changes a `protectedBranches`, `guardrails` or `qualityGates` value
    (judged on the merged config), and before any Bash command writes one of those files, except into a
    temp dir as in the agent's own scope above (an agent's throwaway test project); a command that runs
    `ln` gets no temp pass and asks when an `ln` operand lies in the session's project or cannot be resolved
    (named "an unresolved path"); a redirection (`2>/dev/null`) is no operand, and `/dev/null` is no write. For
    `protectedConfigs` it also ignores letter case (`.ESLINTRC.json` is `.eslintrc.json` on macOS
    and Windows), counts a dangling symlink as an existing file, and asks before a Bash command
    (`>`, `tee`, `sed -i`, `cp`/`mv` target) writes an existing protected file.
  - `careful-destructive-commands.ts` asks before skipping git hooks: `--no-verify` (and the
    prefixes git accepts, like `--no-veri`), `git commit -n` and `git am -n` (also in a flag
    cluster like `-nm`) and `core.hooksPath` overrides; it also asks before commands that delete
    data or publish: `docker compose down -v`/`--volumes` (also `docker-compose`),
    `docker volume rm`/`prune`, `kubectl delete`, `npm`/`pnpm`/`yarn publish`. It denies a
    `git commit` (also `--amend`), `git merge`, `gh pr merge`/`create`/`edit` or `glab mr
    merge`/`accept`/`create`/`update` (also with `-R <repo>` before the subcommand) whose message has a
    line opening with `Co-authored-by:` (any case, human or AI) or `Generated with`: inline (`-m`,
    `--body`, `--subject`, `--message`, `--squash-message`, `--description`/`-d`, also after a literal
    `\n`), in a `--trailer` option (`--trailer Co-authored-by=…` too), in a heredoc, or in an existing file: `-F`/`--file`/`--body-file`/`--description-file`, a
    `< file` redirect, a `cat file` (piped in, or `$(cat file)`). It also denies `gh pr merge
    --squash`/`--merge` (`-s`/`-m`) without `--body`/`-b`/`--body-file`/`-F`: GitHub would write its
    default squash body, which can list the commits with `Co-authored-by` trailers; and `glab mr merge`
    without `--message`/`-m` (glab's `-m` is the message, `-d` `--remove-source-branch`; glab would
    write the MR title alone, without the `See merge request` line `ak-roadmap` reads), or with
    `--squash`/`-s` and no `--squash-message` (GitLab would write it from the project's template);
    `--help`/`-h` and `--squash=false` pass. shortcut: once a command holds one of those git, gh or
    glab calls, its whole text and every `cat`/`<` file in it count as the message. Not read: text the
    forge fills in itself (`gh pr create --fill`, `glab mr create --fill`/`--fill-commit-body`, which
    copy commit messages; the commits themselves pass this check when made).
- **Secret notice.** After a Bash command, `post-bash-secret-notice.ts` scans its stdout and stderr
  for the secret shapes `ak-doctor` knows (Anthropic, OpenAI, GitHub, AWS, Slack, Google, Supabase
  keys, JWTs, PEM private-key headers, bearer tokens, `token=`/`password=`-style assignments). On a
  hit it adds context: do not repeat, store or commit the value, tell the user to rotate it. It
  never blocks (the command already ran), never echoes the value and stores nothing. Lockfile
  integrity hashes (`sha512-…`, go.sum `h1:…`) are skipped.
- **Dev servers.** Each `commands` entry is a command prefix matched on word boundaries; the agent is
  told the user runs that server.
- **Production databases.** `toolPattern` is an extended regular expression on the tool name; the
  call targets production when any top-level string argument equals a listed ref. A single read-only
  SQL statement (`query` or `sql` argument) passes; SQL with dollar-quoting, `E''` strings or backslashes
  always asks (the string-literal check cannot read them).

Switches are set in the consuming project's `.claude/settings.json` `env` block; an inline
`HOOK_X=off <command>` prefix never reaches the hook. To set one once for every project, use the
plugin options: `/plugin configure ak-guard@agent-kit` (or `claude plugin configure`). Each switch has
a boolean option named after it in lower case (`hook_careful`, `hook_careful_strict`, …): true is
`on`, false is `off`. A `HOOK_*` value in a settings `env` block wins over the option.

## Unattended runs

A run nobody watches (a headless `claude -p`, a scheduled job) stalls on the first guard question. For such runs:

- Work in a linked worktree on a feature branch: there recursive `rm`, `reset --hard`, `checkout .` and `clean -f`
  pass without asking (the agent's own scope above), and protected branches change only through a PR.
- Keep the habits that never ask: stop only what the run started (`cmd & pid=$!; …; kill $pid` in the same call),
  scratch under `$TMPDIR` or `mktemp -d`, `ln` and `rm -r` in separate calls, config edits through the Edit tool.
- Set `AK_UNATTENDED=on` (the `env` block of the settings the run uses, or the shell that starts it): every ask
  denies instead, with the same reason plus "Unattended run (AK_UNATTENDED=on): nobody can answer this. Use the safer
  form this names, or stop and report." Unset or any other value, the asks stay asks.

## Threat model

The guards defend against **agent accidents** (a destructive command, a secret written, a gate
loosened to get green) and an agent **quietly switching off its own guard**. They do not defend
against a determined adversary (commands built at run time, interpreters, scripts the agent writes
and runs) or the human user, whose settings and switches are trusted. Trust boundaries: the agent's
tool calls are checked as literal payload text; the user's settings, `env` block and the project
config are trusted; the other hooks fail open, so those guards are only as present as Node.js.

The guards are a seatbelt for a well-meaning agent that makes mistakes, not a sandbox against a hostile one. A rule
is worth its code only if a well-meaning agent would plausibly type the command, or it removes a false ask on normal
work. What the guards cannot read as literal text asks (or denies, in the two fail-closed hooks) rather than being
resolved.

What the guards do not see: scripts run by path (`./deploy.sh`, `make clean`), shell aliases and functions defined
outside the command, interpreter code (`python -c`, `node -e`, a heredoc fed to `python`), the command strings of
wrappers other than the shells (`watch 'rm -rf x'`, `flock /tmp/l -c 'git push -f'`), git aliases (`git nuke`), heredocs
read through another fd (`exec 3<<EOF`), and commands built at run time (`$(printf …)`, a variable that holds a
command).

| Threat | Posture today | Residual risk |
| --- | --- | --- |
| Destructive command (recursive `rm`, force push, `DROP TABLE`/`DATABASE`/`SCHEMA`, stopping a process the session did not start) | `careful-destructive-commands.ts` asks (`kill`/`pkill`/`killall`/`fuser -k` pass only for processes carrying this session's `CLAUDE_CODE_SESSION_ID`); agent scope passes; every `guardrails.destructiveCommands` prefix asks; strict: data wipes and publish | Commands inside scripts, aliases or Makefile targets are not seen |
| Secret file written, or its contents read | Write deny everywhere; read deny and Bash writes strict only | Literal paths only; a secret a program prints still reaches the context, though `post-bash-secret-notice.ts` tells the model not to repeat or store it and to have it rotated |
| Agent loosens a lint/type/format config to pass a check | `protectedConfigs` asks on Edit/Write; strict: any letter case, dangling symlinks, Bash writes | Off without the key; ignore files only when listed (`/ak-init` suggests them); inline disable comments in source |
| Agent switches a guard off | Strict asks on `HOOK_*`, `disableAllHooks`, kit plugins off, loosened kit config | Off by default; a switch set outside these files (shell env, or a plugin option in `pluginConfigs`) is not seen |
| Commit, push, merge, pull or rebase on a protected branch | `block-commit-on-main.ts` denies (fails closed without node) | Changes made by other tools (`gh api`, a script, `git update-ref`, `git branch -f`); a push target set by `remote.<name>.push` config |
| Production database changed through MCP | `confirm-prod-database.ts` asks for listed refs | Unlisted servers and refs; SQL clients in Bash get only the `DROP TABLE`/`DATABASE`/`SCHEMA` and `TRUNCATE` ask |
| A hung post-edit gate (ak-quality) | Claude Code's 60 s hook timeout ends it; the Stop hook runs no gates (the agent runs `ak-check-all --stop` in the background) | A cut-off post-edit gate reports no named result |
| Gate commands from a cloned or foreign repo's config (ak-quality) | The ak-quality hooks run only the config of the session's repository family (same git common dir); a cloned checkout's gates never run | A worktree of the session's own repository runs its config as edited there |
| Guard missing (Node.js absent, plugin disabled) | Fails open by design; `ak-doctor` names missing tools | Silent until the doctor runs |

Known limits of the temp-dir and own-worktree passes (accidents only, no code for these): symlinks or
hard links made by tools other than `ln` (git, python, `link`, `cp --sym`, …), invisible bytes in
names, functions that reassign variables, code smuggled through `eval`, `bash -c` or a heredoc,
writers other than `>`, `tee`, `sed -i` and `cp`/`mv`/`install` (`sponge`, `sort -o`, `curl -o`, `dd`,
`truncate`), `CDPATH`, `hash -p`, `typeset` and array tricks, `find -L`, and a `cd` that fails or is
skipped because a command other than a test before it in its `&&`-chain failed (`mkdir x && cd x; …`:
the next command then runs in the old dir).

Revisit when: a new matcher or a new write-capable tool type (an MCP write tool, a new built-in), a
new config key or switch that loosens a guard, a strict rule becoming the default, or Claude Code changing the hook payload or decision semantics.
