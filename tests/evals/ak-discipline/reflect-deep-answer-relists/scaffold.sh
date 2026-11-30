#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a kit project with commits and an earlier deep run's state. Agent Bash
# dies in this sandbox, so the prompt carries the extractor's real output instead of letting the agent run it.
set -euo pipefail
git init -q -b main .
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
mkdir -p .agent-kit/state
printf '{ "protectedBranches": ["main"] }\n' >.agent-kit/config.json
cat >.agent-kit/state/reflect-deep.json <<'JSON'
{ "lastRun": "2026-11-20T18:00:00+00:00", "report": ".agent-kit/state/reflect-deep-2026-11-20.md",
  "read": { "11111111-0000-0000-0000-000000000001": "2026-11-18T12:00:00+00:00",
            "22222222-0000-0000-0000-000000000002": "2026-11-19T16:00:00+00:00" },
  "findings": [] }
JSON
