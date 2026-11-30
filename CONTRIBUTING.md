# Contributing to agent-kit

agent-kit is maintained by II-Tech Digital. Development happens in the maintainers' own repository; this
one receives one commit per release, holding the plugins, the CI and test tooling and the guides. Issues
and pull requests are welcome here. The maintainers apply an accepted pull request in their repository
and it ships in the next release; the pull request is then closed with a pointer to that release.

## Set up

`docs/setup.md` is the user guide (what a machine needs to run the plugins); this section adds what a
contributor needs to run the checks. The plugins' hooks and bins are TypeScript run by Node.js >= 24; the gates
and test runners are bash: on macOS that means Homebrew's bash, on Windows Git Bash (Git for Windows). WSL behaves
as Linux.

| Tool | Used by | Linux (apt / dnf) | macOS | Windows (in Git Bash) |
|---|---|---|---|---|
| bash >= 4.4 | every gate and test runner | ships with the OS | `brew install bash`, then Homebrew first on PATH (`eval "$(brew shellenv)"` in your shell profile): the scripts run `#!/usr/bin/env bash`, and `/bin/bash` is 3.2 | Git for Windows (`winget install Git.Git`); not the WSL `bash.exe` in System32 or WindowsApps |
| git | everything | `apt install git` / `dnf install git` | `xcode-select --install` | Git for Windows |
| jq >= 1.6 (1.7+ on Windows) | most gates and tests, `ak-config` | `apt install jq` / `dnf install jq` | `brew install jq` | `winget install jqlang.jq` |
| perl | the hook test runner (`scripts/test-hooks.sh`) | ships with the OS | ships with macOS | Git for Windows |
| python3 with PyYAML | the `context-audit`, `reflect`, `graders`, `landscape` and `gate-selftests` gates (`graders` and `landscape` import `yaml`) | `apt install python3 python3-yaml` / `dnf install python3 python3-pyyaml` | `brew install python`, then `python3 -m pip install --break-system-packages pyyaml` | the Microsoft Store Python (the python.org installer adds `python`, not `python3`), then `python3 -m pip install pyyaml` |
| coreutils `timeout` | the hook test runner and the `check-all`, `work-state` tests | ships with the OS | `brew install coreutils` (installs `timeout`) | Git for Windows |
| lsof | the hook fixtures that start a process (worktree cleanup, the stray-listener check, the kill guard) | `apt install lsof` / `dnf install lsof` | ships with macOS | not used: Git Bash cannot see Windows processes |
| Node.js >= 24 | every TypeScript hook and bin, and the `ts-typecheck`, `ts-unit`, `hook-fixtures-node` and `resolver` gates (`npm ci` at the kit root first) | your distro or NodeSource, or `nvm install 24` | `brew install node@24` | `winget install OpenJS.NodeJS.LTS` |
| Claude Code CLI | the `manifests`, `modules` and `smoke-install` gates (`claude plugin validate`, `claude plugin test`, an install) | `npm install -g @anthropic-ai/claude-code` | the same | the same |
| shellcheck 0.10.0, gitleaks 8.24.3, ripgrep 14.1.1 | the `shellcheck`, `secrets` and `vet-static` gates | fetched into `.tools/` by `scripts/tools.sh` (x86_64, sha256-pinned) | `brew install shellcheck gitleaks ripgrep` (CI uses Homebrew's current ones) | fetched into `.tools/` by `scripts/tools.sh` (x86_64, sha256-pinned) |
| gh; glab (optional) | the merge, sync and release flows, not the gates (their tests stub them) | [cli.github.com](https://cli.github.com); `snap install glab` | `brew install gh glab` | `winget install GitHub.cli GLab.GLab` |

Verify with `/kit-doctor` in Claude Code, or `plugins/ak-discipline/bin/ak-doctor --tools` in a shell:
no `missing` line. Its `bash >= 4.4` line shows the bash your gates will run.

- Try a plugin change in place: `claude --plugin-dir <checkout>/plugins/<plugin>`.

## Make a change

- One topic per pull request, on a branch, with Conventional Commits (`feat(ak-guard): ...`,
  `fix(ak-git): ...`, `docs: ...`). No AI or tool attribution in commits or pull requests.
- A `plugins/<name>/` change adds a line under `## Unreleased` in that plugin's `CHANGELOG.md` and leaves
  `plugin.json` versions alone; the maintainers' publish step sets versions.
- Hooks fail open (no `node`, bad input or a script error allows the action), and a missing
  `.agent-kit/config.json` key means the asset does nothing.
- A hook change brings a fixture under `tests/hooks/`; a `fix:` commit to a hook brings one that fails on
  the old hook. A new skill brings eval cases under `tests/evals/<plugin>/`. See `tests/README.md`.

## Check

- `scripts/ci-local.sh` runs every CI gate, in order; `scripts/ci-local.sh <gate>` runs one. A few gates
  check files only the maintainers' repository holds; here they print `skipped` and pass.
- CI runs every gate on Linux for each pull request (`.github/workflows/ci.yml`, the `gates` job). The
  macOS and Windows jobs (the `platforms` matrix) run only when started by hand (Actions → CI → Run
  workflow, "platforms" ticked). If your change touches paths, processes or spawning, run
  `scripts/ci-local.sh` on your macOS or Windows machine and say so in the pull request. A gate an OS
  cannot run is listed in the `platforms` job's `AK_SKIP_GATES` with its reason, and the summary names
  it. Without `claude` on PATH, `modules` prints `SKIP` locally.
- Say in the pull request how you proved the change: the command you ran and what it printed.

## Security

Report a vulnerability privately through GitHub (the repository's Security tab, "Report a
vulnerability"), never in a public issue.

## License

agent-kit is MIT-licensed (`LICENSE`). By opening a pull request you license your contribution
under the same MIT license. No sign-off or other commit trailer is needed or accepted.
