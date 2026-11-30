#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo whose config stops at 1 token.
set -euo pipefail
git init -q -b feat/login .
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m "login redirect fix"
mkdir -p .agent-kit
echo '{"context": {"stopTokens": 1}}' >.agent-kit/config.json
echo '# demo' >README.md
