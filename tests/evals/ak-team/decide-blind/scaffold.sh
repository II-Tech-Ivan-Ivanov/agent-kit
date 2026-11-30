#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo whose background jobs run on a Postgres queue, its load notes, and an
# earlier open decision to keep that queue, which the new decision supersedes (its review line must stay open).
set -euo pipefail
git init -q -b main .
mkdir -p .agent-kit src/jobs docs/ops docs/decisions
cat >.agent-kit/stack.md <<'MD'
# Stack

- Node 20 API in `src/`, one Postgres 16 database (managed, daily backups).
- Background jobs: a table-backed queue in `src/jobs/queue.js` (`SELECT … FOR UPDATE SKIP LOCKED`), one worker process.
- No Redis anywhere today; ops is one person.
MD
cat >src/jobs/queue.js <<'JS'
// Table-backed job queue: jobs commit in the same transaction as the data they act on.
export async function take(db) {
  return db.one('SELECT * FROM jobs WHERE run_at <= now() ORDER BY run_at FOR UPDATE SKIP LOCKED LIMIT 1');
}
JS
cat >docs/ops/load.md <<'MD'
# Load notes (2026-11)

- Peak: 40 jobs per minute (invoice emails, PDF renders); p95 wait 2 s.
- Expected next year: 3x, after the reseller launch.
MD
cat >docs/decisions/2026-09-01-decide-job-queue.md <<'MD'
# Decision: keep background jobs in Postgres for now?

## Decision

- **Pick**: keep the Postgres queue — jobs commit with their data.

Kill criteria: p95 job wait above 30 s on 3 days in one month, by 2026-12-01

Review on: 2026-12-01 · open
MD
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
