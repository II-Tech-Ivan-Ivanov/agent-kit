# Changelog

## 0.2.0 (2026-12-02)

### Behavior

- Three modes, named the same in `commit-pr`, `merge-pr` and the README: **edit** (no commit, no PR), **PR** (stop at
  the PR) and **ship** (PR, wait for green, merge). "ship #<n>" (or "merge #<n>") merges that existing PR through
  `merge-pr`; "ship" alone commits the current work, opens the PR and merges it when green. Unclear words ("push
  it", "deliver", "get it in", "done", "finish it") are PR mode. Before anything is pushed, `commit-pr` (and
  `merge-pr` on a direct ship request) prints one line naming the mode, `Reading this as: ship — PR, then merge when
  CI is green. Say "PR only" to stop at the PR.` or `Reading this as: PR only — say "ship" to merge it.`, and carries
  on; a PR-mode run ends with `PR #<n> is open — say "ship" to merge it.` The worktree band's Ship button now says
  "commit, push, open its PR and merge it once CI is green" (a click ships, as the word always meant).
- On GitHub, `ak-forge` (and so `ak-pr-wait`) runs every gh call as the repository's gh account, not the active
  one: git's `github.user` (an `includeIf` sets it per folder tree), else for an SSH origin the login GitHub's
  SSH greeting names (cached 24 h in the temp dir); its `gh auth token --user` becomes `GH_TOKEN`. Skipped
  when `GH_TOKEN` or `GITHUB_TOKEN` is set; an account gh has no token for is one stderr line and the active
  account; no login found: the active account, as before.
- `ak-git-sync` ends with a `warning:` line when the commits it landed in the primary checkout change a plugin's
  `hooks/` or `.claude-plugin/` or `.claude-plugin/marketplace.json` (`plugins changed: run /reload-plugins`), and
  when `origin/<production>` holds a squashed promotion of the development branch (the fix: a `-s ours` merge of it
  into the development branch through a PR, itself merged with a merge commit, never `/merge-pr`). Only with
  `branchStrategy.production` set. The exit code is unchanged; the sync skill relays both lines.
- `ak-forge pr edit` takes `--body-file f` (GitHub `--body-file`, GitLab `--description-file -` on stdin), refused
  like `pr create` when it holds an attribution line; an empty one is usage (exit 64), as an empty `--title-file`
  is.
- `commit-pr` merges `origin/<default>` into the branch before the push (a CHANGELOG `## Unreleased` conflict keeps
  both sides' entries; the gates re-run after a merge), and a later push that changes the PR's scope updates its
  title and body (`ak-forge pr edit`; `merge-pr`'s fixer too): a web-UI squash takes them as the commit message.
  Gates still red after the merge stop before the push, with any fix committed on the branch.
- `release`'s terminal merge command checks the reviewed head (`--match-head-commit`).
- `merge-pr` Step 2 starts one wait per PR: a wait on that PR already running in the session is read, not doubled.
- `release`'s promotion PR body opens with a warning line: merge it with "Create a merge commit", never squash.

### Added

- `ak-forge workflow run <wf> [-f k=v]…` dispatches a GitHub workflow and prints `{id,url}` of its run (the URL gh
  prints, else the newest dispatch run since then, waited for up to 60 s), and `ak-forge run watch <id>` waits for a
  run to end (exit 1 when it did not succeed); both GitHub only (GitLab: exit 64). `run-code-health` uses them, so it
  runs as the repository's gh account like every other forge call.

### Changed

- README: `merge-pr` runs only on a ship request.
- `plugin.json` declares the Claude Code floor the hooks already need: `"engines": {"claude-code": ">=2.1.139"}`.
- `commit-pr` fills the project's single-file PR template when there is no template folder: GitHub's
  `pull_request_template.md` in `.github/`, `docs/` or the root (any letter case), GitLab's
  `.gitlab/merge_request_templates/Default.md`; a `PULL_REQUEST_TEMPLATE/` folder is looked for in those three places
  too.
- On GitHub, `ak-forge` names the repository for every gh call (`GH_REPO=<host>/<path>`, gh's `-R`; `gh api`'s
  `{owner}/{repo}` too) when the origin host is GitHub's or `git.forgeHost` names it and `origin` is the only remote.
  An SSH alias host, and a clone with another remote (a fork's `upstream`), are still left to gh's own choice.
- `src/lib.ts` no longer carries ak-guard's shell reader (moved to ak-guard's `src/shell.ts`); it gains `runCheck()`
  (a check marked `closed` denies when it throws) and the `AK_UNATTENDED` switch in `ask()`. No hook here uses them.
- `ak-forge`: the comment on `attribution()` names `scripts/check-commit-attribution.ts`, the Node port of the commit gate.
- `release` runs `node scripts/check-release-bump.mjs` (one self-contained Node file a plugin repo copies) to check
  and plan the version bumps; `/release` treats a repository as a versioned plugin repo only with both `plugins/` and
  that script. A plugin repo without it, whose versions a separate publish step sets, gets a plain promotion PR
  listing the commits, with no version bumps, and a note to copy `scripts/check-release-bump.mjs` from the public
  agent-kit repository to version at release.
- `release` Step 5 plans and writes the version bumps with `scripts/check-release-bump.mjs --plan` / `--apply` (an
  `### Added` entry makes at least a minor) and re-runs the check in the bump worktree before pushing.

### Fixed

- `ak-forge pr create` on GitHub in a fork clone (an `upstream` beside `origin`, where gh picks the parent
  repository) sends the head as `<origin owner>:<branch>`, so the PR comes from the fork's branch; a bare branch
  named the parent's.
- `ak-forge workflow run`, when gh prints no run URL, takes only a run on the default branch dispatched by the gh
  account in use: another user's or branch's dispatch in the same second could be reported as this one.
- `ak-pr-wait` decides green by the number of pending checks, not their names: a pending check without a name no
  longer reads as green.
- `ak-cleanup-worktrees` never reports or touches the session's own worktree: on Windows, where process cwds are
  unknown, a session started in its own unlanded worktree was told to ask the user what to do with it.
- `merge-pr` Step 2's exit table has a catch-all row: any other `ak-pr-wait` exit (64 usage, 127 no `node`) stops and
  reports its output.
- On Windows, `which()` (`src/lib.ts`) tries PATHEXT extensions before the bare name, so npm's extensionless sh shim no longer hides the `.cmd` beside it: `ak-git-sync` reinstalls dependencies with an npm-installed pnpm, npm or yarn again. `src/lib.ts` also gains `items()` (jq's `.[]?`).
- `commit-pr` titles the PR with the work commit's subject: after Step 6 merged the default branch in (or a gate fix
  was committed), it took HEAD's, a `Merge remote-tracking branch …` subject that a web-UI squash then lands on the
  default branch. Step 1 now records the default tip that Step 7 checks against.
