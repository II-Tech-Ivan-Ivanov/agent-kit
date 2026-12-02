# status (no argument)

Read-only. Nothing is written unless the user asks for the one fix below.

1. Run `ak-roadmap status` and show its output as it is: each phase with its status, each epic and
   change with open, built, shipped or archived and its story count, a change still only on its `feat/*` branch or
   in its worktree as `in progress (branch …)`, and the notes at the end.
2. A folder that records neither `merged:` nor `pr:` counts open. If the user says it is merged, ask
   for the PR number and record `pr: <n>` (a GitLab MR: `pr: "!<n>"`) in that folder's `.change.yaml`
   (edit protocol). `status` then finds the merge commit on the development branch: `… (#n)` for a PR,
   `… (!n)` or a `See merge request <path>!n` body line for an MR.
3. End with **Changed since last status**: `git log --date=short --format='%ad %h %s' -- docs/phases/ docs/changes/`
   since the last status shown in this conversation, else its last 10 entries.
4. Name at most one next step: the first open epic, with `/spec.roadmap epics <phase>` for its ready
   check, or `/spec.roadmap phase` when there is no phase and the user wants one.
