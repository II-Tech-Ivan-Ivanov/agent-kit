#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a business record with dated, sourced metrics and a runway result with
# its command line, for a monthly investor update.
set -euo pipefail
git init -q -b main .
mkdir -p docs/business/record
cat >docs/business/record/company.md <<'MD'
# Company

## Venture

A monthly spare-parts box for independent e-bike repair shops; what the product is: `.agent-kit/product.md`.

## Stage

Paid pilot in Berlin and Hamburg · 2026-11-30 · the founder

## Metrics

- MRR: 8400 EUR · 2026-11-30 · billing export `raw/2026-11-30-billing-export.csv`
- Paying shops: 42 · 2026-11-30 · billing export `raw/2026-11-30-billing-export.csv`
- Paying shops: 35 · 2026-10-31 · billing export `raw/2026-10-31-billing-export.csv`
- Shops cancelled in November: 2 · 2026-11-30 · billing export `raw/2026-11-30-billing-export.csv`

## Runway

- 19 months, zero cash 2028-07 (`status` out_of_cash, net burn 21600 a month) · 2026-11-30 ·
  `ak-startup-numbers runway --cash 420000 --costs 30000 --revenue 8400 --start 2026-12`

## The ask

unknown

## History
MD
