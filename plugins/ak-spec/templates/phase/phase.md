---
status: draft
---
# Phase: [PHASE NAME]

`docs/phases/<phase>/phase.md`. Status `draft`, `active` or `closed`. One folder per epic sits next to this file. `ak-archive phase <phase>` adds `archived: <date>` to the front matter.

Phase 0, written from the code by `/spec.from-code` (`docs/phases/phase0-current-system/`), adds two front matter keys: `source: code` and `read-at: <full sha>` (the commit the code was read at). It records how the system works today and plans nothing: status `closed`, no signals, exit criteria or assumptions. `ak-roadmap status` shows its epics `documented @ <sha>`, `ak-roadmap check` reports no open work or GAP in it, and `ak-archive` refuses it and its epics.

## Goal

[One paragraph: what the phase delivers, and for whom.]

Success signal: [what changes for whom · number · how it is observed · when it is checked]
Counter-signal: [what must not get worse · number · how it is observed]

## Exit criteria

Every box is ticked before the phase can be archived. An unticked box counts as open work for `ak-roadmap check`.

- [ ] [A criterion the user can check, e.g. "a shopper can pay with a card"]

## Assumptions

At most five load-bearing beliefs, each accepted by the user. A kill line with a date becomes a decision file in `docs/decisions/`, and the line names that file.

- Fails if [the belief is wrong] · kill: [threshold] · test: [cheapest test]

## Log

Dated decisions, newest last: phase opened, items moved to the next phase, items dropped by the user. A moved or dropped item keeps its reason and what brings it back (`never` is a valid trigger).

- [YYYY-MM-DD] Phase opened
- [YYYY-MM-DD] Moved|Dropped <id>: <reason> · back when: <trigger>
