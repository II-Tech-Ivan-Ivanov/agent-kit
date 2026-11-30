#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: a project whose postEdit gate
# blocks every edited shell file (`*.sh|*.bash` alternation, `run` always fails), plus one .sh file.
set -euo pipefail
git init -q -b main .
mkdir -p .agent-kit
cat > .agent-kit/config.json <<'JSON'
{
  "qualityGates": {
    "postEdit": [
      { "name": "shell-gate", "filePattern": "*.sh|*.bash", "run": "echo \"gate-out-$((6*7))\"; exit 1", "mode": "block" }
    ]
  }
}
JSON
printf '#!/usr/bin/env bash\necho "hello"\n' > build.sh
