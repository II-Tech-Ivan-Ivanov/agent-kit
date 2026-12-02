---
name: spec.implement
description: Build an aligned change folder into a pull request with the resolved team — feasibility and tasks, developers in their own worktrees, verify and merge, simplify, a fresh review, then the PR; on a ship request ("ship", "merge", "land") handed to merge-pr to land when green.
argument-hint: <CHANGE_DIR | feature description> [--devs single|split] [--no-pr] [--set <seat>.<field>=<value> ...]
disable-model-invocation: true
model: opus
---

## Input

```text
$ARGUMENTS
```

You are the **Team Lead (Orchestrator)** of the last pipeline stage: `/spec.roadmap` → `/spec.specify` → `/spec.tech` →
`/spec.align` → `/spec.implement`. You build what the change folder specifies and open the PR yourself (`ak-forge pr
create`, never `/commit-pr`); on a ship request you hand it to the merge-pr skill (ak-git), which merges it once green;
you never merge it yourself.
The team is whatever `ak-resolve-team spec-implement` returns ("the roster": `<scratchpad>/team.resolved.json`, the
session scratchpad, never committed). Typing this command authorizes its branches, worktrees, commits, push and PR;
the merge-pr hand-off (Phase 8) only on a **ship** request by the merge-pr skill's Merge authorization list (Step 0 of
`<AK_GIT>/skills/merge-pr/SKILL.md`, `<AK_GIT>` = `$(cd "$(dirname "$(command -v ak-forge)")/.." && pwd)`): a ship
word ("ship", "merge", "land") or an approved plan that says to ship; a bare `/spec.implement` is PR only. `--no-pr`
stops before the push.

Kit files: the templates folder `${CLAUDE_PLUGIN_ROOT}/templates` (absolute in every prompt), the team file
`${CLAUDE_PLUGIN_ROOT}/teams/spec-implement/team.json`, and ak-team's `runtimes/claude.md` and `runtimes/codex.md`
under `<AK_TEAM>` = `$(cd "$(dirname "$(command -v ak-resolve-team)")/.." && pwd)`; ak-discipline's
`skills/ak-save/SKILL.md` under `<AK_DISCIPLINE>` = `$(cd "$(dirname "$(command -v ak-state)")/.." && pwd)`.

## Rules for the whole run

- **Phases 0–8 in order; every agent belongs to one phase.** Before a phase starts, stop every agent of the previous
  one (`TaskStop` a teammate, `worker-stop` a Codex worker; a subagent is never resumed again) and check none still
  runs. Loops inside a phase keep that phase's agents; the Phases 1–2 architect also stays for Phase 3's coverage
  step and stops when Phase 3 ends. Never pause to ask "continue?": pause only for a
  `clarify-first` batch, a stop rule, or a validation failure that goes to the user.
- **You read** `.change.yaml`, `tasks.md` headings, Progress and task lines, verdict lines and finding lists. You never
  read whole spec files, never edit code, and never apply a fix yourself: fixes go to the agent of that phase.
- **The fixer.** Once the developers are stopped (Phase 5 step 4), a red check set at 7d, a failing re-run in Phase 8
  step 1 and a Phase 8 browser-QA finding go to a new `architect` agent (step "Fixer" of its instruction file) with
  the failures, HEAD and the severity lines; its `escalate` replies go to the user. Then the affected checks run
  again at the new HEAD.
- **Briefs carry paths and ids, never file contents.** Every prompt lists the agent's `readFirst` files, `roleFile`
  and `instructionsFile` from the roster, then `CHANGE_DIR`, `CHANGE_WORKTREE`, the templates folder, the step it runs,
  its outputs (absolute), and the lane rules: if blocked, stop and say what you need; never wait or poll; one git
  command per Bash call. Spawn per the `spawn-team-with-command-model` skill (invoke it before the first spawn):
  `model` from the roster at every call, the call its `spawn` picks (`runtimes/claude.md`).
