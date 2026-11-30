#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a kit project with commits. Agent Bash dies in this sandbox, so the
# prompt carries the extractor's real output instead of letting the agent run it.
set -euo pipefail
git init -q -b main .
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
mkdir -p .agent-kit
printf '{ "protectedBranches": ["main"] }\n' >.agent-kit/config.json
