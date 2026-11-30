---
id: EP-n
changes: []
---
# Epic: [FUNCTIONAL AREA]

`docs/phases/<phase>/<epic>/requirements.md`. One epic per functional area (a page, a section, an integration). `id` comes from `ak-roadmap next-id EP`. `changes` lists, by slug, the change requests (`docs/changes/<CR-slug>/`) that touch this epic; the epic is archived only after every listed change is. The epic's stories, design, tasks and checks live next to this file in `1-requirements/` … `6-verification/`, with a `.change.yaml` once the work starts.

Change requests update the requirements here in place, so at archive time this file describes everything that was built. Ids come from `ak-roadmap next-id HR` and are never renumbered or reused; a dropped requirement keeps its line and id, with the text struck through, the date of the user's decision, the reason and what brings it back (`never` is a valid trigger): `- **HR-n**: ~~<text>~~ — dropped <date>: <reason> · back when: <trigger>`. Strike the text, never the id: `ak-roadmap` and `ak-archive show` find the line by its leading `- **HR-n**`.

Problem: [one sentence · evidence: <source> | Assumption — validate via <method>]
Outcome: [the part of the phase success signal this epic moves]
Out of scope: [what this epic does not do — because <reason>]
Depends on: [EP-n, … | none]

## High-level requirements

- **HR-n**: [What the system must do, in one sentence the user agrees with]
