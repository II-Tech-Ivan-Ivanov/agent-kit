#!/usr/bin/env bash
# Self-test toy (Stop): reads $TMPDIR/toy-stop-<session_id>; "json" blocks via {"decision":"block"},
# "exit2" blocks via exit 2 + stderr, anything else passes. Switch: HOOK_TOY_STOP=off.
set -u
[ "${HOOK_TOY_STOP:-}" = off ] && exit 0
command -v jq >/dev/null || exit 0
sid="$(jq -r '.session_id // "none"')"
flag="${TMPDIR:-/tmp}/toy-stop-$sid"
[ -f "$flag" ] || exit 0
case "$(cat "$flag")" in
  json) jq -n '{decision: "block", reason: "toy: gate failed (json)"}' ;;
  exit2) echo "toy: gate failed (exit 2)" >&2; exit 2 ;;
esac
exit 0
