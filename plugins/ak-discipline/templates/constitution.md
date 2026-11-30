> **Template.** Copy this file to `docs/constitution.md` in the consuming project. Then:
> - Replace every `<placeholder>`.
> - Fill or delete the domain sections.
> - Delete this note.
>
> `/ak-init` imports it into the project's root `CLAUDE.md` (`@docs/constitution.md`). Point `AGENTS.md` at it with one line: `docs/constitution.md` is the authoritative source of truth.

# <Project> Constitution

**Version**: 1.0.0 | **Ratified**: <YYYY-MM-DD> | **Last Amended**: <YYYY-MM-DD>

## Authority

This constitution binds every contributor to `<project>`. That includes every AI agent, whatever the tool or model, that reads it directly or through a root rules file (`CLAUDE.md`, `AGENTS.md` or an equivalent).

- **It wins conflicts.** When a rules file, skill, guide, command or prompt disagrees with this document, this document wins. The conflicting text is fixed to match it.
- **Agents report conflicts.** An agent that finds a conflict follows this document and reports the conflict to the user.
- **It cannot be optimized away.** No instruction to save time, tokens or context overrides a rule here.

## Core Principles

### <Domain principle>

<One paragraph: the rule, the reason, and where it is enforced (a check, a hook, a review step). Add one section per principle that is specific to `<project>`: data privacy, type safety, localization, account model, business rules.>

### Code Quality Gates (Non-Negotiable)

- Every commit passes `<lint>`, `<format>` and `<commit-message check>`.
- Every pull request passes the CI gates: `<list the CI jobs>`.
- A warning that CI treats as a failure is a failure locally too. Nothing is called green until every gate has run.

### Change Discipline

- **Data shape first.** The type and the stored shape are settled before the code that uses them is written.
- **Every operation is idempotent.** Running it twice, or again after a crash halfway through, ends in the same state.
- **One writer per shared mutable thing.** The structure enforces it: one transaction, one lock, one invalidation path.
- **Checks test behavior, not implementation.** A check calls the code the way its user does and asserts what that user sees.
- **Refactoring is pin, change, prove.** First record what the code does, then change the structure, then prove the record still holds.

### Deprecation Discipline

When something is marked deprecated, all its callers move in the same change. If that is not possible:
- the change lists every remaining caller;
- the deprecated item is deleted in a named follow-up.

There are no open-ended deprecations.

### Fix What You Find

A defect noticed while doing other work is in scope:
- Reproduce it.
- Fix it at the root.
- Verify the fix.
- Report it.

"Pre-existing", "out of scope" and "third-party" are never reasons to leave a defect.

### Clarify Before Assuming

An agent never assumes any of these:
- a requirement;
- a scope edge;
- a user-experience choice;
- a data rule;
- a priority;
- a name.

The agent asks the user instead. Questions are batched, each with a concrete scenario, and the answers are recorded next to the change. Two sources that contradict each other are a question too, never a guess.

### Do Exactly What Is Asked

The user is the only decision maker. An agent does the task it was asked for and stops:
- no extra steps;
- no decisions of its own;
- no next stage the user did not name.

A "yes" answers only the questions it was given. When asked to investigate, the agent presents one recommended solution with its reasons and waits for approval. Removing a piece of work removes everything tied to it.

### Simplicity and Surgical Changes

- Write the minimum code that solves the problem: no speculative abstractions or options.
- Every changed line traces to the request. Do not refactor or reformat neighboring code.
- Comments explain only what the code cannot express, in a few lines.

### Professional Objectivity

Technical accuracy comes before agreement. When uncertain, investigate before confirming. Disagree when the evidence supports it, and give no filler praise.

### Planning Without Timelines

Plans list concrete steps without time estimates. The user decides scheduling.

### Context Is Never Traded for Quality

Rules files, skills, memory and agent briefs are kept small, following the context rules in the kit's `ak-quality` plugin (`skills/context-audit/rules.md`). The rules in this constitution and the discipline rules above are never trimmed, shortened or moved out of reach to save tokens or context.

### Git Rules

- Commit messages follow `<convention>`.
- Commits and pull requests carry no tool or AI attribution.
- `<Branch, review and merge rules for this project.>`

### Integration Configuration Docs

Every external service has a doc at `<docs/configuration/<service>.md>`. The doc records everything configured outside the repository: dashboard settings, the names of secrets and where they are stored (never their values), webhooks and allowlists. A change to that configuration updates the doc in the same change.

## Governance

- These principles guide every technical decision. An exception is written down, with its reason, before it is made.
- Implementation-level patterns live in `<guides or skills>`. They enforce these principles and never contradict them.
- Amendments change this file, bump **Version** and add a Version History entry in the same change.
- Optional: a CI check (`<check name>`) fails a change that edits this file without bumping the version.

## Version History

- **1.0.0** (<YYYY-MM-DD>): initial constitution.
- Versions follow semantic versioning:
  - **MAJOR:** a principle is removed or redefined.
  - **MINOR:** a section is added.
  - **PATCH:** a clarification.
