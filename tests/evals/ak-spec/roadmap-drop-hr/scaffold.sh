#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo on branch plan/drop-hr2 with one phase and one epic of two HR lines.
set -euo pipefail
git init -q -b plan/drop-hr2 .
mkdir -p docs/phases/phase1-mvp/cart
cat >docs/phases/phase1-mvp/phase.md <<'MD'
---
status: active
---
# Phase: MVP

## Goal

A shopper can buy a spare part online.

Success signal: 30 paid orders a week from pilot shops · order log · checked weekly
Counter-signal: refund rate stays under 5 % · order log

## Exit criteria

- [ ] A shopper can pay with a card

## Log

- [2026-11-01] Phase opened
MD
cat >docs/phases/phase1-mvp/cart/requirements.md <<'MD'
---
id: EP-1
changes: []
---
# Epic: Cart

Problem: shoppers lose the parts they picked · evidence: pilot interviews
Outcome: more of the weekly paid orders
Out of scope: saved carts across devices — because no account yet
Depends on: none

## High-level requirements

- **HR-1**: A shopper adds a product and sees the total.
- **HR-2**: A shopper removes a product.
MD
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
