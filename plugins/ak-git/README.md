# ak-git

Ship, merge and sync for Claude Code: work tested on the default branch moves to a PR, the PR lands
once CI is green, and landed branches and idle worktrees are cleaned up.

Install (user scope only): `claude plugin install ak-git@agent-kit`. Needs `ak-quality` (its
`check-all` skill gates the ship).

## What it adds

| Asset                   | Kind               | What it does                                                                                       |
| ----------------------- | ------------------ | -------------------------------------------------------------------------------------------------- |
| `commit-pr`             | skill              | Moves uncommitted work off the default branch onto a new branch, runs `check-all`, opens a PR; hands it to `merge-pr` only on a ship request ("ship", "merge", "land"); a bare `/commit-pr` stops at the PR. |
| `merge-pr`              | skill              | Waits for CI, fixes failing checks through subagents (bounded), merges the project's way (GitHub: squash; GitLab: the project's merge method and squash setting), then syncs. A PR you already merged by hand gets its remote branch deleted (guarded) and the sync. Runs only on a ship request ("ship", "merge", "land", `/merge-pr <n>`, or an approved plan that says to ship); never the promotion PR. |
| `sync`                  | skill              | Runs `ak-git-sync` and relays its `done:`/`kept:` report.                                          |
| `run-code-health`       | skill              | Dispatches the `git.codeHealthWorkflow` GitHub workflow through `ak-forge` (as the repository's gh account); `watch` and `--full` tokens. Not available on GitLab yet (says so and stops).             |
| `release`               | skill (user-only)  | Opens the `branchStrategy.development` → `branchStrategy.production` promotion PR; prepares release version bumps as a release-prep PR; never merges. |
| `worktree-coordination` | skill (model-only) | Check state before branch/worktree operations; ask before destructive or shared-state changes.    |
| `bin/ak-git-sync`       | script (on PATH)   | Fast-forwards to the default branch, deletes landed branches, removes idle landed worktrees (same clean rule as below). Where the OS cannot show which processes use a worktree (Windows), it removes none. `--print-config` prints the resolved config (`default=`, `production=`, `protected=`, `worktrees_root=`, `code_health=`, `require_clean_ci=`, `primary=`) for the skills and exits, no fetch. `--is-protected <branch>` exits 0 when the branch is never deleted (the default, production, `release/*`, a `protectedBranches` name or glob), 1 when not (`ak-forge pr merge --delete-branch` refuses any other answer), 2 outside a repository, no fetch. Ends with a `warning:` line, exit code unchanged, when the commits it landed in the primary checkout change `plugins/*/hooks/`, `plugins/*/.claude-plugin/` or `.claude-plugin/marketplace.json` (`plugins changed: run /reload-plugins`: a marketplace that loads plugins in place from the primary leaves the session's hooks on the old files), and when `origin/<production>` (a branch other than the development one) holds a squashed promotion: its tree equals a development commit it does not contain (fix: merge it into the development branch with `git merge -s ours`, through a PR merged with a merge commit, never `/merge-pr`, whose squash drops the second parent: on the owner's go, `gh pr merge <n> --merge --match-head-commit <sha> --subject "<title> (#<n>)" --body "…"`); quiet without `branchStrategy.production`. |
| `bin/ak-pr-wait`        | script (on PATH)   | Waits for a PR's checks and ends with one verdict line; `merge-pr` Step 2 runs it in the background. Exit 0 green (`green: <n>/<n> checks at <headSha>`, the head those checks ran on), 1 a check failed or was cancelled (`FAIL <name> <link>`), 2 timeout, 3 CI has not started, 4 gh or glab missing, not authenticated or failing, 5 merged meanwhile, 6 closed without merge, 7 `--sync` failed, 8 a GitLab manual job blocks the pipeline, 64 usage. `--sync` runs `ak-git-sync` when the PR was merged. Never merges. |
| `bin/ak-forge`           | script (on PATH)   | The one entry point for forge calls (TypeScript on Node.js, `src/bin/ak-forge.ts`): the GitHub backend `src/bin/_forge-github.ts` is the only code that runs `gh`, the GitLab backend `src/bin/_forge-gitlab.ts` the only code that runs `glab` (forge from `git.forge`, else the `origin` host). On GitHub gh runs as the repository's account, so `ak-pr-wait` does too: git's `github.user` (an `includeIf` sets it per folder tree), else for an SSH `origin` the login GitHub's SSH greeting names (cached 24 h in the temp dir, a failed lookup 1 h); its `gh auth token --user` becomes `GH_TOKEN`, unless `GH_TOKEN` or `GITHUB_TOKEN` is already set; an account gh has no token for is one stderr line and the active account. Every gh call names the repository (`GH_REPO`, gh's `-R`) when the `origin` host is GitHub's or `git.forgeHost` names it and `origin` is the only remote; beside another remote (a fork's `upstream`) gh picks as it does on its own, and `pr create` sends the head as `<origin owner>:<branch>` when gh's repository is not origin's. GitLab: not covered (glab keeps one login per host). `which`, `auth`, `me`, `project`, `pr view\|list\|create\|edit\|checks\|comments\|merge\|checkout\|diff\|rebase` (`rebase`: GitLab only), `run rerun\|log\|list\|watch`, `workflow run` (`run watch` and `workflow run`: GitHub only). JSON on stdout, one-line errors on stderr; a PR is `n`, `#n` or a PR URL (GitLab also `!n` or an MR URL); `pr merge --sha <sha>` merges only that head (the one `ak-pr-wait` saw green; another head is exit 6), the project's way (GitHub squashes, subject `<title> (#<n>)` without `--subject-file`; GitLab follows the merge method and squash option); its `--delete-branch` deletes only the remote branch (ak-forge itself on GitHub, never gh's local cleanup; GitLab server-side; refused on a protected head); a title, subject or body with an attribution line is refused. Exit 0 ok, 1 the gh or glab call failed, 2 refused, 3 gh or glab not installed, 4 not authenticated (`auth`), 5 no forge (an invalid `git.forge`, or GitLab without an origin), 6 head moved (`pr merge`), 64 usage. |
| `bin/ak-cleanup-worktrees` | SessionStart hook | On startup/clear, in a linked worktree, links each missing gitignored `.claude/settings.local.json` and `.agent-kit/config.local.json` to the primary checkout's copy (never overwrites; such a link does not keep a worktree from removal). Removes clean landed worktrees under `worktrees.root`; reports the rest, never the session's own worktree (the same removal ladder as `ak-git-sync`, `wtVerdict` in `src/bin/_git-common.ts`). A worktree on the default, a `protectedBranches` or a `release/*` branch is never touched (the production branch counts as protected too). Clean = no uncommitted changes and no ignored files beyond regenerable output (`REGEN_DIRS` in `src/bin/_git-common.ts`), so a `.env.local` keeps it. Landed worktrees with a file changed in the last 30 minutes wait for a later run; a locked worktree (`git worktree lock`; Claude Code locks a running agent's) is kept and listed as locked, unless the lock names a `(pid N` that is no longer running (stale: unlocked, then handled as usual); landed also covers a squash-merged branch whose tree equals one of the default's last 100 trees, so it is found offline; a fresh branch (never moved since it was created, no merged PR, and still the default tip or created in the last 30 minutes) is reported, not removed. Claude gets the full report as context; you see worktree names, never paths: a short `systemMessage`, or the hooks module below. |
| `hooks/register.tsx`    | hooks module       | Claude Code 2.1.332 or later, in the terminal: the report is drawn instead of the `systemMessage`. Removed, left-for-now, stopped, kept and unchecked worktrees: an agent-kit block under the welcome logo, an icon per line in your theme's colours. Worktrees that hold unlanded work: a band above the prompt with each name, branch, commits not landed and last subject, and Keep / Ship / Delete buttons that put that choice in your prompt for Claude (Ship: commit, open its PR and merge it once CI is green), plus Dismiss. Other surfaces, older builds, `--bare` or `--safe-mode`: the `systemMessage`. |

Usage: `ak-pr-wait <PR> [--interval <s>] [--timeout <s>] [--sync]` (defaults 15 s and 1800 s). On a merged PR `--sync` deletes the PR's remote head branch first (kept, with the reason, when protected, the development or production branch, a fork, already gone or moved since the merge), then runs `ak-git-sync`. Exit 8: every pending check is a manual job that blocks the pipeline (GitLab); the CLI its messages name (gh or glab) comes from `ak-forge which`.

## Edit, PR or ship

What you say picks one of three modes. Before anything is pushed, `commit-pr` (and `merge-pr` on a direct ship
request) prints one line naming the mode it read, `Reading this as: ship — PR, then merge when CI is green. Say "PR
only" to stop at the PR.` or `Reading this as: PR only — say "ship" to merge it.`, and carries on.

| Mode | You say | What happens |
| ---- | ------- | ------------ |
| edit | "yes", "agree", "do this" about a change | The edit only: no commit, no PR |
| PR   | `/commit-pr`, "open a PR", "PR for review", "PR only", "don't merge"; unclear words: "push it", "deliver", "get it in", "done", "finish it" | Commit and open the PR, then stop; the last line is `PR #<n> is open — say "ship" to merge it.` |
| ship | "ship", "ship it", "merge", "land"; an approved plan that says to ship | Commit, open the PR, wait for green CI, merge, sync |
| ship | "ship #<n>", "merge #<n>", `/merge-pr <n>` | Wait for green CI on that existing PR, merge, sync |

"PR only", "don't merge", "for review" or a draft PR wins over a ship word in the same request.

## Config keys read (`.agent-kit/config.json`, `config.local.json` merged over it)

- `branchStrategy` — `{ "development", "production" }`: the working branch (feature work starts from
  it, PRs target it, `sync` lands it) and the branch releases promote to. Absent: the working
  branch falls back to `origin/HEAD`, else the first `protectedBranches` name (a glob entry names none), else `main`;
  production defaults to `main`.
- `protectedBranches` — branches never committed to by `commit-pr` and never deleted (`sync`, cleanup, `ak-pr-wait --sync`,
  `merge-pr`'s `--delete-branch`); their worktrees are never removed. An entry may be a glob (`hotfix/*`; `*` matches `/`
  too). `release/*` is always protected here, listed or not. Order carries no meaning once `branchStrategy` is set.
- `worktrees.root` — worktree directory relative to the primary checkout (default `.claude/worktrees`).
- `worktrees.leftoverProcessPatterns` — process command lines (e.g. a dev server) that cleanup may stop
  inside a worktree it would otherwise remove (never the session's own; unlanded, dirty, fresh, recently changed
  or ignored-file ones keep theirs). Absent: a worktree with any running process is kept and nothing is killed.
- `git.codeHealthWorkflow` — workflow name or file for `run-code-health`. Absent: it prints
  "no code-health workflow configured".
- `git.forge` — `"github"` or `"gitlab"`: which forge `ak-forge` (every forge call) talks to. Absent: detected from
  the `origin` host (`github.com`/`github.com-*` → github, `gitlab.com`/`gitlab.com-*` → gitlab, no origin → github,
  another host → gitlab when glab is logged in there, else github, since gh resolves SSH aliases and GHE hosts). Any
  other value: forge verbs stop with one line naming it.
- `git.forgeHost` — the API host `gh`/`glab` call (a self-hosted GitLab reached through an SSH alias). Absent: the
  origin host, with `github.com-*`/`gitlab.com-*` aliases read as `github.com`/`gitlab.com`.
- `release.requireCleanCI` — whether `/release` requires the `qualityGates.ci` gates first
  (default true). The branch pair comes from `branchStrategy`. In a plugin marketplace repo (`plugins/` plus
  `scripts/check-release-bump.mjs`) `/release` also runs that release-bump check and builds the PR
  from plugin versions and CHANGELOGs; elsewhere it skips the check with a note and lists the commits, also in a
  plugin repo whose versions a separate publish step sets (the kit's own repository: no version bumps there). A
  plugin repo that versions at release copies `scripts/check-release-bump.mjs` from this repository into its own
  `scripts/`.
- `qualityGates.ci` — read through the `check-all` skill (ak-quality plugin).
- `guardrails.protectedConfigs` — named in fixer briefs as files a fix may never loosen.

A missing key means that part does nothing or falls back as described. No config at all: the skills
still work with `origin/HEAD` as the default branch.

## Switches

None. The SessionStart hook runs `ak-cleanup-worktrees --offline`: no `git fetch`, no `gh` calls, so
a worktree whose branch was squash-merged and deleted on the remote is detected by `/sync`, not at
startup. Branches named `release/*` are always kept.
