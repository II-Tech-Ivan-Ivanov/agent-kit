---
name: check-all
description: Run the project's full CI-parity check set (every qualityGates.ci gate) locally via ak-check-all. Use before opening a PR or asking the user to review code changes; the GitHub code-health workflow is run-code-health.
argument-hint: "[--changed [--base <ref> | --files <file>]]"
model: haiku
---

Run the script (on PATH from this plugin) with the skill's arguments as given, and relay its report: no
arguments runs every gate, `--changed` only the gates the change set touches.

```bash
ak-check-all $ARGUMENTS
```

The script decides what runs and what is skipped, never you: relay its summary as is, SKIP and notice lines included.

- A gate's own prerequisites (an environment variable, a prepared build directory, an installed
  dependency) are described in the project's `.agent-kit/stack.md` or its development guide; set them
  up as written there before running.
- Report only: no fixes, no push, no PR here.
