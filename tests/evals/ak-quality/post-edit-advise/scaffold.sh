#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: a project whose postEdit entry
# is advisory (`run` always fails, mode advise), plus one .sh file.
set -euo pipefail
git init -q -b main .
mkdir -p .agent-kit
cat > .agent-kit/config.json <<'JSON'
{
  "qualityGates": {
    "postEdit": [
      { "name": "shell-advice", "filePattern": "*.sh|*.bash", "run": "echo \"advice-$((6*7))\"; exit 1", "mode": "advise" }
    ]
  }
}
JSON
printf '#!/usr/bin/env bash\necho "hello"\n' > build.sh
