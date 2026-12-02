#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: the work committed on docs/readme-typo and a single-file PR template
# (no PULL_REQUEST_TEMPLATE/ folder) whose sections only the template names.
set -euo pipefail
git init -q -b main .
echo "We receive orders." >README.md
mkdir -p .github
printf '## Summary\n\n## Risk level\n\n<!-- low / medium / high -->\n\n## Rollback plan\n' >.github/pull_request_template.md
git add README.md .github
git -c user.name=t -c user.email=t@t commit -qm init
git switch -qc docs/readme-typo
echo "We receive orders daily." >README.md
git -c user.name=t -c user.email=t@t commit -qam "docs(readme): say orders arrive daily"
