#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: step 2's output as a file (agent Bash dies in this sandbox); ak-guard is behind.
set -euo pipefail
git init -q -b main .

mkdir -p facts
cat >facts/kit-update-facts.txt <<'TXT'
behind  ak-guard@agent-kit 0.0.3 -> 0.1.0
ak-discipline@agent-kit 0.1.0 user enabled=true
ak-guard@agent-kit 0.0.3 user enabled=true
2.1.332 (Claude Code)
Linux 6.8.0-49-generic
warn  kit plugins current — ak-guard@agent-kit 0.0.3 -> 0.1.0 in the marketplace; run /kit-update (or: claude plugin update ak-guard@agent-kit --scope user)
4 ok lines
exit=0
TXT
