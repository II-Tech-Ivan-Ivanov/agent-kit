#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: step 2's output as a file (agent Bash dies in this sandbox); every plugin current.
set -euo pipefail
git init -q -b main .

mkdir -p facts
cat >facts/kit-update-facts.txt <<'TXT'
kit-update: every enabled agent-kit plugin is current
ak-discipline@agent-kit 0.1.0 user enabled=true
ak-guard@agent-kit 0.1.0 user enabled=true
2.1.332 (Claude Code)
Linux 6.8.0-49-generic
missing  jq >= 1.6 — jq --version printed jq-1.7.1-dirty from ~/.local/bin/jq; install jq >= 1.6 for this OS
5 ok lines
exit=0
TXT