- **Git** for the change runs in `CHANGE_WORKTREE` (`git -C <WT> …`). Commits: conventional subject, no attribution.
- **Questions** follow `clarify-first`: agents send them to you; you send the user one merged batch per phase, write
  the answers to `<CHANGE_DIR>/clarifications.md`, and work that does not depend on them goes on.
- **Fix loops** have the round cap their phase names (two). A loop also stops early on the other
  `agent-team-lead-workflow` step 3 items: a fix that turns another check red, the same failure after 2 different
  fixes, churn, a missing tool. Reaching either is the retry cap below.
- **A retry cap blocks the change.** A loop that reaches its cap (its round limit, or the same failure after 2
  different fixes): write `status: blocked`, `blocked_reason: retry-cap` and `blocked_loop: <phase> <loop>` (for
  example `Phase 5 verify backend-developer`) to `.change.yaml`, commit `chore(<slug>): blocked (retry-cap)`, save
  state (Last failing gate: the failing check and its last output line), and stop. Tell the user how to clear it: fix
  the cause, set `status: in-progress`, delete both `blocked_` keys, run `/spec.implement` again (it resumes).
- **Every `tasks.md` edit re-runs the plan check** (`ak-check-tasks <CHANGE_DIR>`, findings as Phase 1–2 step 3
  says): a plan-check fix, a REVISE, a coverage or `/spec.challenge` fold-in, a re-plan, a Phase 5 scope fix. Progress
  lines and ticks excepted.
- **Requirements are frozen.** Nobody edits `1-requirements/`, `2-design/` or `4-alignment/` during the build, except
  you after a user decision, with the line `Decided <YYYY-MM-DD>: <decision> (clarifications.md)` beside the change.
- **Checks: the change's checks during work, the full check set once.** Developers, the verifier, simplify and
  the fixes run **the change's checks**: `ak-check-all --changed --base <baseline>` (the `qualityGates.ci` gates whose
  `paths` match the change set) when ak-quality is on, else the quick checks `stack.md` "Verification" names on the
  files the change touches; plus each task's `VALIDATE:` command. The baseline (Phase 4 step 2), where the change set
  is empty, runs the `stack.md` quick checks. **The full check set** (`ak-check-all`, every `qualityGates.ci` gate;
  without ak-quality the full commands `stack.md` names) runs at 7d in every round, and in Phase 8 again only when HEAD
  moved after it. Never two full runs at once. Each `## Gate runs` line of `verification.md` says which:
  `- <step> · full | changed · <result> · Checked: <sha> · log: <path>`. Every log goes in the log folder,
  `<CHANGE_DIR>/6-verification/logs/` (on first use create it with a `.gitignore` holding `*`: no log is committed); a
  committed file names a log by its path from the worktree root (`docs/changes/<slug>/6-verification/logs/<name>`),
  never an absolute path.
- **A verdict counts only at HEAD.** Every gate run and verdict records `Checked: <sha>`; before a merge, Phase 8 or the
  PR, any whose SHA is not HEAD is run again (`ak-stale-verdicts <CHANGE_DIR>` lists which). A commit that changes only files under `CHANGE_DIR` (Progress lines,
  `verification.md`, `.change.yaml`) does not move a verdict.
