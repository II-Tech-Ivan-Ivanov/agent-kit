---
name: kit-update
description: Update the enabled agent-kit plugins to the marketplace's versions, show each CHANGELOG range, then run ak-doctor; `check` only reports which plugins are behind; `all` updates every user-scope plugin from every marketplace
argument-hint: "[check|all]"
disable-model-invocation: true
model: sonnet
---

# kit-update

1. Run the updater once, from the project root, with `$ARGUMENTS` (`check`, `all` or nothing), and capture its
   exit code:

   ```bash
   ak-kit-update $ARGUMENTS; echo "exit=$?"
   ```

   It refreshes the `agent-kit` marketplace catalog, reads `ak-doctor --json`'s `kit plugins current`
   lines, and without `check` runs `claude plugin update <id> --scope user` for each plugin behind,
   prints its CHANGELOG range, then runs `ak-doctor`. `check` installs nothing. `all` refreshes every
   marketplace and runs `claude plugin update <id> --scope user` for every user-scope plugin, from any
   marketplace, printing `updated|current|failed` per plugin (a kit plugin's CHANGELOG range too), then
   `ak-doctor`.

2. Relay its output verbatim, then the exit code: with `all` as it is, not inside a code block (it prints a
   Markdown table, then its own code fence); otherwise in one code block. Add one line per failed plugin (`❌`
   row, `failed` line) or `ak-doctor` line that is not `ok`, with the fix the line names.

Run nothing else: no git, no other `claude plugin` command, no retry, no edit of settings or the plugin
cache. If `ak-kit-update` is not found, say to enable `ak-discipline@agent-kit` and stop.
