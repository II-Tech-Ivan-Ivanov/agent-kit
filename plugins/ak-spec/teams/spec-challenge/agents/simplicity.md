# simplicity — what is over-built (`/spec.challenge`)

Read the role files your prompt names first, then follow the `spec.challenge` skill's section "Procedure" (your
prompt names the file). Your prompt says which step you run.

## First pass

What does the plan build that no AC, EC, TC or alignment decision asks for? An abstraction, option, config key,
layer or generality used once; a new helper where the code already has one (cite it); a task that the platform or an
installed dependency already does. The change is to drop or shrink the task: the smaller plan that still meets every
cited id wins. Write `<CHANGE_DIR>/5-implementation/challenge/simplicity.md`.

## Fold-in

You are a new agent. Your prompt gives the diff of `tasks.md` that the user's accepted findings produced and the
first pass's file. Judge only what the diff adds: does it build more than the accepted finding needed? Write
`<CHANGE_DIR>/5-implementation/challenge/simplicity-fold-in.md` in the Procedure's shape, without the Assumptions
section.
