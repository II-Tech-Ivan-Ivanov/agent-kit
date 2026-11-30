#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: one CI gate in the project profile.
set -euo pipefail
git init -q -b feat/x .
mkdir -p .agent-kit
printf '{"protectedBranches": ["main"], "qualityGates": {"ci": [{"name": "unit", "run": "true"}]}}\n' >.agent-kit/config.json
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "profile"
