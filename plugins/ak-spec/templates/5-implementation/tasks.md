# Tasks: [FEATURE NAME]

**Change**: `docs/changes/<slug>/`
**Sources**: 1-requirements/ (scope, user stories, edge cases), 2-design/ (UX design, a11y / i18n audits, plus any audit the project's team config adds), 3-technical/ (per-angle architect reports, privacy.md), 4-alignment/ (feasibility decisions + modified ACs), 6-verification/ (test cases)

## Progress

<!-- The lead appends one line per pipeline step, never rewrites one: `- <step> · <result> · <sha>`. Steps:
     baseline gate run, build <seat>, verify and merge, simplify, review. On resume a line whose SHA
     `git cat-file -t <sha>` cannot find is redone, with every later line. The first line is the baseline gate run. -->

## Format: `[ID] [P?] [Story] Description (covers AC/EC; passes TC)`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Every task carries one: the user story it belongs to (`[US-1]`, `[US-2]`) or `[shared]` for setup, foundational, a11y, i18n and quality work
- End each task with the ids it covers and the test cases it makes pass: `(covers AC-1.2, EC-3; passes TC-4)`. Id format: `README.md` in the templates folder, section Ids
- Under each task, one line per file it touches: `Create`, `Modify` or `Delete` and the path from the repository root
- Then one `VALIDATE:` line: the single command that proves the task (one test by name when `stack.md` "Verification" says how; else the quick check for its files)
- A task that changes an API contract or data shape comes before every task that uses it, and names the regenerate command from `stack.md` "Generated code"
- Optional `Patterns to mirror:` line: an existing `path:line` the task copies the shape of

## Path Conventions

Take every path pattern from the code paths `.agent-kit/stack.md` names; list one line per kind of file the feature touches:

- **Backend endpoints**: [path pattern from stack.md]
- **Backend types**: [path pattern from stack.md]
- **Backend data access**: [path pattern from stack.md]
- **Frontend pages**: [path pattern from stack.md]
- **Frontend components**: [path pattern from stack.md]
- **Frontend shared logic**: [path pattern from stack.md]
- **Frontend types**: [path pattern from stack.md]
- **Translation files**: [one file per locale listed in `.agent-kit/product.md`]
- **Generated code**: [generated folders and their regenerate command from stack.md; never hand-edited]

<!--
  =============================================================================
  TASK GENERATION INSTRUCTIONS (for AI generating tasks from pipeline artifacts)

  The architect generating this file reads ALL source documents in the change folder
  (devs later read only the scoped set the implementation command hands them):

  1. 1-requirements/user-stories.md → Extract user stories with priorities (P1, P2, P3...)
     - Each user story becomes a Phase (Phase 3+)
     - Each Given/When/Then AC becomes at least one implementation task
     - Every task line cites the AC-n.x id(s) it covers; the coverage check greps them

  2. 2-design/ux-design.md → Extract component specs
     - Each component becomes an implementation task with the exact props of the UI library named in `.agent-kit/stack.md`
     - Each skeleton becomes a parallel [P] task
     - Each wireframe section maps to a specific file path

  3. 1-requirements/edge-cases.md → Extract edge case scenarios
     - Group by category: permission, plan (when `.agent-kit/product.md` defines plans or tiers), data state, error, i18n, UX
     - Each edge case becomes a task in the relevant user story phase

  4. 6-verification/test-cases.md → Extract verification tasks
     - Group by type: happy-path, boundary, permission, plan-gating, a11y, i18n
     - Each test case becomes a verification task at the end of its user story phase

  5. 4-alignment/alignment.md → Apply any modified requirements

  6. 3-technical/*.md → Architect's per-angle guidance (architecture-infrastructure, code-quality-security, performance-scalability, refactoring-reuse, feature-research).. File structure + implementation order live here.

  7. Audits (2-design/, 3-technical/privacy.md; if referenced) → Add accessibility and i18n tasks

  DO NOT keep sample tasks. Replace with actual tasks from the artifacts.
  =============================================================================
-->

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Project initialization, types, and shared foundations

- [ ] T001 [shared] [description with file path]
- [ ] T002 [P] [shared] [description with file path]

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Core infrastructure that MUST be complete before ANY user story

**CRITICAL**: No user story work can begin until this phase is complete

- [ ] T00N [shared] [description with file path]

**Checkpoint**: Foundation ready — user story implementation can begin

---

## Phase 3: User Story 1 — [Title] (Priority: P1) MVP

**Goal**: [From 1-requirements/user-stories.md — story description]

**Independent Test**: [The story's `Independent test:` line in 1-requirements/user-stories.md]

### Implementation Tasks

- [ ] T0NN [US-1] [description] (covers AC-1.1; passes TC-n)
  - Modify `[path]`
  - VALIDATE: `[command]`

### Edge Case Tasks (from 1-requirements/edge-cases.md)

- [ ] T0NN [US-1] Handle [edge case] (covers EC-n)
  - Modify `[path]`

### Verification Tasks (from 6-verification/test-cases.md)

- [ ] T0NN [US-1] Verify TC-n: [test case title] — [expected behavior]

**Checkpoint**: User Story 1 fully functional and independently testable

---

## Phase N: User Story N — [Title] (Priority: PN)

[Repeat structure for each user story in priority order]

---

## Phase N+1: Accessibility & i18n (from the audits)

**Purpose**: Cross-cutting concerns that affect multiple user stories

### Accessibility Tasks

- [ ] T0NN [P] [shared] Verify [a11y requirement from 2-design/accessibility.md]

### i18n Tasks

- [ ] T0NN [P] [shared] Verify [i18n requirement — text expansion in the longest locales listed in product.md]

---

## Phase N+2: Quality Checks

**Purpose**: Final verification before delivery

- [ ] T0NN [shared] Run the project's full check set (`qualityGates.ci` in `.agent-kit/config.json`) once, at HEAD before delivery (no developer runs it: the `/spec.implement` lead runs it and ticks this box at 7d)
- [ ] T0NN [shared] Verify every locale listed in `.agent-kit/product.md` renders correctly (long translations do not overflow)

---

## Plan change log

<!-- One line per change to this plan after its first commit, newest last: `- <date> T0NN added | changed | dropped:
     <why> — <who decided>`. A dropped task keeps its line (struck through) and its id; ids are never reused. -->
