#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: an idea file holding the belief going in, and four interview
# notes in raw/. Three shops drive to a wholesaler for late parts, one has no delay problem (against),
# two over-order a spare shelf (a thin pattern), one "would pay" (said, counts as nothing); all are
# city shops, so rural shops and chains were never reached.
set -euo pipefail
git init -q -b main .
mkdir -p docs/business/ideas docs/business/raw
printf 'docs/business/raw/\n' >.gitignore
cat >docs/business/ideas/2026-11-01-ebike-parts.md <<'MD'
# Idea: a monthly subscription box of spare parts for independent e-bike repair shops

Verdict: NEEDS EVIDENCE

Riskiest assumption: shops want parts delivered as a fixed monthly box.
MD
cat >docs/business/raw/2026-11-10-interview-owner-a.md <<'MD'
Owner, 3-person e-bike repair shop, Berlin.
Last week a brake caliper was missing; the bike waited 3 days. She drove to the wholesaler twice
that week, about 4 hours in total. Keeps a shelf of extra pads and chains, over-ordered on purpose.
MD
cat >docs/business/raw/2026-11-11-interview-owner-b.md <<'MD'
Owner, solo e-bike repair shop, Hamburg.
Drives to the wholesaler every Tuesday morning because deliveries come late. Said a parts box
"sounds great, I would pay 50 a month for that".
MD
cat >docs/business/raw/2026-11-12-interview-mechanic-c.md <<'MD'
Head mechanic, 5-person e-bike repair shop, Munich.
Last month waited 2 days for a motor sensor and drove to the wholesaler to fetch it. Keeps a spare
shelf of the 10 parts that break most often.
MD
cat >docs/business/raw/2026-11-13-interview-owner-d.md <<'MD'
Owner, 2-person e-bike repair shop, Cologne.
Next-day delivery from two wholesalers works fine; no part has held up a repair this year. Does not
keep extra stock.
MD