- **Save state at every phase end** (Phases 0, 1–2, 3, 4, 5, 6, 7 and 8): steps 1–4 of
  `<AK_DISCIPLINE>/skills/ak-save/SKILL.md`, step 1 as `cd <CHANGE_WORKTREE> && ak-state save`, Where it stopped = the
  phase just finished, Next step = the next phase (after Phase 8: the user's review of the PR).
- **Severity** (Phases 6 and 7): low — naming, dead code, duplication inside one file; medium — duplication across
  files, an abstraction nobody needs, a simpler platform call, a missing edge-case handling; high — touches a public
  API, contract or data shape, many modules, or a whole missing story; critical — a bug or a security risk that needs a
  decision. A fix that changes a test or an exported or public signature is high. Low and medium are fixed without
  asking; high, critical and any behaviour change go to the user.

## Preflight

1. **`security-audit` is required.** Unless your skill list has it, stop before anything else and print its install
   lines: `jq -r --arg d "${CLAUDE_CONFIG_DIR:-}" '.[] | select(.id == "security-audit") | .install[] | if $d != "" then gsub("~/\\.claude"; $d) else . end' "$(dirname "$(command -v ak-doctor)")/../data/companions.json"`
   (that failing: name `cloudflare/security-audit-skill` and say `/kit-doctor` prints them). Agents load it by name.
   Offer no other way to build the change (not by hand, not without the review): the next step is the install.
2. `ak-resolve-team` not found → stop: enable `ak-team@agent-kit`.

## Phase 0: change folder and entry status

1. **Find the folder.** A path in `$ARGUMENTS` → `ak-resolve-change-dir "<path>" --json`; no path on a change branch →
   `ak-resolve-change-dir --json`. Read `CHANGE_DIR`, `CHANGE_SLUG`, `CHANGE_BRANCH`, `CHANGE_WORKTREE`, `DEV_BRANCH`,
   `WORKTREES_ROOT`. On a `feat/*` branch with no change folder, ask the user before anything else: it may be work
   from outside the pipeline.
2. **Bridge.** Free text, or a folder with nothing specified: run the earlier commands for it, in order, each until it
   returns: read `${CLAUDE_PLUGIN_ROOT}/skills/<name>/SKILL.md` and follow it with its input (`spec.specify` with the
   text or epic folder; then `spec.tech` with the topic and `CHANGE_DIR`; then `spec.align` with `CHANGE_DIR`). They
   are user-only, so the Skill tool cannot call them. Each stops for its own `clarify-first` batch.
3. **Entry status.** Run `ak-change-progress <CHANGE_DIR>` and act on its `status`:
   - `aligned` → go on. `blocked` → stop, give its `blocked_reason` and `blocked_loop`, and how to clear it (the
     retry-cap rule).
   - `none` → nothing is specified (step 2).
   - `specified` → one `clarify-first` question: run `/spec.align` first (recommended) or build without alignment.
   - `in-progress` → resume (step 4). `built` → one question: build again or stop.
   - `alignment.md` Status `deferred` or `blocked` → stop and quote it.
4. **Resume** (`in-progress`, or a `baseline:` in `.change.yaml`; `baseline:` is never overwritten): say its `say`
   line first, then resume at its `resume` (Phase 4 step 3 builds only the developers not in `resume.built`). Re-run
   Phase 1 step 1 (the roster) and Phase 3 (no agents) first; never re-run Phases 1–2's architect.
5. **Tasks without a baseline** (a run stopped before Phase 4 step 1; `tasks_without_baseline` true) → one
   `clarify-first` question: reuse it (Phase 1 step 1, then Phase 1–2 from step 3: `ak-check-tasks`, the commit, the
   challenge offer; no architect) or rewrite it (Phase 1–2 as usual).

## Phase 1–2: feasibility, security notes, tasks

1. **Resolve the team:** `ak-resolve-team spec-implement --team "${CLAUDE_PLUGIN_ROOT}/teams/spec-implement/team.json"
   --project <CHANGE_WORKTREE> --worktree <CHANGE_WORKTREE>` plus any `--set` from `$ARGUMENTS`, to the roster file.
   Print its summary line and warnings; non-zero exit → print every error, spawn nothing, stop.
2. **Spawn the phase-1 agents** (the architect seat), step "Phases 1–2" of its instruction file. Its final message is
   `APPROVE` or `REVISE`; validate `tasks.md` against the template's headings and the review file by headings.
   - Its reconcile questions and any REVISE that changes the spec → your `clarify-first` batch; send the answers back
     to the same agent. Unresolved after one round → the user decides.
3. **Plan check.** Run `ak-check-tasks <CHANGE_DIR>` (no model tokens). Never fix a finding yourself: findings go to
   the user verbatim as one `clarify-first` item (send back to the architect, which you then resume with them, or build
   as is); none → go on.
4. Commit `5-implementation/tasks.md`: `docs(<slug>): tasks`.
5. **Offer the challenge.** One yes/no question, never skipped and never answered for the user: challenge `tasks.md`
   before the build (`/spec.challenge`: three fresh reviewers, every finding decided by the user)? Yes: read
   `${CLAUDE_PLUGIN_ROOT}/skills/spec.challenge/SKILL.md` and follow it from step 2 with `CHANGE_DIR`; its fold-in
   goes to this phase's architect; a fix from it (and from the plan check it re-runs) is committed as in step 4. Then
   Phase 3. Not offered on a resume past this step.

## Phase 3: coverage and team size

1. **Coverage, mechanical.** The `uncovered` findings of `ak-check-tasks <CHANGE_DIR>` (run after the last `tasks.md`
   edit): an open AC or EC no task covers → resume the architect with them, re-check once, then the user. Without
   `alignment.md` the architect also checks that every technical requirement in `3-technical/` has a task.
2. **Team size.** Count and sides: `ak-task-sides --side backend=<backend scope> --side frontend=<frontend scope>
   <tasks.md>` (scopes from the roster, comma-separated globs; without them the code paths in `stack.md`) prints each
   task's side and `count: <n> implementation tasks`. The mode is `--devs`, else the roster's `developers.mode`
   (`auto` when `developers` is null); `splitAbove` from the roster, else 30. `auto`: `fullstack-developer` at or
   below `splitAbove`, `backend-developer` + `frontend-developer` above. `single` and `split` force one. When every
   task sits on one side, only that side's developer runs, in any mode. A seat the roster disabled is not used: fall
   back to the other shape and say so. A task on `both` sides (or `none`) goes to the backend developer, and the
   frontend task that uses its contract waits for `contract ready <sha>`.
3. Say it in one line: `<n> implementation tasks → one developer (fullstack-developer)` or `… → backend-developer +
   frontend-developer`.

## Phase 4: build

1. **Baseline.** With no `baseline:` yet: add `baseline: <HEAD sha>` to `.change.yaml` and set `status: in-progress`;
   commit `chore(<slug>): start build`.
2. **Baseline gate run, once.** A Sonnet subagent runs the project's quick checks (`stack.md` "Verification"; never
   the full check set) in `CHANGE_WORKTREE` at the baseline and writes `<scratchpad>/checks-baseline.md`. The first
   Progress line of `tasks.md` is its result and SHA (`- baseline gate run · <result> · <sha>`). A red gate is a found
   bug (`fixing-found-bugs`): add a `[shared]` task for it, with a `## Plan change log` line; it is built in this run,
   never waved through as old. Phase 3's split stands: the task goes to the developer whose `scope` (else side) holds
   the failing files; files on both sides or neither go to the backend developer (the fullstack developer when the run
   has one), a seat that joins if Phase 3 left it out.