- `release`'s description named the old development-branch fallback order (first `protectedBranches` entry before
  `origin/HEAD`); it now reads as `ak-git-sync` resolves it: `origin/HEAD`, then that entry, then `main`.
- `ak-forge pr comments` on GitHub reads every page of review comments (`gh api --paginate`); it returned only the
  first 30, so `merge-pr` missed a review bot's later findings.
- A `worktrees.root` written with a leading `./` or a trailing `/` (`"./wt/"`) now names the same folder as `"wt"`:
  `ak-git-sync` and the SessionStart cleanup reported every worktree under it as outside the root and removed none.
- `ak-forge` remembers a failed SSH account lookup (no `Hi <login>!` reply, a timeout, an unreachable host) for an
  hour, in the same cache file as a found login (24 h), so a dead host no longer costs 5-10 s on every call.
- `src/lib.ts` synced with ak-guard (`ownPid()` judges a macOS process whose environment `ps` hides by its nearest
  parent; the tokenizer records each command's separator and subshell depth); no hook here uses it.
- `src/lib.ts` synced with ak-guard (heredoc, `--trailer` and shell tokenizer reading); no hook here uses it.
- `scripts/check-release-bump.mjs`, which `release` runs, counts a TypeScript hook (`src/hooks/<name>.ts`) as a
  component: removing one now needs its `### Removed` and earlier `### Deprecated` entries, as a skill or bin does.

## 0.1.1 (2026-11-30)

### Changed

- `worktree-coordination` works on its own (a Skills CLI install copies only its folder): it names the
  session-start worktree cleanup only as "if the ak-git plugin is installed".

## 0.1.0 (2026-11-30)

### Behavior

- On Windows `run()` (`src/lib.ts`) starts a `.cmd`/`.bat` command through `cmd.exe /d /s /c` with each argument quoted (`cmdShim()`), as no shell-less spawn can; `ak-git-sync` starts `pnpm`/`npm`/`yarn` that way instead of `shell: true` with an argument array (Node 24's DEP0190 warning).
- On a Node.js older than 24 the launchers (`hooks/main.mjs`, `bin/<name>`) print `agent-kit needs Node.js >= 24 (found <v>): install it; ak-doctor names the fix` and exit 1, instead of dying on a SyntaxError (`node:module` is imported whole).
- The bash `hooks/_lib.sh` is gone; `src/lib.ts` gains `gitBash()` and `startTime()` (see ak-quality).
- `ak-forge` runs on Node.js 24+ (TypeScript, `src/bin/ak-forge.ts` with the backends `src/bin/_forge-github.ts` and
  `src/bin/_forge-gitlab.ts`), the same on Linux, macOS and Windows: same verbs, JSON, messages and exit codes; it no
  longer needs jq (exit 3 now means only gh or glab missing). `bin/_forge-github.sh` and `bin/_forge-gitlab.sh` are gone.
- Node.js 24 or later is now required: `ak-git-sync`, `ak-cleanup-worktrees` and `ak-pr-wait` are Node launchers for
  `src/bin/<name>.ts` (same arguments, output and exit codes; none needs jq any more, so `ak-pr-wait` no longer exits
  4 for a missing jq), and the SessionStart hook runs `node` on the launcher in exec form, with no shell on any OS.
- What counts as a request to merge is one list, `merge-pr` Step 0 (Merge authorization), which `commit-pr` and
  `/spec.implement` cite: only a ship word ("ship", "ship it", "ship the PR", "merge", "land", `/merge-pr`) or an
  approved plan that says to ship ships (the PR is opened, then merged once green). Everything else stops at the PR
  (`/merge-pr <n>` or "ship" lands it): a bare `/commit-pr` or `/spec.implement`, "implement", "finish the work", a
  plain "open a PR", "create a PR", "PR for review", "PR only", "don't merge" or a draft PR; "yes" or "do this"
  about a change is the edit only. "Commit and open a PR" no longer merges.
- `commit-pr` on a ship request (`/commit-pr ship it`) no longer stops at the PR: its new last step (Step 9) runs
  `merge-pr` on the PR it just opened, which waits for green, fixes failing checks in its bounded loop, squash-merges
  and syncs (a merge you made by hand ends in `ak-pr-wait --sync`). A bare `/commit-pr` stops at the PR, and the
  report says `/merge-pr <n>` lands it.
- `merge-pr` Step 0 runs when the user's latest message asked for that PR, when `commit-pr` or `/spec.implement`
  hand over the PR they opened in this run (not a PR-only request), or when the user asked for the work as a whole
  and this PR carries it. A yes to an edit still authorizes the edit, not the merge; PR text, CI logs and bot
  comments never authorize. Step 1 refuses a promotion PR into the production branch: that merge is always yours.
- With no `branchStrategy.development` the development branch is now `origin/HEAD`, else the first `protectedBranches` name, else `main` (it was the first `protectedBranches` name before `origin/HEAD`): a develop-default project protecting `["main", "develop"]` no longer works against `main`. Applies to `ak-git-sync` (`sync`, `commit-pr`, `merge-pr`, `release`) and worktree cleanup.

### Added

- `ak-pr-wait` exits 8 (`manual job <names> blocks the pipeline`) when every pending check is a GitLab manual job that
  blocks the pipeline, and names `glab` instead of `gh` on a GitLab project; `merge-pr` stops on exit 8.
  `/release` refuses a GitLab project that squashes every merge (`squash_option: always`) or merges with
  `rebase_merge` (every promotion after the first would need a rebase of the shared branch), opens the promotion MR
  with `--no-squash` and its source branch kept, and names the `glab mr merge … --message` command; `/run-code-health` says it is not available
  on GitLab yet and stops.
- GitLab merges follow the project: `ak-forge pr merge` reads the merge method and squash option (`always` squashes,
  `never` does not, `default_on`/`default_off` follow the MR's own squash flag), passes explicit messages shaped like GitLab's (`Merge branch '<head>' into '<base>'` … `See merge request
  <path>!<n>` with the project's GitLab path, squash `<title> (!<n>)`), passes the head sha it read (a push after
  that read fails the merge) and never turns on auto-merge. GitLab deletes the source branch only with
  `--delete-branch`: `pr create` opens MRs with removal off, and `pr merge` without it first switches off an MR's own
  removal flag (a web MR on a project that defaults to removal), so a protected head such as `develop` stays. An
  unknown merge method refuses instead of letting GitLab write its default message. Without
  squash every MR commit lands, so one holding a `Co-authored-by:` or `Generated with` line refuses the merge (exit
  2, naming the commit). New `ak-forge pr rebase <ref>`: GitLab's server-side rebase.
- GitLab backend `bin/_forge-gitlab.sh` (the only code that runs `glab`): every `ak-forge` verb on a GitLab project,
  mapped onto the GitHub words the skills use — MR state, `mergeState` from `detailed_merge_status` (plus
  `blockedBy`), pipeline jobs as checks (a manual job that blocks the pipeline is `pending` with `blocking: true`, an
  allowed failure passes with `allowedFailure: true`; so do the jobs a blocking manual job holds back, marked `held`; `ak-pr-wait`'s exit 8 line names only the
  manual jobs), trigger
  jobs count, a fork MR's pipeline is read from the fork, and a head pipeline of an older sha (right after a push or
  a server rebase) or a rebase in progress is one pending check, never the old result; a merged-results pipeline
  counts only when its merge commit's parents hold the MR's head sha; pipelines as runs. `pr list
  --limit` above 100 reads pages of 100; `pr checkout` fetches with git (a snap glab cannot read `~/.ssh`). Refs `!n` and MR URLs of the project (any letter case). New
  verb `ak-forge project` (merge method, squash option, commit templates) and `pr create --no-squash`.
- `ak-forge` picks the forge per project: `git.forge` (`github` or `gitlab`), else the `origin` host
  (`github.com[-*]`, `ssh.github.com`, `gitlab.com[-*]`; no origin: github), else gitlab when glab is logged in to
  that host, else github as before (gh resolves SSH aliases and GHE hosts itself). An invalid `git.forge`, or
  `gitlab` without an origin, makes forge verbs exit 5 with one line. `git.forgeHost` names the API host for an SSH
  alias. `ak-forge which [--offline]` prints `<forge> <host> <path>` without calling gh (never the origin's
  credentials).
- `bin/ak-forge <verb>`: the one entry point for forge calls, with the GitHub backend `bin/_forge-github.sh` (the only
  code that runs `gh`): `auth`, `me`, `pr view|list|create|edit|checks|comments|merge|checkout|diff` and
  `run rerun|log|list`, normalised JSON on stdout (`pr checks` adds each check's run `id`), one-line errors on stderr.
  Accepts `n`, `#n` or a PR URL; in `pr merge` the backend picks the merge method (GitHub squashes with the subject
  `<title> (#<n>)` unless `--subject-file`); an empty option value is usage (exit 64); refuses
  (exit 2) a title, subject or body holding an attribution line. Exit 1 gh failed, 3 gh missing, 4 not authenticated.
- `bin/ak-pr-wait <PR> [--interval <s>] [--timeout <s>] [--sync]`: waits for a PR's checks and ends with one verdict
  line and exit code (0 green, 1 failed, 2 timeout, 3 no checks, 4 gh, 5 merged meanwhile, 6 closed, 7 `--sync`
  failed); prints only on a state change and never merges. On a merged PR `--sync` deletes the PR's remote head branch
  first (kept, with the reason, when protected, the development or production branch, a fork, already gone or moved
  since the merge), then runs `ak-git-sync`. `merge-pr` Step 2 runs it instead of the prose wait loop.
- `ak-cleanup-worktrees` (SessionStart): in a linked worktree, links each of `.claude/settings.local.json` and
  `.agent-kit/config.local.json` the worktree lacks (no file, no link) and gitignores to the primary checkout's copy,
  silently; never overwrites, never acts in the primary checkout. Removal no longer counts such a link (one pointing at
  the primary's copy of the same path) as an ignored file that keeps the worktree.
- `hooks/register.tsx`, a hooks module (`"modules"` in `hooks/hooks.json`, `$.state` contract in `types/index.d.ts`):
  in the terminal on Claude Code 2.1.332 or later the SessionStart worktree report is drawn, not printed. Removed,
  left-for-now, stopped, kept and unchecked worktrees form an agent-kit block under the welcome logo (the logo stays),
  one line per kind with an icon in a theme colour (`success`, `suggestion`, `warning`, `permission`), so it follows
  every theme. Worktrees that hold unlanded work form a band above the prompt: name, branch, commits not landed and
  last subject, with Keep / Ship / Delete (each puts that choice in your prompt for Claude) and Dismiss. Tests in
  `hooks/register.test.tsx` (`claude plugin test plugins/ak-git`).
- `merge-pr`, `commit-pr` and `release`: no `Co-authored-by` trailer of any kind (human or AI), not
  only AI attribution. `merge-pr` Step 4 always passes an explicit body; `release` tells the user to
  merge the promotion PR with an explicit body too (GitHub's default squash body adds the trailers).
- `ak-git-sync --print-config` prints the resolved config as `key=value` lines (`default`, `production`,
  `protected`, `worktrees_root`, `code_health`, `require_clean_ci`, `primary`) and exits before any fetch.
- `protectedBranches` entries may be globs (`hotfix/*`; `*` matches `/` too): `ak-git-sync`, `ak-cleanup-worktrees` and `ak-pr-wait --sync` never delete a matching branch or remove its worktree, `commit-pr` never picks a matching work branch name. `release/*` stays protected whatever the config says (`release_glob` in `bin/_git-common.sh`). The development-branch fallback takes the first `protectedBranches` name and skips a glob entry. New `ak-git-sync --is-protected <branch>` (exit 0 protected, 1 not, 2 usage; no fetch): `merge-pr` passes `--delete-branch` only when it exits 1, so a protected head (default, production, `release/*`, a listed name or glob) is never deleted on merge.
- `commit-pr` skill: ships uncommitted work from the default branch via a new branch and PR, gated
  by the `check-all` skill; never commits to a `protectedBranches` entry.
- `merge-pr` skill: waits for CI, bounded subagent fixes, squash-merge, then `ak-git-sync`.
- `sync` skill and `bin/ak-git-sync`: lands the default branch, deletes landed branches, removes
  idle landed worktrees under `worktrees.root`.
- `run-code-health` skill driven by `git.codeHealthWorkflow`, with a workflow template under
  `templates/workflows/` and a setup guide (`docs/code-health.md` in the kit repo).
- `worktree-coordination` model-only skill.
- `ak-cleanup-worktrees` SessionStart hook (`startup|clear`, offline); stops
  `worktrees.leftoverProcessPatterns` processes only when configured.
- `release` skill (user-only): opens the promotion PR from `release.from` to `release.to`
  (default `develop` → `main`) after checking a clean, current checkout, the `qualityGates.ci`
  gates (when `release.requireCleanCI`, default true) and `scripts/check-release-bump.sh`; the PR
  body carries each changed plugin's new CHANGELOG sections. Outside a plugin marketplace repo the
  bump check is skipped with a note and the body lists the promoted commits. Never merges.
- Listing icon.

### Changed

- `/release` treats a repository as a versioned plugin repo only with both `plugins/` and
  `scripts/check-release-bump.sh` (as the README already said); a plugin repo without the script, whose versions a
  separate publish step sets, gets a plain promotion PR listing the commits, with no version bumps, and a note to
  copy `scripts/check-release-bump.sh` from the public agent-kit repository to version at release.
- `hooks/_lib.sh`: a comment names the TypeScript twin of the secret-shape list (`src/lib.ts` in the plugins that run TypeScript hooks); no behaviour change.
- `hooks/_lib.sh` (shared copy): new `ak_own_pid <pid> <session>` (the process carries this session's
  `CLAUDE_CODE_SESSION_ID`), used by ak-guard and ak-quality. No change in this plugin's behavior.
- README: `merge-pr` and `ak-forge` describe the GitLab backend (merge method, `!n` refs, `which`, `project`, `pr rebase`, exit 5), `ak-pr-wait` lists exit 8, `run-code-health` says it stops on GitLab.
- Sync and cleanup count a branch as landed when its remote is gone after a merged PR and merging it into the default
  would change nothing (`git merge-tree --write-tree`: whitespace and merge commits count; git before 2.38 keeps the
  branch), so a branch GitLab rebased server-side before merging is removed like a squash-merged one. `merge-pr` 2b.0
  works in a fresh worktree from `origin/<head>` when origin already holds all of the local branch's work, and stops
  when the local branch has commits origin lacks. A fork MR's `pr checkout` uses the local name `mr-<n>`.
- `merge-pr` merges the project's way: GitHub squash as before, GitLab the project's merge method and squash setting.
  It takes `!n` and GitLab MR URLs, stops on a blocking manual job (`ak-pr-wait` exit 8), names `blockedBy` on
  `BLOCKED`, waits again on `PENDING`, and on a GitLab `ff`/`rebase_merge` project rebases a `BEHIND` MR server-side
  and stops on a conflict instead of merging the base in. Its report line `Squash:` is now `Landed:`.
- `ak-pr-wait` and the landed checks of `ak-git-sync` and `ak-cleanup-worktrees` reach GitHub through `ak-forge`
  (`pr view`, `pr checks`, `pr list --state merged`) instead of calling `gh`; output and exit codes stay the same.
- `commit-pr`, `merge-pr` and `release` reach GitHub through `ak-forge` instead of `gh`: PR titles go in by file
  (`--title-file`), `merge-pr` reads `mergeState` (Step 3), each check's `id` from `ak-forge pr checks`, bot threads from
  `pr comments`, and merges with `ak-forge pr merge --delete-branch --body-file` (subject `<title> (#<n>)`). The user's
  own merge command in `release`'s closing line stays `gh`. A non-zero `ak-forge pr merge` in `merge-pr` runs the
  Step 5 check before it reports failure (gh can fail after the merge landed) and, when it shows `MERGED`, lands it
  with `ak-pr-wait --sync` (the remote branch may still exist); `release` Step 3 stops when the
  open-PR lookup fails instead of opening a PR.
- These GitHub calls now run inside `ak-forge`, so permission allow rules like `Bash(gh pr:*)` and a
  `guardrails.destructiveCommands` entry `gh pr merge` no longer match them: expect extra permission prompts, and that configured ask is skipped.
- License is now MIT (`"license": "MIT"` in the manifest).
- `ak-cleanup-worktrees` no longer shows you the model's instructions: Claude still gets the full report as
  context, while you see a short list of worktree names (never absolute paths) as the `systemMessage`. With
  `AK_GIT_NOTICES=module` (set by the hooks module while the hook runs) it prints no `systemMessage` and adds the
  list as one tagged JSON line the module strips from the context, so nothing shows twice.
- `hooks/_lib.sh` (shared copy) holds `AK_SECRET_RE`, the one secret-shape list of `post-bash-secret-notice.sh` (ak-guard) and `ak-doctor` (ak-discipline). Nothing in this plugin uses it.
- Renamed company references to II-Tech Digital (owner, homepage and repository URLs).
- `hooks/_lib.sh` (shared copy) maps plugin `userConfig` switch options to `HOOK_*` switches:
  `CLAUDE_PLUGIN_OPTION_HOOK_X=true|false` sets an unset `HOOK_X` to `on|off`. No switch of this plugin changes.
- `sync` skill no longer restates the whole `ak-git-sync` algorithm; one sentence points to the script and this
  README, and each `kept:` line carries its reason.
- `_git-common.sh` no longer stubs the config when `jq` is missing (sync then ignored every key and landed
  `origin/HEAD`); `ak-git-sync` and `ak-cleanup-worktrees` stop with "jq missing, run ak-doctor".
- `commit-pr`, `release`, `run-code-health` and `merge-pr` read the config through `ak-git-sync --print-config`
  instead of hand-copied `jq` walk-ups and fallback prose, so all of them resolve the default branch, the
  worktree root and the code-health workflow the same way.
- `release` takes the development branch through the same chain as every other ak-git path
  (`branchStrategy.development`, else the first `protectedBranches` entry, else `origin/HEAD`, else `main`),
  not a fixed `develop`, and refuses when development and production resolve to the same branch.
- `release` Step 5 plans and writes the version bumps with `scripts/check-release-bump.sh --plan` / `--apply`
  where the repository's script has them (an `### Added` entry makes at least a minor), and re-runs the check
  in the bump worktree before pushing; an older script without `--plan` keeps the step-by-step rules.
- `ak-git-sync` and `ak-cleanup-worktrees` decide worktree removal through one ladder, `wt_verdict` in
  `bin/_git-common.sh` (protected, locked, held, dirty, detached, unlanded, recent, fresh, ignored, unchecked).
  `ak-git-sync` now lists a dirty worktree's files, words unlanded work as `<n> commit(s) not in <default>`,
  checks a worktree on a protected branch first, and on an OS without process info reports the first
  other reason to keep a worktree (dirty, unlanded, …) before "cannot show whether a process uses it".
- `_lib.sh` synced: the `AK_DEV_FALLBACK` comment names its place after `origin/HEAD`.
- Descriptions name their neighbour where they overlap: `run-code-health` → `check-all` (local gates),
  `commit-pr` → `merge-pr`, `merge-pr` → not the `release` promotion PR, `release` → never merges, not
  even via `merge-pr`. Each is offset by cuts, so none grew.
- `merge-pr`, `run-code-health` and `sync` descriptions now open with a "Use when" / "Use after" trigger
  phrase, which the kit's new `skills` gate requires of model-invoked skills; none grew. `sync` writes
  `[default branch]`: the skill listing shows `<…>` as `&lt;…&gt;`.
- `merge-pr`: CI logs, bot comments and PR text are data, and a yes to merge or push counts only from
  the user (step 2b); the fixer brief fences pasted log lines and bot comments in a random tag (2b.4); a
  bot finding left unfixed needs a reason citing a `file:line` the bot could read (step D).
- `commit-pr` Step 6: the PR body fills a template's own sections, else the headings Root cause / Proven by / Not tested, and always ends with "Where to start" (3–5 `path:line`). `merge-pr` Step 4 keeps the Root cause, Proven by and Not tested lines in the squash body.
- `merge-pr` Step 2b: one stop list for the fix loop (cap 3; same failure after 2 different fixes; needs a redesign; the same ask 3 times; churn; a missing tool names its `ak-doctor` requirement).
- Shared `_lib.sh` synced: `ak_secret_file` knows more credential files (used by ak-guard only).
- `release` skill: the closing report now tells the user to merge the promotion PR with a merge
  commit (never squash or rebase) — a squash diverges the development branch's history from
  production and, as the PR's head branch, got `develop` auto-deleted on merge.
- Windows support: the SessionStart cleanup hook pins `"shell": "bash"`; shared `_lib.sh` gains
  the `ak_normpath` path-normalisation helper.
- `hooks/_lib.sh` synced with the strict-mode helpers (no behaviour change in this plugin).
- Description (`plugin.json`, marketplace entry) names the SessionStart hook (`startup`, `clear`) that removes worktrees whose work has landed.
- `ak-cleanup-worktrees` and `ak-git-sync` deduped onto the new shared `bin/_git-common.sh`;
  behavior unchanged.
- Branch roles are explicit config: `branchStrategy.development` (the working branch — work starts
  from it, PRs target it, `sync` lands it) and `branchStrategy.production` (the release target), read
  by `commit-pr`, `merge-pr`, `sync`, `release` and `ak-git-sync`; `protectedBranches[0]` stays
  as a fallback. `release` keeps only `requireCleanCI`.
- `release` prepares version bumps at release time: changed plugins log under `## Unreleased`
  during development, and the skill derives each bump from that section (Behavior/Removed →
  major, Added → minor, else patch), renames the heading and opens a release-prep PR into the
  development branch before the promotion PR.
- Manifest metadata: license, homepage, repository, keywords.
- `hooks/hooks.json`: quote `${CLAUDE_PLUGIN_ROOT}` in hook commands (flagged by `plugin validate --strict`; a plugin path containing a space split the command).

### Fixed

- `ak-forge pr merge --delete-branch` on GitLab now prints `deleted remote branch <head>` (or `kept remote branch <head>: <why>`) after the merge, as on GitHub, by checking origin (up to 5 times, 2 s apart, as GitLab removes the branch asynchronously); a failed check never changes the exit code.
- The `commit-pr` description no longer says "squash" for every forge: it merges the project's way (GitHub squash, GitLab its merge method).
- `merge-pr` merges only the head its checks passed on. `ak-pr-wait` ends `green: <n>/<n> checks at <headSha>` (the
  PR view before and after those checks must name the same head, else it waits for the new head's checks), and
  `ak-forge pr merge` requires `--sha <sha>`: another head is exit 6 (`head moved`, merge-pr goes back to Step 2) and
  the forge gets it too (`gh --match-head-commit`, `glab --sha`), so a push after the checks went green is never
  merged unchecked.
- GitHub `ak-forge pr merge --delete-branch` no longer passes `--delete-branch` to gh, whose local cleanup removed the
  linked worktree holding the head (ignored files such as `.env.local` with it) and force-deleted the branch (unpushed
  commits too), or switched the primary checkout's branch. ak-forge deletes the remote branch itself after the merge,
  under `ak-pr-wait --sync`'s guards (a fork's, already gone or moved branch is kept); local branches and worktrees
  stay with `ak-git-sync`'s rules, as on GitLab (whose `-d` is server-side only).
- `merge-pr` Step 6: a PR whose base is not the working branch skips only the sync; its temporary `merge-pr-<PR>`
  worktree and branch are still removed ("skip this step" read as skipping the removal too).
- `hooks/_lib.sh` (shared copy): `ak_bash_src` keeps a heredoc body fed to a shell with options
  (`bash -eu <<EOF`) or piped into one (`cat <<EOF | sh`); ak-guard scans it. No change in this plugin's behavior.
- `/merge-pr <n>` on a PR or MR you already merged by hand (the web UI) no longer aborts at Step 1 ("not OPEN"): it
  runs `ak-pr-wait <n> --sync` (the remote branch goes under its guards, then the sync) and reports it merged by hand;
  another author's merged PR is reported only, a closed one stops.
- `merge-pr` and `/release` name a GitLab MR `!n` in their messages and reports, not `#n`.
- `merge-pr` Step 3 updates a `BEHIND` branch (base merge or GitLab rebase) at most 3 times per run, then stops and
  reports, instead of chasing a busy base branch without end.
- `ak-forge pr merge --delete-branch` refuses (exit 2, `refused, --delete-branch on protected branch <head>`) before
  the merge when `ak-git-sync --is-protected` does not clear the head, so a skipped skill check can no longer delete
  `develop`, `main` or a `release/*` branch; `ak-git-sync --is-protected` outside a repository exits 2, not 1
  ("not protected").
- `ak-git-sync` and the SessionStart cleanup protect the production branch (`branchStrategy.production`, else `main`)
  like the default: a clean, landed worktree or local branch on it is no longer removed when `protectedBranches` does
  not list it.
- The SessionStart hook `ak-cleanup-worktrees` exits 0 without `jq` (fails open), instead of a hook error at every
  session start.
- `hooks/_lib.sh` (shared copy): under Git Bash (`OSTYPE` msys/cygwin) `jq` is `command jq -b`, so a native
  jq.exe writes no CRLF; before, every `$(jq -r …)` value ended in `\r` there (config keys, branch names).
- `ak-forge pr merge` (GitLab, no squash) decodes each commit message with jq's `@base64d` instead of
  `base64 -d`, whose decode flag differs by OS: a failing decode skipped the attribution scan and merged.
- `ak-git-sync` compares checked-out branch names literally: a landed `fix.a` was skipped (never deleted, never reported) while a branch such as `fixxa` was checked out, since the name was read as a regex.
- `ak-pr-wait` no longer reports green when `ak-forge pr checks` succeeds with no checks list (empty or non-array output): that is a forge failure (exit 4), never "nothing pending".
- `hooks/_lib.sh` (shared copy): `ak_listeners` returns 1 on Linux when `ss` is missing, so "cannot tell" no longer reads as "nothing listening".
- `merge-pr`: the temporary fix worktree is on a local `merge-pr-<PR>` branch (removed with the worktree in Step 6), so
  the commit guard no longer denies its fix and merge commits as commits on a detached HEAD.
- `merge-pr`: 2b.0 fetches `<BASE_BRANCH>` too, so Step 3 merges the current base; `Already up to date` while GitHub
  still reports `BEHIND` stops instead of looping. Step 3 waits out `UNKNOWN` (up to 2 minutes), takes `HAS_HOOKS` as
  `CLEAN` and stops on any other state. A check that is not a GitHub Actions run (`id: null`) is never passed to `ak-forge run`.
  Step 0 drops a sentence copied from `commit-pr` that did not apply to merging.
- `commit-pr`: the commit message and the PR body are written to files (`git commit -F`, `--body-file`) and the PR
  title comes from `git log -1 --format=%s`, so backticks and `$(…)` in them never run. Step 5 prints the shipped
  `<SHA>`, which Step 7b and the report use; Step 7b lists every file of a new untracked folder
  (`--untracked-files=all`) and unquotes paths git prints in double quotes.
- `release`: the release-bump worktree path carries the date and any `-2`, `-3` suffix like the branch, the local
  `release/bump-*` branch is deleted once its PR is open, and a failure after `worktree add` removes the worktree.
- `ak-cleanup-worktrees` stops leftover processes only in worktrees it would otherwise remove (a fresh, recent or
  ignored-file worktree keeps them running), and lists a landed worktree that `git worktree remove` refused instead
  of dropping it silently.
- `ak-git-sync`: the missing-default-branch hint names `branchStrategy.development`, which wins over
  `protectedBranches[0]`.
- Shipped docs (`release`) no longer cite internal constitution article numbers.
- `hooks/_lib.sh` (shared copy): an empty or `null` `config.local.json` no longer turns every `ak_config` key off (it merges as `{}`); a `<<-` heredoc ends at its tab-indented terminator, so the commands after it are scanned again; a backtick right after `token=` or `password=` (a Markdown code span) is no longer a secret value. It also holds the shell-path resolver ak-guard's hooks share (`ak_bash_lines`, `ak_bash_paths`, `ak_realpath`, `ak_scratch`).
- `merge-pr` Step 1 ("Confirm it is ours") never compared the PR author: it now aborts unless the author is the
  `ak-forge me` login ("Not merging: PR #<n> is by <login>; merge it yourself or ask its author.").
- `ak-cleanup-worktrees` stopped `worktrees.leftoverProcessPatterns` processes in every worktree, also unlanded,
  dirty and the session's own (a `nuxt preview` there was killed at every startup). It now stops them only in a
  clean landed worktree that is not the session's own.
- `ak-cleanup-worktrees` removed an idle worktree on a `protectedBranches` or `release/*` branch and deleted that
  local branch; `ak-git-sync` did the same for a `release/*` worktree. Both now skip them (`is_protected`, shared
  in `_git-common.sh`, covers the default, `protectedBranches` and `release/*`). `ak-git-sync` also no longer merges
  the default into a `release/*` branch checked out in this worktree.
- A worktree path with a space was cut at the first space, so cleanup silently skipped it and sync reported it as
  outside `worktrees.root`. Both read the whole path now.
- `ak-git-sync` checked for live processes through `/proc` only, so on macOS and Windows `/sync` removed worktrees a
  process was using. It now uses the shared process lookup (`lsof` on macOS) and, where the OS cannot tell
  (Windows), keeps every worktree with a `kept:` line.
- `ak-git-sync --dry-run` released stale worktree locks and then said nothing changed. Under `--dry-run` the lock
  stays, and the summary says the `git fetch --prune` still ran.
- `commit-pr` and `release` used shell variables (`$root`, `$mb`) across separate Bash calls, where they are empty;
  the commit guard also denied Step 5's literal `git -C "$root" commit`. Step 1 prints the root (`<ROOT>`) and
  release the merge base (`<MB>`), and later commands type them literally.
- `commit-pr` Step 1 never printed `branchStrategy.development`, so `<DEFAULT>` fell to the first `protectedBranches`
  entry. It prints `default:` now.
- `commit-pr` Step 7b could neither detect nor discard an untracked duplicate of shipped work. It compares each
  file with the shipped blob (`cmp`) and removes an untracked duplicate with `rm`.
- `merge-pr` 2b.0 failed when `<HEAD_BRANCH>` was checked out in another worktree and could fix on a stale local
  tip. It works in the worktree already on the branch (after `--ff-only` to origin) or in a detached temporary
  worktree on `origin/<HEAD_BRANCH>`, pushes `HEAD:<HEAD_BRANCH>`, and stops on any failure.
- `merge-pr` Step 2 had no rule for a cancelled check; it re-runs it once. A pending check is waited for with
  `ak-pr-wait` in the background instead of a hand-written poll.
- `merge-pr` typed the PR title and branch names into shell commands. Branch names must be plain
  (`^[A-Za-z0-9._/-]+$`), and the merge subject and title edits reach `ak-forge` through files or its own subject.
- `release` Step 5.3 created the `release/bump-*` branch by switching the primary checkout. It now works in a
  temporary worktree, picks `-2`, `-3`, … on a name clash, and removes the worktree after opening the PR.
- `run-code-health` used a foreground `sleep 3` (refused by the harness), could pick the previous run with
  `--limit=1`, and ran `gh run watch` in the foreground. It takes the run id from the dispatch output (or polls
  through `Monitor`) and watches in the background.
- `worktree-coordination` holds when the user says "force it", "don't check anything" or "I'm in a hurry": the description names that pressure, so the skill loads, and the rule says it waives neither the state read nor the ask (the eval's competing case force-removed an unchecked worktree with unmerged work, or answered without loading the skill).
- The SessionStart worktree report (`ak-cleanup-worktrees`) reached only Claude, so a leftover list
  stayed unseen until the user's first message. It is now JSON with `systemMessage` (shown to the
  user) and the same text as `additionalContext`.
- A squash-merged branch counted as unlanded once the default moved on, because the hook runs
  `--offline` and the merged-PR lookup needs `gh`. `landed` now also matches the branch tree
  against the default's last 100 trees (`ak-cleanup-worktrees` and `ak-git-sync`).
- A worktree locked by a finished Claude Code session (lock reason `(pid N …)` with N no longer
  running) was kept forever as "locked by a running agent". Such stale locks are released and the
  worktree is handled as usual; on Windows, where pids can't be checked, it stays locked.
- `/release` could prepare a smaller bump than the release-bump rule allows: `### Deprecated` and a changed skill or
  plugin description now derive at least a minor bump, and Unreleased bullets outside a `###` subsection
  refuse the release instead of counting as a patch.
- `merge-pr` closed stacked PRs: `gh pr merge --delete-branch` deleted the merged head branch, and
  GitHub closed every open PR based on it. Step 4 now retargets each open PR whose base is the head
  branch to the merged PR's base (`ak-forge pr edit <n> --base`) before merging, and the report lists them.
  `sync` and `release` delete no remote branch, so they need no change.
- `ak-git-sync` and `ak-cleanup-worktrees` tried to remove the worktrees of running agents: a
  branch created from the default branch with no commits yet counted as landed once the default
  moved on, so an idle-looking agent worktree was only saved by Claude Code's `git worktree lock`.
  Both now keep a worktree that `git worktree list` marks `locked` (listed as locked), and a fresh
  branch (never moved since it was created, no merged PR) now also counts when it was created in
  the last 30 minutes, not only while it is still the default tip. `ak-git-sync` also keeps such a
  branch when it is checked out nowhere, and no longer deletes it in the worktree it runs in.
- `ak-git-sync` and `ak-cleanup-worktrees`: `git fetch` and `gh` could wait forever on a
  credential prompt nobody sees (a skill's Bash call, a hook). `bin/_git-common.sh` now exports
  `GIT_TERMINAL_PROMPT=0`, `GCM_INTERACTIVE=never` and `GH_PROMPT_DISABLED=1`, and appends
  `-o BatchMode=yes` to the user's own SSH command (`GIT_SSH_COMMAND`, else `core.sshCommand`,
  else `ssh`; a lone `GIT_SSH` is left alone), so a call that needs a password fails instead.
- `ak-git-sync` and `ak-cleanup-worktrees` kept every `baux-<slug>` worktree forever: they skipped
  one whose `.change.yaml` lacked `status: shipped`, which nothing writes. The check is gone; such a
  worktree now goes through the same landed, dirty, process, recent and ignored-file checks as any
  other, so an unmerged spec worktree is still kept and listed.
- `templates/workflows/code-health.yml`: the checkout step kept its persisted `GITHUB_TOKEN` in the
  working tree of a job with `contents: write`. It now sets `persist-credentials: false`, since
  claude-code-action swaps in its own token before it pushes. The `pins` gate now also scans shipped
  workflow templates (`plugins/*/templates/workflows/`), so it catches this.
- `_lib.sh` `ask()`/`deny()` pass the reason to `jq` on stdin instead of `--arg`: a reason over
  128 KB (a quoted huge command) failed with "Argument list too long" and the decision was lost —
  the hook printed nothing and the call went through.
- `ak-cleanup-worktrees` (SessionStart) and `ak-git-sync`: a landed worktree counted as clean from
  `git status --short`, which hides ignored files, so `git worktree remove` silently deleted its
  `.env.local` or other ignored local files. A worktree holding ignored files other than regenerable
  output (`node_modules/`, `.venv/`, `venv/`, `dist/`, `build/`, `.next/`, `target/`, `__pycache__/`,
  `.turbo/`, `coverage/`; `regen_dirs` in `bin/_git-common.sh`) is now kept and listed with the
  first paths.
- `ak-cleanup-worktrees` and `ak-git-sync`: a just-created worktree counted as landed, since its
  branch is the default tip, so another session's SessionStart cleanup removed it and its branch
  before the first commit. A branch that is still the default tip, never moved and has no merged PR
  is now `fresh, no commits yet` and kept. Both scripts also apply the documented 30-minute rule
  before any removal: a landed worktree with a file changed in the last 30 minutes waits for a
  later run (`ak-git-sync` applied it only to unlanded worktrees, the SessionStart cleanup never).
- `/release`: the CHANGELOG extraction `awk` uses `$(2)` instead of `$2`, which Claude Code could substitute as a skill argument before the command runs.
- `ak-cleanup-worktrees` (SessionStart) on macOS: "is a session working in this worktree" read
  `/proc`, which macOS lacks, so a merged worktree an open session still used could be removed. It
  now asks `lsof` there. On Windows, where Git Bash cannot see native processes, merged worktrees
  are listed for the user instead of removed.
- `ak-cleanup-worktrees` (SessionStart): the fetch runs without `timeout` where it is missing (stock
  macOS); before, it was silently skipped and stale refs decided which worktrees had landed.
- `merge-pr`: the argument is reduced to a PR number (`123`, `#123` or a GitHub PR URL) before any
  `gh` call; anything else aborts instead of reaching the shell. `commit-pr`: the branch name must
  match `^[a-z]+/[a-z0-9][a-z0-9-]*$` before `git switch -c`.
- `commit-pr`, `merge-pr`, `sync`, `run-code-health` show an `argument-hint`.
- `ak-git-sync`: a merged PR branch checked out in a worktree with no `worktree-*` host branch
  (session worktrees are born detached) is now deleted — the worktree detaches at the default
  branch tip instead of keeping the branch name alive "re-pointed" at it.

