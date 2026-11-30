#!/usr/bin/env bash
# Self-test toy (PreToolUse Bash, no config): deny "rm -rf /", ask on "sudo", exit 3 on "crash", junk stdout
# on "junk"/"twice", writes on "homewrite"/"litter"/"note". writes: ${TMPDIR}/toy-note-<pid> switch: HOOK_TOY=off
set -u
source "$(dirname "$0")/_lib.sh"
[ "${HOOK_TOY:-}" = off ] && exit 0
cmd="$(jq -r '.tool_input.command // ""')"
case "$cmd" in
  *"rm -rf /"*) deny "toy: recursive delete of / is blocked" ;;
  *sudo*) ask "toy: sudo needs confirmation" ;;
  *crash*) echo "toy: crashing on purpose" >&2; exit 3 ;;
  *junk*) echo "toy: stray debug line" ;;
  *twice*) printf '{}\n{}\n' ;;
  *homewrite*) : >"$HOME/.toyrc" ;;
  *litter*) : >"$TMPDIR/litter" ;;
  *note*) : >"$TMPDIR/toy-note-$$" ;;
esac
exit 0
