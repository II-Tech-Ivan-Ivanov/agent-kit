#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a startup with founder-led sales, its dated metrics and a runway result
# with its command line, for a board on hiring a sales lead.
set -euo pipefail
git init -q -b main .
mkdir -p .agent-kit docs/business/record
cat >.agent-kit/product.md <<'MD'
# Product

A monthly spare-parts box for independent e-bike repair shops in German cities, restocked from each shop's usage.
Two founders; the CEO sells, the CTO builds the restock app.
MD
cat >docs/business/record/company.md <<'MD'
# Company

## Venture

A monthly spare-parts box for independent e-bike repair shops; what the product is: `.agent-kit/product.md`.

## Stage

Paid pilot in Berlin and Hamburg; all sales founder-led · 2026-11-30 · the founder

## Metrics

- MRR: 8400 EUR · 2026-11-30 · billing export `raw/2026-11-30-billing-export.csv`
- Paying shops: 42 · 2026-11-30 · billing export `raw/2026-11-30-billing-export.csv`
- New shops in November: 9, all from founder visits · 2026-11-30 · CRM export `raw/2026-11-30-crm.csv`
- Shops cancelled in November: 2 · 2026-11-30 · billing export `raw/2026-11-30-billing-export.csv`

## Runway

- 19 months, zero cash 2028-07 (`status` out_of_cash, net burn 21600 a month) · 2026-11-30 ·
  `ak-startup-numbers runway --cash 420000 --costs 30000 --revenue 8400 --start 2026-12`

## The ask

unknown

## History
MD
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
