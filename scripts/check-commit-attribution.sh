#!/usr/bin/env bash
# Gate (SPEC §9.3): no commit since the merge-base with BASE (default origin/develop, else origin/main) carries a
# Co-authored-by: trailer (human or AI) or a "Generated with" line. It cannot see the squash message
# GitHub writes at merge time; the strict careful guard (ak-guard) and merge-pr cover that.
set -u
base="${1:-origin/develop}"
head="${2:-HEAD}"
cd "$(git rev-parse --show-toplevel)" || exit 1
# a clone of the public repository has main only
[ -n "${1:-}" ] || git rev-parse -q --verify "$base^{commit}" >/dev/null || base=origin/main
mb="$(git merge-base "$base" "$head")" || { echo "FAIL no merge-base between $base and $head (git fetch origin develop?)"; exit 1; }
bad=0
n=0
for c in $(git rev-list "$mb..$head"); do
  n=$((n + 1))
  if git log -1 --format=%B "$c" | grep -Eiq '^[^[:alnum:]]*(co-authored-by:|generated[[:space:]]+with[[:space:]])'; then
    bad=1
    echo "FAIL $(git log -1 --format='%h %s' "$c"): attribution line in the message; reword it (git rebase, then push --force-with-lease)"
  fi
done
[ "$bad" = 0 ] && echo "commit-attribution: $n commit(s) since $base carry no attribution line"
[ "$bad" = 0 ]