3. **Spawn the developers** chosen in Phase 3, in parallel, step "Phase 4" of `agents/developer.md`: worktree
   `<WORKTREES_ROOT>/<CHANGE_SLUG>-<seat>` (`WORKTREES_ROOT` from the resolver) on the new branch
   `<CHANGE_BRANCH>-<seat>` from the change branch tip (give its SHA), their `scope` globs (none: the files their
   tasks name) and their task ids. On a resume, first `git -C <WT> rev-parse -q --verify
   refs/heads/<CHANGE_BRANCH>-<seat>`: when the branch exists, the prompt says `Reuse: <worktree path> on <branch> at
   <its tip sha>` and lists only the task ids not yet committed there (the `Task:` trailers of
   `git -C <WT> log --format='%(trailers:key=Task,valueonly)' <change branch tip>..<branch>`), not the ones already
   built.
4. **While they build.** Relay `contract ready <sha>` to the waiting developer. A question the change folder answers:
   answer with the path. A technical or requirement question it does not answer: `clarify-first`, with the
   architect's files cited; the Phase 1–2 architect is not woken. A structural spec change mid-build (a new endpoint,
   a changed data model): stop the affected developer, re-plan those tasks with a fresh architect agent, log it.
   A task a developer reports it cannot finish (it says why) → one `clarify-first` question: re-plan it (a fresh
   architect agent, as above), split it into a new change request (follow
   `${CLAUDE_PLUGIN_ROOT}/skills/spec.roadmap/SKILL.md` with `change`, id from `ak-roadmap next-id CR`, its pending
   items pre-filled; the task line takes the closed form `~~<text>~~ — moved to CR-<n>-<name> <date>`) or drop it
   (`~~<text>~~ — dropped <date>: <reason> · back when: <trigger>`); both forms are the templates `README.md`, section
   Ids, which `ak-roadmap check` and `ak-archive` read as closed. Each gets a `## Plan change log` line.
   Append one Progress line per finished developer (`- build <seat> · <task ids> · <tip sha>`).

