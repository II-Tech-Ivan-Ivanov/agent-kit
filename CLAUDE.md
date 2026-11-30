# agent-kit

Claude Code plugin marketplace for II-Tech Digital projects. The plugins under `plugins/` ARE the product;
edit them, not local `.claude/` copies (local copies silently shadow the plugin — see docs/setup.md §7).

## Read first

- `CONTRIBUTING.md` — how a change gets in.
- `docs/setup.md` — machine setup, install scopes, project configuration.
- `tests/README.md` — hook fixtures, eval cases and the test runner.

## Rules

- Plugins install at user scope only — never `claude plugin install --scope project`.
- Try plugin changes with `claude --plugin-dir <checkout>/plugins/<plugin>` before opening a PR.
- Hooks fail open; a missing `.agent-kit/config.json` key means the asset does nothing.
- A `plugins/<name>/` change adds its CHANGELOG entry under `## Unreleased` and never touches
  `plugin.json` versions; the maintainers' publish step sets versions.
- Conventional Commits; no AI or tool attribution in commits or PRs (the `attribution` block in
  `.claude/settings.json` enforces it harness-side).
- Run `scripts/ci-local.sh` (all CI gates) before opening a PR; `/check-all` runs the same gates.
- `/kit-doctor` (or `ak-doctor`) verifies the whole setup.
