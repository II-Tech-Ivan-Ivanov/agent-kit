#!/usr/bin/env bash
# Gate (constitution VII): each plugin changed since the merge-base with BASE (default origin/develop) adds a line
# inside "## Unreleased" of its CHANGELOG, and changes neither its plugin.json version nor adds a released "## "
# heading: the publish step versions, never this repository. No Unreleased line may open like an attribution line
# (ak-forge refuses it in a PR body). Skipped for changes into main (PR base, pushed branch or checkout): they
# come from develop, where this gate ran.
set -u
base="${1:-origin/develop}"
head="${2:-HEAD}"
cd "$(git rev-parse --show-toplevel)" || exit 1
current="$(git symbolic-ref --short -q HEAD)"
# GITHUB_BASE_REF is set on pull_request events only, GITHUB_REF_NAME is the pushed branch
target="${GITHUB_BASE_REF:-${GITHUB_REF_NAME:-$current}}"
if [ "$target" = main ]; then
  echo "changelog-entry: skipped, the change goes into main (from develop, where this gate ran)"
  exit 0
fi
if ! git rev-parse -q --verify "$base^{commit}" >/dev/null; then
  echo "changelog-entry: skipped, no $base in this clone"
  exit 0
fi
mb="$(git merge-base "$base" "$head")" || { echo "FAIL no merge-base between $base and $head (git fetch origin develop?)"; exit 1; }

bad=0
checked=0
fail() { bad=$((bad + 1)); echo "FAIL $*"; }
log() { git show "$1:plugins/$2/CHANGELOG.md" 2>/dev/null; }
unreleased() {                                                       # the lines under "## Unreleased"
  log "$1" "$2" | awk '/^## / { on = ($0 ~ /^## \[?Unreleased\]?([[:space:]]|$)/); next } on'
}

# every plugin, changed or not: Unreleased sections reach PR bodies, which ak-forge refuses when a line opens like an
# attribution line (the same regex)
for p in $(git ls-tree --name-only "$head" plugins/ | cut -d/ -f2); do
  l="$(unreleased "$head" "$p" | grep -iE -m1 '^[^[:alnum:]]*(co-authored-by:|generated[[:space:]]+with[[:space:]])')" &&
    fail "$p: an Unreleased line opens like an attribution line, so a PR body that copies it would be refused; reflow it: $l"
done

mapfile -t plugins < <(git diff --name-only "$mb" "$head" -- plugins/ | cut -d/ -f2 | LC_ALL=C sort -u)
for p in "${plugins[@]}"; do
  [ -n "$p" ] || continue
  git cat-file -e "$head:plugins/$p/.claude-plugin/plugin.json" 2>/dev/null || { echo "skip $p: removed in $head"; continue; }
  v0="$(git show "$mb:plugins/$p/.claude-plugin/plugin.json" 2>/dev/null | jq -r '.version // empty' 2>/dev/null)"
  v1="$(git show "$head:plugins/$p/.claude-plugin/plugin.json" | jq -r '.version // empty' 2>/dev/null)"
  [ -z "$v0" ] || [ "$v0" = "$v1" ] ||
    fail "$p: plugin.json version $v0 -> $v1; the publish step sets versions, never this repository (constitution VII)"
  l="$(grep -vxF -f <(log "$mb" "$p" | grep '^## ') <(log "$head" "$p" | grep '^## ' | grep -vE '^## \[?Unreleased\]?([[:space:]]|$)') | head -n1)"
  [ -z "$l" ] || fail "$p: CHANGELOG adds the released heading '$l'; entries stay under '## Unreleased', the publish step stamps versions"
  if ! git diff --name-only "$mb" "$head" -- "plugins/$p/" | grep -qv '/CHANGELOG\.md$'; then
    echo "skip $p: only its CHANGELOG changed"
    continue
  fi
  checked=$((checked + 1))
  log "$head" "$p" >/dev/null || { fail "$p: CHANGELOG.md missing"; continue; }
  # a new non-blank, non-heading line inside Unreleased; an edited entry counts as new
  if grep -vxF -f <(unreleased "$mb" "$p") <<<"$(unreleased "$head" "$p")" | grep -qE '^[[:space:]]*[^#[:space:]]'; then
    echo "PASS $p: Unreleased entry added"
  else
    fail "$p: files changed but plugins/$p/CHANGELOG.md adds no line under '## Unreleased' (constitution VII)"
  fi
done
echo "check-changelog-entry: $bad failure(s), $checked changed plugin(s) since $(git rev-parse --short "$mb")"
[ "$bad" = 0 ]
