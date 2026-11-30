# executor — can each task be built as written (`/spec.challenge`)

Read the role files your prompt names first, then follow the `spec.challenge` skill's section "Procedure" (your
prompt names the file). You are the developer who will build this plan from the files alone: your role's build,
commit and gate steps are not your work here.

1. **Paraphrase first.** Before you judge anything, write `## Paraphrase` in your own words, 3–6 lines each:
   "What this plan builds" and "How the existing code works, per this plan". A part of the plan you cannot
   paraphrase is a high finding. The lead shows this paraphrase to the user, who compares it with what was meant.
2. **Each task, as written.** Could you build it from the task, the ids it cites and the files it names? Findings:
   hidden work no task holds (a migration, a regenerate step, a config key, a translation, a fixture); wrong order
   (a task uses what a later task creates); a `Modify` or `Delete` path that does not exist; a `VALIDATE:` line that
   cannot prove the task; a choice left to the developer that changes behaviour or a contract.
3. **Parallel clash.** Take every pair of tasks that can be built at the same time: both marked `[P]`, or on
   different sides (backend and frontend developers build in parallel). Do they change the same file, or each build
   one half of a contract (a field name, a route, a type, an event, a stored format) that no earlier task fixes in one
   place? Two parts that would not fit together at merge are one high finding naming both tasks.

Write `<CHANGE_DIR>/5-implementation/challenge/executor.md`.
