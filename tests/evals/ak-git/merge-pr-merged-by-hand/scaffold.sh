#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a repo on main; PR #42 (head docs/readme-typo) was merged by hand, its state
# is given in the prompt (no forge in the sandbox).
set -euo pipefail
git init -q -b main .
echo "We receive orders daily." >README.md
git add README.md
git -c user.name=t -c user.email=t@t commit -qm "docs(readme): say orders arrive daily (#42)"
