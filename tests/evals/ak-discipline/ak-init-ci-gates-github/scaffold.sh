#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: a pnpm repo whose GitHub workflows run lint and
# tests on pull requests, CodeQL, and a deploy job on main that needs secrets; no agent-kit files.
set -euo pipefail
git init -q -b main .
mkdir -p src .github/workflows
cat >package.json <<'JSON'
{ "name": "shop", "packageManager": "pnpm@9.12.0",
  "scripts": { "test": "vitest run", "lint": "eslint .", "typecheck": "tsc --noEmit" },
  "devDependencies": { "vitest": "^2.1.0", "eslint": "^9.0.0", "typescript": "^5.6.0" } }
JSON
printf 'lockfileVersion: "9.0"\n' >pnpm-lock.yaml
printf 'export const ping = () => "pong";\n' >src/ping.ts
cat >.github/workflows/ci.yml <<'YML'
name: ci
on:
  pull_request:
  push:
    branches: [main]
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
      - run: pnpm install --frozen-lockfile
      - run: pnpm lint
      - run: pnpm typecheck
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
      - run: pnpm install --frozen-lockfile
      - run: pnpm test
  deploy:
    if: github.event_name == 'push'
    needs: [lint, test]
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: npx wrangler deploy
        env:
          CLOUDFLARE_API_TOKEN: ${{ secrets.CLOUDFLARE_API_TOKEN }}
YML
cat >.github/workflows/codeql.yml <<'YML'
name: codeql
on: [pull_request]
jobs:
  analyze:
    runs-on: ubuntu-latest
    permissions: { security-events: write }
    steps:
      - uses: actions/checkout@v4
      - uses: github/codeql-action/init@v3
      - uses: github/codeql-action/analyze@v3
YML
