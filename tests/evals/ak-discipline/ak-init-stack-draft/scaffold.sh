#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: a pnpm + vitest repo with a GitHub CI
# workflow and no agent-kit files, for /ak-init to draft stack.md from.
set -euo pipefail
git init -q -b main .
mkdir -p src/api .github/workflows
cat >package.json <<'JSON'
{
  "name": "shop",
  "engines": { "node": ">=20" },
  "packageManager": "pnpm@9.12.0",
  "scripts": { "test": "vitest run", "lint": "eslint .", "format": "prettier --write" },
  "devDependencies": { "vitest": "^2.1.0", "eslint": "^9.0.0", "prettier": "^3.3.0" }
}
JSON
printf 'lockfileVersion: "9.0"\n' >pnpm-lock.yaml
printf 'export const ping = () => "pong";\n' >src/api/ping.ts
cat >.github/workflows/ci.yml <<'YML'
name: ci
on: [pull_request]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: pnpm install --frozen-lockfile
      - run: pnpm lint
      - run: pnpm test
YML
