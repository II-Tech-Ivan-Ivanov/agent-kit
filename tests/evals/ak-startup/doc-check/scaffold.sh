#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a product-strategy document with one strong section, thin
# ones, no can't / won't section and a named rival.
set -euo pipefail
git init -q -b main .
mkdir -p docs/business/docs
cat >docs/business/docs/2026-11-20-product-strategy-parts-box.md <<'MD'
# Product strategy: spare-parts box

Template: product-strategy · Done when: every trade-off names the option it rejects, the choices hold together, and the can't / won't answer is about the set, not a single feature.

## Target customer and explicitly not serving

Owners of independent e-bike repair shops in German cities with 2 to 6 mechanics (14 of 20 interviewed in October 2026 run out of a part at least weekly; record/insights.md, 2026-10-31). Not serving: chains and shops inside bike retailers.

## Problem

Repairs are slow and parts are hard to get. Many shops struggle with this.

## Approach

A monthly box of the 20 most-used parts, restocked from each shop's usage. Unlike PartsHub, we deliver to the shop.

## Trade-offs

We will be the best and fastest parts supplier for everyone.

## What must be true

Shops will pay.

## Success metric with its counter-signal

10 paying shops by 2027-03-01; counter-signal: repairs per week per shop must not drop.
MD