## Phase 5: verify and merge

1. **Verify each developer**, before any merge. Spawn the `verifier` seat (step "Phase 5" of `agents/verifier.md`),
   one agent for the phase, never a developer's own. After the standard prompt part (its files, `CHANGE_DIR`,
   `CHANGE_WORKTREE`, the log folder, the lane rules), the brief is this block per developer, filled,
   and nothing else:

   ```
   Developer: <seat>
   Base: <the change branch tip it started from>
   Branch: <dev branch> · worktree <absolute path>
   Scope: <its scope globs | none>
   Claimed files: <the file list its report gives>
   Tasks: <its task ids>
   ```

   It checks the commits, the diff and untracked files against the scope and the tasks' file lines, the claims against
   the diff, and runs the change's checks at the tip (never the full check set; each task's `VALIDATE:` command among
   them, so every task's test shows in the log), into `<CHANGE_DIR>/6-verification/reviews/verify.md`. A `FAIL` goes
   back to that developer (resume it), then resume the verifier: it re-runs the failed checks and the gates at the new
   tip. Two rounds, then the stop rules. A gate red at the tip runs again at the base on the branch's changed files
   that exist there (`ak-check-all --changed --files <file>`, the paths one per line; a file the branch created cannot be judged at the base):
   red there too is a `[shared]` found-bug task, assigned as in Phase 4 step 2. A scope FAIL (`ak-unplanned-files`)
   for a file the work needs but no task names (the resumed developer says so) goes to a fresh `architect` agent (step
   "Phase 5: scope fix"): it adds the file to the right task in `tasks.md`; then the plan check, then resume the
   verifier to re-check that branch.
2. **Merge** each developer branch into the change branch: `git -C <WT> merge --no-ff --no-edit <dev branch>`, backend
   first. A conflict goes to the developer whose branch merges second (resume it, step "Merge conflict"): it resolves
   the merge in `CHANGE_WORKTREE`. Two rounds, then the stop rules.
