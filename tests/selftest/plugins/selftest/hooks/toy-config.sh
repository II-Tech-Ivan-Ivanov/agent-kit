#!/usr/bin/env bash
# Self-test toy (PreToolUse Bash, config-driven): deny "git commit" while the payload cwd's branch is
# in .protectedBranches; absent config passes. Switch: HOOK_TOY_CONFIG=off.
set -u
source "$(dirname "$0")/_lib.sh"
[ "${HOOK_TOY_CONFIG:-}" = off ] && exit 0
payload="$(cat)"
dir="$(jq -r '.cwd // empty' <<<"$payload")"
dir="${dir:-$PWD}"
[[ "$(jq -r '.tool_input.command // ""' <<<"$payload")" == *"git commit"* ]] || exit 0
branch="$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null)" || exit 0
while IFS= read -r b; do
  [ "$b" = "$branch" ] && deny "toy: '$branch' is a protected branch"
done < <(ak_config '.protectedBranches[]?' "$dir")
exit 0
