# Business document templates

Read by `startup.doc`. Six templates, each one page. A section the record cannot fill is written
`unknown` or as `Assumption: <claim> — validate via <method>` (business-record rule 2), never left
out and never filled with a guess. Early-stage claims carry the label **Hypothesis**.

## one-pager

- **Purpose:** someone new (an adviser, a first hire, a partner) understands the venture in two
  minutes.
- **Not for:** raising money (a pitch), or what to build (`/spec.roadmap`).
- **Sections:** Problem · Who has it (and who is deliberately out) · What we do · Why now · Evidence
  so far (counted, from `record/insights.md`) · Where we are (stage, from `record/company.md`) · The
  ask.
- **Done when:** a reader can say back the problem, the customer and the ask after one read, and
  every figure has a date and a source.

## problem-brief

- **Purpose:** agree on the problem before anyone builds a solution to it.
- **Not for:** requirements or stories (`/spec.roadmap req`), or a solution pitch.
- **Sections:** Problem (who, how often, what it costs them today) · Evidence (counted; what people
  did, not what they said) · Explicitly not serving · Proposed solution · What must be true (each a
  **Hypothesis** with the test or idea file that checks it) · Out of scope.
- **Done when:** the Problem section still stands with the solution deleted, and every hypothesis
  names its test.

## product-strategy

- **Purpose:** the few choices the product makes for the next 6 to 18 months, and what each gives up.
- **Not for:** a dated roadmap (`/spec.roadmap`), a feature list, or a vision statement.
- **Sections:** Target customer and explicitly not serving · Problem · Approach · Trade-offs, a
  table `We choose | Over | Because` · What must be true (labelled hypotheses) · Can't / won't (what a
  rival in the category cannot or will not copy: the whole set of choices, not one feature) · Success
  metric with its counter-signal.
- **Done when:** every trade-off names the option it rejects, the choices hold together (none
  undoes another), and the can't / won't answer is about the set, not a single feature.

## value-proposition

- **Purpose:** what one customer segment gets, in its own words, and the proof for each claim.
- **Not for:** taglines, ads or voice (`/startup.brand`); a list of features.
- **Sections:** Segment · Their pain in their words (quoted from `record/insights.md`) · The gain
  they want · Our offer · Proof per claim (source and date, or `Assumption`) · Unlike `<category>`
  (a category, never a rival's name).
- **Done when:** every claim has proof or is marked an assumption, and no sentence would read the
  same for a rival.

## press-release (optional)

- **Purpose:** a working-backwards test: write the launch-day announcement before building, to see
  whether the benefit is clear and worth it. It is never published.
- **Not for:** a real announcement (`/startup.launch` drafts, which the user sends).
- **Sections:** Headline (one benefit) · Subhead (who it is for, what changes for them) · The problem
  · The solution · A customer quote, marked `invented for this test` · How to start · Internal FAQ (the
  hardest questions: cost, what would make it fail, what it does not do).
- **Done when:** the headline is a benefit a customer would repeat back, and the FAQ answers the
  hardest question plainly. A release that cannot be written convincingly is the finding: say so.

## investor-update

- **Purpose:** the monthly note to the people who already invested: what moved, what went wrong,
  what you need from them.
- **Not for:** raising a round (a pitch), anything published, or valuation, dilution or round terms
  (business-record rule 6: list those as questions for a lawyer or accountant).
- **Sections:** Month (`YYYY-MM`) and the one-line headline · Metrics (each line from
  `record/company.md` `## Metrics` with its date and source, and the change since the last update when
  the record holds it) · Runway (the `## Runway` line: months, zero-cash month and its exact
  `ak-startup-numbers runway` command line; missing or older than the month → `unknown`, run
  `/startup.numbers runway` first) · Highlights · Lowlights (what missed or went wrong, and what you do
  about it) · Asks (each one thing a reader can do this month: an intro by role and company type, a
  hire, one question).
- **Done when:** every metric and the runway carry a date and a source, at least one lowlight is
  named, and every ask says who could help with what.

## Grading (check)

Per section of the template:

- **strong**: specific (a who, a number, a date), sourced, and true of this venture only.
- **adequate**: present and specific, but a claim lacks its source or one part of the section is
  missing.
- **thin**: vague words ("users", "many", "easy", "best"), no evidence, or it repeats another
  section.
- **missing**: not there.

Then the Done-when line: met or not, and why. A rule break (a named rival, personal data, a figure
with no date or source, legal or valuation maths) is listed apart from the grades; personal data is
named by kind, never quoted.
