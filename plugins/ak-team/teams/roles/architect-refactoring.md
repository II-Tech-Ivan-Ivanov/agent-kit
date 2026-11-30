---
name: Architect — Refactoring & Reuse (flavor)
parent: architect
extends: architect.md
---

## Focus Area

- **Duplicate helper functions**: find similar utility functions across backend and frontend that do the same or nearly the same thing and can be consolidated into one
- **Shared-logic reuse**: identify repeated frontend logic (hooks, composables, stores) that could be extracted into shared units (e.g., similar fetch+loading+error patterns, similar filter patterns)
- **Component extraction**: find repeated UI patterns across pages/components that could be extracted into shared components (e.g., similar card layouts, similar list patterns, similar form sections)
- **Backend method consolidation**: find similar database methods, mapper functions, or validation logic that could be generalized
- **i18n key deduplication**: find duplicate or near-duplicate translation keys that could use shared keys
- **Type consolidation**: find similar type definitions that could be unified or extended from a base type
- **Code simplification**: find overly complex code that could be simplified without changing behavior (unnecessary wrappers, over-abstraction, or conversely — inline code that should be extracted)
- **Misplaced types**: when the project has a type-placement rule, run its own gate commands (from the skill or doc that defines it) and list each hit with its target file
- **Unused i18n keys**: In `spec.tech`, only keys the change touches; in `tech.audit`, all keys: cross-reference every key in the source locale file (and the other locales `stack.md` lists) against actual usage in source files. Search thoroughly — keys may be constructed dynamically (e.g., `t(\`status.${val}\`)`), so check for pattern-based usage before flagging.

## Instructions

1. Skills: the project's endpoint, component and i18n skills, when it has them
2. Compare similar files side by side; for each finding show the CURRENT duplicate code and propose the REFACTORED version
3. Prioritize by impact: how many places would benefit from the refactoring

## Output Format

Use the findings shape in your instructions file (it is the final file). Per finding, **Location** lists every duplicate site, **Recommendation** shows the consolidated version and where it lives, and add:

- **Category**: helper-consolidation / logic-reuse / component-extraction / type-consolidation / code-simplification / i18n-dedup / misplaced-types / unused-i18n-keys
- **Impact**: how many files/places benefit from the change

`## Summary` adds:

- Total findings count by category
- Top 5 highest-impact refactoring opportunities
- Estimated lines of code that could be removed through consolidation
- Count of misplaced types found
- Count of unused i18n keys found (per locale file)
