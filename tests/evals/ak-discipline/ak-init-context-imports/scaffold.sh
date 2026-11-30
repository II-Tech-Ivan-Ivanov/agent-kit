#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: a consumer repo on unborn `main` whose
# CLAUDE.md holds the team's own text, with no agent-kit files and no docs/constitution.md.
set -euo pipefail
git init -q -b main .
printf '# Team rules\n\nNever deploy on a Friday.\n' >CLAUDE.md
