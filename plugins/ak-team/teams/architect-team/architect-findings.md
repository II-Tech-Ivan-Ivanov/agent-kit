# Per-architect findings file

Architects write this final per-area file directly (`/tech.audit` replaces the Focus line with `> **Date**: [DD_MM_YYYY]` and adds the `{#finding-<seat>-N}` heading anchor). File names are the seat's `outputs` in `team.json` (defaults: infra → `architecture-infrastructure.md`, quality → `code-quality-security.md`, perf → `performance-scalability.md`, refactoring → `refactoring-reuse.md`).

Report ALL genuine findings — no minimum quota, no padding. If an area is clean, state so with evidence (list the files reviewed and the patterns checked). Never invent nits to hit a number.

Current State describes or quotes the actual code, never a hypothesis. A Recommendation is specific enough for a developer to act on without re-investigating.

```markdown
# [Area] Findings

> **Architect**: <seat>
> **Focus**: [area-specific focus line]

## Findings

### Finding 1: [Title]

- **Location**: `[path:line]` or `[path:start-end]`, the path from the repository root (several: comma-separated)
- **Current State**: [what exists now — with code snippets if relevant]
- **Evidence**: `[one line copied verbatim from a cited file]` (a line holding a backtick goes in double backticks, a space inside each: `` a `b` ``)
- **Issue**: [what's wrong or could be improved]
- **Recommendation**: [specific actionable fix]
- **Rejected**: [optional: `<alternative> — <why>` for each alternative the recommendation weighed, `;`-separated; omit the line when none]
- **Severity**: [critical / high / medium / low]

[...repeat for ALL findings — preserve FULL detail, code snippets, file paths, line numbers...]

## Needs Validation

[security-pass `needs_validation` items, each with the exact owner check — omit the section when empty. An open item names its decider (stage + role). A live-database fact you cannot read goes here as read-only SQL for the lead.]

## Summary

[3–5 lines: findings count by severity, top 3 findings by title, overall health — the orchestrator builds the overview from this]
```
