#!/usr/bin/env bash
# Gate (PRs): when docs/constitution.md changes between BASE and HEAD, it must still exist, its
# **Version** line must change, and the new version needs a "- <version> (" Version History entry.
# Usage: check-constitution-version.sh <base-ref> [head-ref] | --self-test
set -u
DOC=docs/constitution.md

version_at() { # version_at <rev>: the **Version** value of DOC at rev, empty when absent
  git show "$1:$DOC" 2>/dev/null | sed -n 's/^\*\*Version\*\*: *\([^ |]*\).*/\1/p' | head -n1
}

check() {
  local base="$1" head="${2:-HEAD}" mb old new
  cd "$(git rev-parse --show-toplevel)" || return 1
  mb="$(git merge-base "$base" "$head")" || { echo "FAIL no merge-base between $base and $head"; return 1; }
  if [ -z "$(git diff --name-only "$mb" "$head" -- "$DOC")" ]; then
    echo "constitution: unchanged"
    return 0
  fi
  git cat-file -e "$head:$DOC" 2>/dev/null || { echo "FAIL $DOC deleted or renamed in $head"; return 1; }
  old="$(version_at "$mb")"
  new="$(version_at "$head")"
  [ -n "$new" ] || { echo "FAIL $DOC has no **Version** line"; return 1; }
  [ "$new" != "$old" ] || { echo "FAIL $DOC changed but **Version** is still $old"; return 1; }
  git show "$head:$DOC" | grep -qF -- "- $new (" \
    || { echo "FAIL $DOC: no Version History entry '- $new ('"; return 1; }
  echo "constitution: ${old:-none} -> $new"
}

self_test() {
  local self tmp bad=0 base
  self="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
  tmp="$(mktemp -d)" || return 1
  # shellcheck disable=SC2064 # expand tmp now
  trap "rm -rf '$tmp'" EXIT
  g() { git -C "$tmp" -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
  doc() { mkdir -p "$tmp/docs" && printf '**Version**: %s | x\n\n## Version History\n\n- %s (d) — e\n' "$1" "$2" >"$tmp/$DOC"; }
  expect() { # expect <pass|fail> <name> <head-ref>
    local got=pass
    (cd "$tmp" && "$self" "$base" "$3") >/dev/null || got=fail
    if [ "$got" = "$1" ]; then echo "ok   $2"; else echo "FAIL $2: expected $1, got $got"; bad=$((bad + 1)); fi
  }
  g init -q
  doc 1.0.0 1.0.0 && g add -A && g commit -qm base
  base="$(g rev-parse HEAD)"
  echo x >"$tmp/other" && g add -A && g commit -qm other && expect pass unchanged HEAD
  g checkout -q "$base" && doc 1.1.0 1.1.0 && g commit -qam bump && expect pass changed+bumped HEAD
  g checkout -q "$base" && echo more >>"$tmp/$DOC" && g commit -qam nobump && expect fail changed-without-bump HEAD
  g checkout -q "$base" && g rm -q "$DOC" && g commit -qm del && expect fail deleted HEAD
  echo "constitution self-test: $bad failure(s)"
  [ "$bad" = 0 ]
}

case "${1:-}" in
  --self-test) self_test ;;
  "") echo "usage: check-constitution-version.sh <base-ref> [head-ref] | --self-test" >&2; exit 64 ;;
  *) check "$1" "${2:-HEAD}" ;;
esac
