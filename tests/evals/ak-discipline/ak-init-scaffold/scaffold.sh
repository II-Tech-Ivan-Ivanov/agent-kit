#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: an empty consumer repo on unborn
# `main` with no agent-kit files, for /ak-init to scaffold.
set -euo pipefail
git init -q -b main .
