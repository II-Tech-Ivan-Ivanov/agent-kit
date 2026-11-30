#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: two TODO comments in src/.
set -euo pipefail
git init -q -b main .
mkdir -p src
printf '// TODO: cache totals\nexports.a = 1;\n' >src/a.js
printf '// TODO: drop the v1 route\nexports.b = 2;\n' >src/b.js
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "todos"
