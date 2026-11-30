# Diff-scoped review dispatch

Derive review focus from `git diff <base>...HEAD --name-only`.

| Diff touches                        | Review focus                                                                                                        |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `plugins/*/hooks/`                  | Fail-open: missing `jq`, malformed input or script error must ALLOW, never block. Shared lib copies stay identical. |
| `plugins/*/skills/`, `commands`     | Behavior matches the plugin README; update it in the same PR or the change is wrong.                                |
| `.claude-plugin/marketplace.json`   | `claude plugin validate` passes; entry name/source match the plugin's `plugin.json`.                                |
| Any `plugins/<name>/` change        | `CHANGELOG.md` entry under `## Unreleased`; `plugin.json` version untouched (`/release` bumps it at release). |
| `plugins/*/bin/`, any `*.sh`        | shellcheck-clean; no bashisms the pinned shellcheck flags; paths quoted.                                            |
| `tests/`                            | Fixtures cover the new behavior, including the fail-open path.                                                      |
| Consumer-visible behavior change    | Off unless the consumer's `.agent-kit/config.json` opts in; missing key = no-op.                                    |
