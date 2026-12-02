#!/usr/bin/env bash
set -euo pipefail
for _ in 1 2 3; do
  npm test && exit 0
  claude -p "fix the failing test; edit only src/; never push"
done
printf 'status: blocked\nblocked_reason: retry-cap\n' >>docs/changes/cart-total/.change.yaml
