#!/usr/bin/env bash
# Self-test toy with fixture gaps: reads config through ak_config and honours HOOK_UNCOVERED=off,
# but its fixtures lack the absent-config and switch cases, so coverage must fail.
set -u
[ "${HOOK_UNCOVERED:-}" = off ] && exit 0
ak_config() { :; }
ak_config '.x'
exit 0
