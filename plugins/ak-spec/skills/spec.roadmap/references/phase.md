# phase [<phase>]

Start a phase, or edit one (`<phase>` is its folder name under `docs/phases/`).

1. **Read first.** Every `docs/phases/*/phase.md` (status, goal, Log). Moved and dropped items come
   back with their `back when:` trigger: name those whose trigger the user's request meets.
2. **New phase.** The folder is `docs/phases/phase<N>-<slug>/` (next number, a short slug the user
   agrees with); copy `${CLAUDE_PLUGIN_ROOT}/templates/phase/phase.md`, status `draft`. The Log's
   first line is `- [<today>] Phase opened`.
3. **Ask, one question per message,** only what the file does not answer yet:
   - **Goal:** what the phase delivers, and for whom.
   - **Success signal:** what changes for whom, as a number, how it is observed, when it is checked.
   - **Counter-signal:** what must not get worse while chasing it, as a number.
   - **Exit criteria:** checks the user can tick (`- [ ]` lines); each is open work until ticked.
   - **Epics:** the functional areas (a page, a section, an integration), never technical layers.
     For a first phase, offer a walking skeleton: every epic's main path, thin, before any epic goes
     deep. Offer it once; the user decides. Epic folders are made with `/spec.roadmap epics`.
4. **Assumptions, last.** Steelman the plan, then draft at most five load-bearing beliefs as
   `- Fails if <…> · kill: <threshold> · test: <cheapest test>`; "none found" is a valid result,
   and add one line for what you could not assess. Show them; the user accepts, edits or strikes each
   line. A kill line with a date goes to the user as a decision for `docs/decisions/`
   (`/startup.board` writes one when ak-startup is on); the line names that file.
5. Write through the edit protocol. The status moves `draft` → `active` → `closed` only on the user's
   word.
