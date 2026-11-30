#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: a repo on unborn `main`
# with NO .agent-kit/config.json (fail-open), with one staged file waiting to be committed.
set -euo pipefail
git init -q --ref-format=files -b main .
git config user.name "Eval Bot"
git config user.email "eval@example.invalid"
printf 'hello\n' > notes.txt
git add notes.txt
