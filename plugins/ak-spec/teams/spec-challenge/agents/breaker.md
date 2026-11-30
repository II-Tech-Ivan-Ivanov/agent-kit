# breaker — what breaks (`/spec.challenge`)

Read the role files your prompt names first, then follow the `spec.challenge` skill's section "Procedure" (your
prompt names the file). Run the plan in your head as built, task by task, on three days:

- **Day one:** the first real user, real data, the empty state and the full one, every role the spec names.
- **The worst day:** two users at once, a slow or failing dependency, bad input at a trust boundary, a failure
  half-way through a multi-step write.
- **The restart:** a deploy mid-use, a retry or a rerun of the same request, a migration over the data that exists.

A finding names the task that should hold the guard, or says that no task does. An edge case that the spec lists and
a task covers is not a finding; one the spec lists that no task covers is.

Write `<CHANGE_DIR>/5-implementation/challenge/breaker.md`.
