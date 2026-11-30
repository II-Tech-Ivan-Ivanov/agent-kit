#!/usr/bin/env bash
# Sourced by scripts/ci-local.sh (not on its own): compact gate output for agents (ak-check-all's twin:
# plugins/ak-quality/src/bin/_compact.ts).

# ak_compact_mode <prog>: sets ak_compact=1, and says so on stderr, when Claude Code runs the caller
# (CLAUDECODE=1) with stdout not a TTY, or AK_COMPACT_QUALITY_LOGS=1; AK_VERBOSE=1 forces the full output.
ak_compact_mode() {
  ak_compact=0
  [ "${AK_VERBOSE:-}" != 1 ] && { [ "${AK_COMPACT_QUALITY_LOGS:-}" = 1 ] || { [ "${CLAUDECODE:-}" = 1 ] && [ ! -t 1 ]; }; } || return 0
  ak_compact=1
  echo "$1: compact output (agent run, stdout not a TTY); AK_VERBOSE=1 shows every line" >&2
}

# ak_run_gate <name> <command...>: runs the command and returns its status. Compact: output goes to a
# temp log; a pass prints one line, a failure the log path and the log's last 30 lines.
ak_run_gate() {
  [ "${ak_compact:-0}" = 1 ] || { "${@:2}"; return; }
  local log rc=0 n
  log=$(mktemp "${TMPDIR:-/tmp}/ak-gate-${1//[^A-Za-z0-9._-]/_}.XXXXXX") || return 1
  "${@:2}" >"$log" 2>&1 || rc=$?
  if [ "$rc" = 0 ]; then
    echo "ok: $1"
    rm -f "$log"
    return 0
  fi
  n=$(wc -l <"$log")
  [ "$n" -gt 30 ] && echo "[... $((n - 30)) earlier lines omitted; full log: $log]" || echo "[full log: $log]"
  tail -n 30 "$log"
  return "$rc"
}
