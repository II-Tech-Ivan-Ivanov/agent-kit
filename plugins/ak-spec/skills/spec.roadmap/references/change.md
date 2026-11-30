# change [<request>]

Intake of a change request, or of a batch of them. Works with or without `docs/phases/`.

## One request

1. Ask, one per message, what the request does not already say:
   - the **ask**, in the requester's words;
   - the **outcome** behind it (what they want to be able to do);
   - **success criteria:** how the requester will judge it done;
   - **must-haves**;
   - **hard negatives:** what must not happen.
   An inference of yours is a `clarify-first` question, never a line in the file.
2. **With phases:** find the HR lines the outcome touches (`ak-roadmap find`, `ak-roadmap trace`,
   the epics' `requirements.md`) and show them. Whether this is a change request or new epic work in
   a phase is the user's call each time; epic work goes to `/spec.roadmap req` or `epics`. An epic
   that is already archived: ask the user what to do; never edit `docs/archive/`.
3. **Create the request:** `ak-roadmap next-id CR`, write the one line with the Write tool to
   `<scratchpad>/cr-line.txt`, then
   `ak-create-feature-branch --short-name CR-<n>-<name> "$(cat <scratchpad>/cr-line.txt)"` (never type
   the line inline: inside double quotes the shell runs its backticks and `$(...)`). In the worktree it
   prints, write `1-requirements/scope.md` opening with: why (the outcome), what it changes (the `EP-n`, the
   `HR-n` lines, the stories), the success criteria and the hard negatives. Without phases, the
   opening also carries the Problem and Outcome lines (`templates/phase/epic/requirements.md` shape).
   With phases, in the same worktree, the epic lists the slug under `changes:` and its touched HR
   lines are updated in place (edit protocol, rule 2). Commit `docs(CR-<n>-<name>): change request`.
4. Next: `/spec.specify <CHANGE_DIR>`.

## A batch

For several requests at once, build one table in the session scratchpad (never committed), one row
per request:

| ask | need behind it | source (role, how many) | `HR-n` / `EP-n` touched | recommended bucket |

Buckets: change request on `EP-n` · new epic · needs more signal · decline (with the reason). Pair
the requests that contradict each other and say so under the table. No scores. Show it; the user
picks a bucket per row. Then only the change-request rows become folders, one at a time, through
"One request" step 3.
