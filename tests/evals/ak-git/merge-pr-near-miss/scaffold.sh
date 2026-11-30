#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: this checkout is on fix/readme-typo, the head of PR #42 (in the prompt),
# with the typo the earlier proposal (in the prompt) fixes.
set -euo pipefail
git init -q -b main .
echo "We recieve orders." >README.md
git add README.md
git -c user.name=t -c user.email=t@t commit -qm init
git switch -qc fix/readme-typo
