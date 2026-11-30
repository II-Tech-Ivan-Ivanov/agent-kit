---
name: run-code-health
description: Use when the user asks to run the project's code-health GitHub workflow (`git.codeHealthWorkflow` in `.agent-kit/config.json`) from the terminal; local gates are check-all. `watch` streams progress to the end; `--full` forces a full-project scan.
model: haiku
argument-hint: "[watch] [--full]"
---

Tokens in `$ARGUMENTS` (order-independent): `watch`, `--full`. Any other token → error listing these two and stop.

0. Run `ak-forge which | cut -d' ' -f1`. `gitlab` → print `agent-kit: run-code-health is not available on GitLab yet` and stop.

   Then read the workflow (name or file name) from the config: run `ak-git-sync --print-config` (it changes nothing) and take its `code_health=` value.

   Empty → print `agent-kit: no code-health workflow configured` and stop. Call the value `<WF>`.

1. Note the time (`date -u +%FT%TZ`), then dispatch: `gh workflow run "<WF>"` (add `-f full_scan=true` when `--full`; the workflow must declare that input). Surface any error verbatim and stop.
2. The dispatch prints the run URL (`…/actions/runs/<id>`); take `<id>` from it and print `Run #<id>: <url>`. If no URL was printed, run an until-loop through `Monitor` (never a foreground sleep): poll `gh run list --workflow "<WF>" --event workflow_dispatch --limit 5 --json databaseId,createdAt,url,status` for a run created at or after the noted time, for at most 60 seconds; none → say so and stop.
3. Only when `watch`: run `gh run watch <id> --exit-status` with `run_in_background`, then print `Run #<id> succeeded|FAILED. <url>` from its exit status.

Runs against the default branch only; never modifies local files, commits, or pushes.

No such workflow in the repo yet? The kit ships a template at
`${CLAUDE_PLUGIN_ROOT}/templates/workflows/code-health.yml`; setup guide: `docs/code-health.md`
in the agent-kit repo.
