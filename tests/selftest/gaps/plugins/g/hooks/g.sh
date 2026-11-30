#!/usr/bin/env bash
# Self-test toy with gaps: fails closed (exit 4) on empty stdin, without jq and on a > 64 KB payload,
# and no fixture covers its deny on "drop", so that mutant survives --mutate.
set -u
deny() { jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'; exit 0; }
payload="$(cat)"
command -v jq >/dev/null || exit 4
{ [ -n "$payload" ] && [ "${#payload}" -lt 65536 ]; } || exit 4
[[ $payload == *drop* ]] && deny "toy: drop is blocked"
exit 0
