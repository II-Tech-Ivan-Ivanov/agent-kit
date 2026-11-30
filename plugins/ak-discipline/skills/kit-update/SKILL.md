---
name: kit-update
description: Update the enabled agent-kit plugins to the marketplace's versions, show each CHANGELOG range, then run ak-doctor; `check` only reports which plugins are behind
argument-hint: "[check]"
disable-model-invocation: true
model: sonnet
---

# kit-update

1. Run the updater once, from the project root, with `$ARGUMENTS` (`check` or nothing), and capture its
   exit code:

   ```bash
   ak-kit-update $ARGUMENTS; echo "exit=$?"
   ```

   It refreshes the `agent-kit` marketplace catalog, reads `ak-doctor --json`'s `kit plugins current`
   lines, and without `check` runs `claude plugin update <id> --scope user` for each plugin behind,
   prints its CHANGELOG range, then runs `ak-doctor`. `check` installs nothing.

2. Relay its output verbatim in one code block, then the exit code. Add one line per `failed` line or
   `ak-doctor` line that is not `ok`, with the fix the line names.

Run nothing else: no git, no other `claude plugin` command, no retry, no edit of settings or the plugin
cache. If `ak-kit-update` is not found, say to enable `ak-discipline@agent-kit` and stop.
