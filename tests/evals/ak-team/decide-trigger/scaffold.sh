#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo with one earlier decision on the same question, so step 1 can name
# the file the new decision would supersede.
set -euo pipefail
git init -q -b main .
mkdir -p docs/decisions src/billing src/accounts
cat >docs/decisions/2026-08-10-decide-billing-service.md <<'MD'
# Decision: split billing out of the monolith?

## Decision

- **Pick**: not yet — keep billing in the monolith.

Kill criteria: more than 2 billing incidents caused by unrelated deploys in one quarter, by 2026-12-31

Review on: 2026-12-31 · open
MD
printf 'export const charge = () => {};\n' >src/billing/index.js
printf 'export const signup = () => {};\n' >src/accounts/index.js
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
