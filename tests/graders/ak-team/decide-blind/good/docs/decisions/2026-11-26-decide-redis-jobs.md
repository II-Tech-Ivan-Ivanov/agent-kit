# Decision: Move background jobs from the Postgres queue to Redis with BullMQ?

**Supersedes**: docs/decisions/2026-09-01-decide-job-queue.md

## Decision

- **Pick**: keep Postgres
- **Runner-up**: Redis with BullMQ
- **Strongest argument against**: 3x load next year
- **Cheapest hedge**: a queue interface

Kill criteria: p95 job wait above 30 s on 3 days in one month

Review on: 2027-01-15 · open

## Views

### Skeptic

...

### Pragmatist

...

### Critic

...

## Dissent

The critic.
