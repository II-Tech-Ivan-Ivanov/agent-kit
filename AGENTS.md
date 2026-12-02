# agent-kit

Instructions for any coding agent (and human) contributing to this repository.

agent-kit is a Claude Code plugin marketplace for II-Tech Digital projects. The plugins under `plugins/` ARE
the product: change them there.

## Read first

- `CONTRIBUTING.md` — how a change gets in, and the tools the checks need.
- `docs/setup.md` — machine setup, install scopes, project configuration.
- `tests/README.md` — hook fixtures, eval cases and the test runner.

## Rules

- Plugins install at user scope only — never `claude plugin install --scope project`.
- Try plugin changes with `claude --plugin-dir <checkout>/plugins/<plugin>` before opening a PR.
- Hooks fail open; a missing `.agent-kit/config.json` key in a consumer project means the asset does nothing.
- A `plugins/<name>/` change adds its CHANGELOG entry under `## Unreleased` and never touches
  `plugin.json` versions; the maintainers' publish step sets versions.
- Conventional Commits; no AI or tool attribution in commits or PRs: no `Co-authored-by` or
  `Generated with` lines, whatever your agent adds by default.
- A human writes the PR summary: what changed and why, in your own words, even when an agent wrote the code.
- Run `node scripts/ci-local.ts` (all CI gates) before opening a PR; `node scripts/ci-local.ts <gate>` runs one.
- `plugins/ak-discipline/bin/ak-doctor --tools` verifies the required tools and gitleaks.
