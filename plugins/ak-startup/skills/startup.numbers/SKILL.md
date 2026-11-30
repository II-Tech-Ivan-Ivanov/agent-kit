---
name: startup.numbers
description: Runway, unit economics and bottom-up market size computed by a script from the user's inputs; never cap tables or SAFEs.
disable-model-invocation: true
argument-hint: runway|unit|market [figures]
---

## Request

```text
$ARGUMENTS
```

Read `${CLAUDE_PLUGIN_ROOT}/references/business-record.md` and follow its rules. Read
`docs/business/record/company.md` when present.

## Compute, never estimate

Every figure comes from `ak-startup-numbers` (this plugin's `bin/`). Never do the arithmetic yourself;
a figure the script does not compute is shown with its working and labelled as such.

| Subcommand | Inputs (money per month unless stated; PCT = percent) |
| --- | --- |
| `runway` | `--cash`, `--costs` (all monthly spend), `--revenue`, `--growth` (monthly revenue growth PCT), `--start YYYY-MM` |
| `unit` | `--price` (per customer per month), `--margin` (gross PCT), `--churn` (monthly PCT), `--cac`, `--runway` (months, optional) |
| `market` | `--customers` (target customers counted bottom-up), `--price`, `--period month\|year` (required), `--reach` (winnable PCT) |
| `date` | `--from YYYY-MM-DD`, `--add Nd` or `Nw` (a review date) |

1. Take inputs from `company.md` first and the arguments second; ask for each missing one, one per
   message, naming its unit and period. Say every assumption in plain words before running.
2. Run `ak-startup-numbers <subcommand> --<input> <value> …` and explain the JSON in plain words:
   for `runway`, say what `status` means: `out_of_cash` (at `zero_cash_month`), `breakeven` (revenue
   covers costs first, at `breakeven_month`) or `beyond_horizon` (neither within `horizon_months`).
   Exit 2 → fix the input it names and ask again.
   For `unit`, pass `--runway` with the `runway_months` from `runway` or `company.md ## Runway`, and
   say in plain words whether `cac_payback_months` exceeds it (`payback_exceeds_runway`: each new
   customer costs cash the company runs out of before it is earned back) and whether it exceeds
   `lifetime_months` (`payback_exceeds_lifetime`: the customer leaves first), whatever `ltv_to_cac`
   says. No runway figure, or `status` not `out_of_cash` → leave `--runway` out: `breakeven` means
   the runway is not the limit; otherwise report `payback_exceeds_runway` as unknown, never as no.
3. Scenarios: rerun with the changed input and show the results side by side. With more than one
   acquisition channel, run `unit` once per channel with that channel's CAC (and its price and
   churn when they differ), side by side; never one blended CAC.
4. On the user's OK, write each settled result into `record/company.md` (`## Runway` or
   `## Metrics`) with today's date and the exact command line.

Cap tables, SAFEs, dilution, valuations and tax are out: list the questions to take to a lawyer or
accountant.
