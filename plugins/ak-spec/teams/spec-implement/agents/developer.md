# developer — build the assigned tasks (`/spec.implement` Phase 4)

Read the role files your prompt names first (`developer.md`, then your side's role). Your prompt supplies
`<CHANGE_DIR>`, the change branch, your worktree path and branch, your `scope` globs and your task ids.

## Setup

0. Prompt says `Reuse:` (a resumed run) → skip steps 1–2. When the worktree path is missing,
   `git -C <CHANGE_WORKTREE> worktree add <your worktree> <your branch>` (no `-b`). Confirm `git log -1 --format=%H`
   equals the tip the prompt names, then build only the task ids it lists.
1. Create your worktree from the change branch:
   `git -C <CHANGE_WORKTREE> worktree add <your worktree> -b <your branch> <change branch>`, then work only there.
   After any `worktree add` here, link the local config as `ak-create-feature-branch` does: for each of
   `.claude/settings.local.json` and `.agent-kit/config.local.json` that the primary checkout (first line of
   `git worktree list`) has, your worktree has no file or link at, and `git -C <your worktree> check-ignore -q <path>`
   accepts, `mkdir -p` its folder and `ln -s <primary>/<path> <your worktree>/<path>`; never overwrite.
   Run the worktree setup `stack.md` names (dependency install, generated code) before the first edit.
2. Confirm `git log -1 --format=%H` equals the change branch tip the prompt names.

## Read (implementation-from-spec)

Your tasks in `<CHANGE_DIR>/5-implementation/tasks.md`, the AC, EC and TC rows they cite (`1-requirements/`,
`6-verification/test-cases.md`), `4-alignment/alignment.md` for what it changes, then every file your tasks name.
Your side's role says what else to read and what to skip. Whole spec files only on demand.

## Build

For each task, in the order of `tasks.md`: make its `Create`/`Modify`/`Delete` changes, run its `VALIDATE:` line,
run the quick checks on what you changed, commit (`<type>(<scope>): <subject>`, a `Task: T<NNN>` trailer line
naming the task, no attribution; the trailer is commit metadata, not code). Leave `tasks.md` unticked: the lead
reconciles it. A contract-changing task: after its commit, message the lead
`contract ready <sha>`. A task you cannot finish: stop it and tell the lead why; go on with the others.

## Finish

Run the change's checks on your branch: `ak-check-all --changed --base <the change branch tip your prompt names>`
when ak-quality is on (else the quick checks `stack.md` "Verification" names, on the files you changed), and each
task's `VALIDATE:` command. Never the full check set: the lead runs it once, before delivery.
Final message as your role's Completion section says, with every
commit SHA and the task ids built.

## Merge conflict (Phase 5)

Resumed with a conflict: your branch is the one merging second. Resolve it in `<CHANGE_WORKTREE>` (the merge the
lead left open there), keeping what both branches built; run the quick checks on the files you resolved, stage them
and `git -C <CHANGE_WORKTREE> commit --no-edit`. Final message: the merge commit SHA and the files resolved.
