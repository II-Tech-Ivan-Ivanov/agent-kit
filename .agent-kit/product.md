# Product

agent-kit is a Claude Code plugin marketplace: reusable agent assets (guard hooks, git workflow,
quality gates, working discipline, agent teams, spec pipeline) for II-Tech Digital projects. The plugins
under `plugins/` are the product; this repo's own `.claude/` and `.agent-kit/` files are dev
tooling only and never reach consumers.

- Consumers register the repo as a marketplace and install from `main` (the default branch).
  Breaking a plugin breaks every consumer on next update.
- Every behavior is switched per project through the consumer's `.agent-kit/config.json`;
  a missing key must mean "do nothing".
- Hooks must fail open: without `jq` (or on any script error) they allow the action rather
  than blocking the user.
- A plugin's README and its skill and hook docs describe its behavior; code and docs move together in
  the same PR.
