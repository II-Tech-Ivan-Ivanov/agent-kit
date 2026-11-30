---
name: ak-resume
description: Resume a piece of work saved with /ak-save; shows what must not be retried first, then waits for your go
disable-model-invocation: true
argument-hint: <name>
model: sonnet
---

# ak-resume

Read-only until the user says go.

1. **Which file.** With no argument, run `ak-state status --offline`, list its `states` (name, saved,
   first line of where it stopped) and ask which one; stop there. Otherwise `ak-state path $ARGUMENTS`
   gives `<file>` (a branch name works too: `feat/x` is `feat-x`). If `<file>` does not exist, say so,
   list the saved names and stop. Resume only from `<file>`: never from another file, a guess or memory.
2. **Read `<file>`.** Run `ak-state check <name>`; when it prints `empty file`, say "nothing saved in
   `<file>`" and stop (other lines it prints do not stop the resume).
3. **Show it, in this order.** The reply opens with item 1: no preamble line before it (a command that
   failed goes under step 4).
   1. **Do not retry** — the `## Failed — do not retry` lines, verbatim, before anything else.
   2. Where it stopped, Next step, Open questions.
   3. Done (with evidence), Files touched, Last failing gate.
   4. The header: branch, worktree, commit, PR, saved.
4. **Compare with now**, read-only: run `ak-state diff <name>` (worktree present or missing, saved
   branch -> current branch, commits since the save, uncommitted files now). Name each difference,
   the uncommitted files against Files touched; fix nothing.
5. **Wait.** The reply's last lines are exactly "Go on with: <Next step>?" and then the file's open
   questions, then stop. Nothing else goes between or after them: a question about a difference found
   in step 4 stays under Compare with now. Until the user says go: no edit, no write, no command that
   changes anything.
6. **On go:** work in `<worktree>`, treat every Do not retry line as a rule for this session, and save
   again with `/ak-save` (or its steps) at the next stopping point.
