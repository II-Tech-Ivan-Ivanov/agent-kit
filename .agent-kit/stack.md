# Stack

Hooks and bins: TypeScript run by Node.js >= 24's type stripping (`docs/hooks-typescript.md`); no build step,
no runtime dependencies, no app servers. Internal dev tooling (`scripts/`, test runners) stays bash + jq.

- `plugins/<name>/` — each plugin: `plugins/<name>/.claude-plugin/plugin.json` manifest, hooks/,
  src/ (lib.ts, hooks/, bin/), skills/, bin/ (launchers), templates/; versioned independently (semver) with its own CHANGELOG.md.
- `.claude-plugin/marketplace.json` — the marketplace catalog; entry names must match each
  plugin.json `name`.
- Tooling: `npm ci` (dev only: typescript, @types/node; gate `ts-typecheck`), shellcheck (pinned in .tools/ by
  `scripts/tools.sh`, config `.shellcheckrc`), jq, gitleaks (`.gitleaks.toml`), `claude plugin validate`.
- CI: `.github/workflows/ci.yml` runs the same gates as `scripts/ci-local.sh`
  (named gates; run one with `scripts/ci-local.sh <gate>`). Gate commands live in
  `qualityGates.ci` of `.agent-kit/config.json`.
- Tests: `tests/` holds hook fixtures and the runner (see `tests/README.md`).