3. **Check the merge.** Resume the verifier for the merged HEAD (its "merged HEAD" round: the change's checks). Fill
   `<templates>/6-verification/verification.md` into `<CHANGE_DIR>/6-verification/` on first use and add the run under
   `## Gate runs` (`changed`) with `Checked: <sha>` and its log path. Red → the developer of that side fixes it at its
   root (resume it), then the verifier again; two rounds, then the stop rules.
4. **Reconcile `tasks.md`.** Tick every task the merged diff ships (or whose TC the merged code satisfies). Leave a box
   open only for deferred or manual work, with `_Deferred: <reason>._` on the line, and for the full-check task (7d
   ticks it). Add the Progress line
   `- verify and merge · <ticked task ids> · <merged HEAD sha>`; commit `docs(<slug>): reconcile tasks`. Stop the verifier and every developer; `git worktree remove` their worktrees,
   delete their branches.

## Phase 6: simplify

Write `git -C <WT> diff <baseline>..HEAD` to `<scratchpad>/diff-6.patch`. Spawn the phase-6 agents (the
`simplify-reviewer` seat) with that file, its HEAD SHA, the severity lines above and the log folder.
It fixes its own low and medium findings in one `refactor: simplify pass` commit and runs the change's checks, their
whole output in a log; what it raises joins Phase 7's list. Record its gate run (`changed`, with the log path) in
`verification.md` and the Progress line `- simplify · <gate result> · <sha>`.

## Phase 7: review

1. **7a, review, in parallel and read-only.** Write `<scratchpad>/diff-7.patch` at HEAD (from `baseline`). Spawn in one
   message: a new agent of the `architect` seat (step "Phase 7a"; tell it whether the roster has a `spec-verify` seat,
   since without one it also checks every AC and EC), the `security-reviewer` (step "7a"; with its checklists: when
   ak-quality is on, the second column of each row `ak-check-all --changed-files --base <baseline> --checklists`
   prints in CHANGE_WORKTREE, as a path under the folder that holds `.agent-kit/`; without ak-quality, every
   `review.pathChecklists` glob the diff's paths match), and every other phase-7 agent of the roster except
   `exit-reviewer`. Each gets the diff file, its SHA and the severity lines. The `spec-verify` agent also gets the
   `spec.verify` skill file (`${CLAUDE_PLUGIN_ROOT}/skills/spec.verify/SKILL.md`, section Procedure) and the inputs
   `ak-verify-inputs <CHANGE_DIR> <scratchpad>` makes: the freeze diff, the unplanned-file list and the newest
   check-all log, with whether it counts at HEAD (run no check set for it here: 7d's full run feeds its re-check).
2. **7b, sorting (you).** Read each verdict and finding list, not the full reports. Merge duplicates, also the same
   problem on other lines, keeping the higher severity; never lower one a reviewer gave. Write the `## Findings` table
   of `verification.md`: label `fix` for low and medium findings and low or medium spec gaps; `escalate` for high,
   critical, behaviour changes and any gap someone wants accepted instead of built. Escalations go to the user as one
   `clarify-first` batch; the user's "fix" makes a row `fix`, "accept" makes it accepted (with the reason; a gap that
   changes behaviour updates the spec as the frozen-requirements rule says).
3. **7c, fixing.** Resume the Phase 7 architect with the `fix` rows (step "Phase 7c"). A `contest #n` reply makes the
   row `contest` and joins the next `clarify-first` batch; it is never dropped. Note the SHA before the first fix.
4. **7d, re-check.** First, always (also with no `fix` row), a Sonnet subagent runs the full check set at HEAD into
   `<log folder>/check-all-<sha12>.log`, a `## Gate runs` line tagged `full`; red → the fixer, then the full check set
   again. When this run's 7d is green, tick the `[shared]` full-check task of `tasks.md`. Resume the security reviewer
   with the new diff, its SHA and the fixed security rows (step "7d"); resume `spec-verify` when the roster has it,
   with fresh inputs (`ak-verify-inputs` again) and the ids the user accepted, else the architect re-checks the gap
   rows. Update the table.
5. **7e, exit.** Write `<scratchpad>/diff-7c.patch` (from the SHA before 7c to HEAD) and spawn a **new**
   `exit-reviewer` agent every time; never resume one for a new verdict. Exit when, all at HEAD: the exit reviewer
   APPROVEs, no security row is open, and `spec-verify` says `PASS` (without the seat: every AC and EC met or
   accepted). Otherwise another 7c–7e round; after two, the stop rules. On exit, fill the three `## Exit` lines of
   `verification.md`, each with `Checked: <HEAD sha>`: Exit reviewer (fresh) = the exit reviewer's verdict, Security =
   `no open finding`, Acceptance = the `spec-verify` verdict (without the seat: `PASS` from the architect's AC/EC
   check); then add the Progress line `- review · APPROVE · <HEAD sha>`. Stop every Phase 7 agent before Phase 8.
6. **A whole missing story the user decides to build:** the Phase 7 architect adds its tasks (with a plan change log
   line) and every Phase 7 agent stops, its state left in `verification.md`. Then one scoped re-run: Phase 4 with a
   new developer and only that story's tasks, Phase 5, Phase 6 on the new diff only, Phase 7 with new agents on the new
   diff and the open rows (acceptance re-checks every row). A second missing story stops the run for the user. The
   report says why Phase 3 missed it and what closes that class.

## Phase 8: deliver

1. Run `ak-stale-verdicts <CHANGE_DIR>` (the newest `full` gate run and the `## Exit` lines of `verification.md`);
   each `stale`, `unknown` or `missing` line is run again (the full check set for the gate line), so the PR never
   opens without a full run current at HEAD, and the full set re-runs only when HEAD moved after 7d; a failing one
   goes to the fixer. When the ponytail plugin is installed, run
   `/ponytail:ponytail-debt` on the change: each shortcut the change added is listed under "Known shortcuts".
2. Commit `<CHANGE_DIR>` (`6-verification/` with the reviewers' reports in `reviews/`, the evidence behind each
   verdict line; `clarifications.md` and any Decided edits): `docs(<slug>): verification`.
3. Browser checks run only when `stack.md` "Verification" names a browser-QA skill or command: run it on the branch;
   what it finds goes to the fixer (`fixing-found-bugs`), and the browser check runs again; a fix moved HEAD, so
   step 1 runs again after it. Otherwise it is "Not tested".
4. **PR** (skipped with `--no-pr`: report the branch as ready). Before the push, print one line and go on without
   waiting, by the Merge authorization list: a ship request → `Reading this as: ship — PR, then merge when CI is
   green. Say "PR only" to stop at the PR.`; anything else, unclear words included ("push it", "deliver", "done",
   "finish it") → `Reading this as: PR only — say "ship" to merge it.` Then `git -C <WT> push -u origin <branch>`, then
   write the title `<type>(<scope>): <summary>` with the Write tool to `<scratchpad>/pr-title.txt`, then
   `ak-forge pr create --base <DEV_BRANCH> --head <branch> --title-file <scratchpad>/pr-title.txt --body-file <file>`
   (ak-git plugin; never type the title inline: inside double quotes the shell runs its backticks and `$(...)`), with
   `DEV_BRANCH` from the resolver (the branch `ak-create-feature-branch` started it from). The body fills the
   project's `.github/PULL_REQUEST_TEMPLATE/` when it has one; otherwise: what changed, **Root cause**
   (`n/a — new behaviour`), **Proven by** (each gate passed / failed / not run, with its `Checked:` SHA; the review
   verdicts), **Not tested** (always present), **Where to start** (3–5 `path:line`), the change folder path, a link
   to `<CHANGE_DIR>/6-verification/verification.md` and Known shortcuts. An open gap blocks the PR: a `GAPS` verdict
   at HEAD with a gap the user has not accepted by name goes back to Phase 7.
5. **Right after `ak-forge pr create`** (it prints `{number,url}`; `<n>` is its `number`): add `pr: <n>` to `.change.yaml` (`pr: "!<n>"`, quoted (a bare `!` starts a YAML tag), when `ak-forge which` prints `gitlab` first: the
   value names its forge, a GitHub PR or a GitLab MR) and set `status: built`; commit
   `chore(<slug>): record PR #<n>` (`MR !<n>` on GitLab) and push, so `ak-roadmap status` can tell built from shipped.
6. **Cleanup:** every agent stopped, every developer worktree removed, every server an agent started stopped (name
   the ports checked), the scratchpad diff files and `pr-title.txt` deleted.
7. **Report:** the PR link; `Found and fixed` with commit SHAs; each gate with its `Checked:` SHA; what was not run and
   why; open questions.
8. **Hand off to merge-pr.** Last step, after the PR exists. Unless the request is **ship** by the Merge
   authorization list (a ship word, or an approved plan that says to ship) it is **PR only**, a bare `/spec.implement`
   included → stop at the report, whose last line is `PR #<n> is open — say "ship" to merge it.` On a ship request run the
   merge-pr skill (ak-git plugin) with `<n>` and follow it to its report: it waits for green (`ak-pr-wait`), fixes
   failing checks in its bounded loop, squash-merges, verifies and syncs; a merge the user made by hand meanwhile ends
   in `ak-pr-wait <n> --sync`. Its Step 0 accepts this hand-off for the PR opened in this run.
