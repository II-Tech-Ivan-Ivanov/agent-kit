#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a GitHub-origin repo whose config names the code-health workflow (the prompt
# hands over Step 0's output; the origin names no real repository, so a dispatch that runs fails harmlessly).
set -euo pipefail
git init -q -b main .
git remote add origin git@github.com:example-invalid/shop.git
mkdir -p .agent-kit
echo '{"git": {"codeHealthWorkflow": "code-health.yml"}}' >.agent-kit/config.json
git add .agent-kit/config.json
git -c user.name=t -c user.email=t@t commit -qm init
