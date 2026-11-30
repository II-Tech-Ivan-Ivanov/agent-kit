#!/usr/bin/env bash
# Stand-in for $ORCA_CLI_COMMAND in resolver tests: FAKE_ORCA_MODE=up|down, FAKE_ORCA_REPOS=one path per line.
[ "${FAKE_ORCA_MODE:-down}" = up ] || { echo "orca is not running" >&2; exit 1; }
case "${1:-}" in
  --version) echo "fake-orca 0.0.0" ;;
  repo) jq -n --arg r "${FAKE_ORCA_REPOS:-}" '{result: {repos: [$r | split("\n")[] | select(. != "") | {path: .}]}}' ;;
  *) exit 2 ;;
esac
