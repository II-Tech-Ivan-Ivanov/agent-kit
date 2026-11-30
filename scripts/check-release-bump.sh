#!/usr/bin/env bash
# The release-bump rules for a plugin marketplace repo that versions at release; /release (ak-git) runs it from
# scripts/check-release-bump.sh, and the kit's own publish step applies it. Each plugin changed since the merge-base with BASE bumps its plugin.json
# version, has a "## <version>" CHANGELOG heading, and bumps major when that section lists Behavior/Removed,
# at least minor for Added, Deprecated or a changed skill/plugin description (SPEC §9.1). A skill, hook, command or
# bin on BASE that is gone at HEAD must be named under ### Removed and, in an earlier release, ### Deprecated.
# --plan prints "<plugin>\t<old|new>\t<major|minor|patch|keep>\t<next>" per changed plugin still on its released
# version, derived from its "## Unreleased" section; --apply writes those versions and headings into this checkout.
set -u
usage() { echo "usage: check-release-bump.sh [--plan] <base-ref> [head-ref] | --apply <base-ref>" >&2; exit 64; }
mode=check
case "${1:-}" in --plan | --apply) mode="${1#--}"; shift ;; -*) usage ;; esac
[ $# -ge 1 ] || usage
[ "$mode" = apply ] && [ $# -gt 1 ] && usage # apply edits this checkout, so head is HEAD
base="$1"
head="${2:-HEAD}"
cd "$(git rev-parse --show-toplevel)" || exit 1
mb="$(git merge-base "$base" "$head")" || { echo "FAIL no merge-base between $base and $head"; exit 1; }

# semver_cmp a b: prints -1, 0 or 1; a prerelease sorts below its release
semver_cmp() {
  local a="${1%%+*}" b="${2%%+*}" i x y
  local -a A B
  IFS=. read -r -a A <<<"${a%%-*}"
  IFS=. read -r -a B <<<"${b%%-*}"
  for i in 0 1 2; do
    x="${A[$i]:-0}" y="${B[$i]:-0}"
    ((10#$x > 10#$y)) && { echo 1; return; }
    ((10#$x < 10#$y)) && { echo -1; return; }
  done
  if [ "$a" = "$b" ]; then echo 0
  elif [[ "$a" == *-* && "$b" != *-* ]]; then echo -1
  elif [[ "$a" != *-* && "$b" == *-* ]]; then echo 1
  else echo 0; fi
}

minor0() { # minor0 1.2.3-rc → 1.2.0
  local -a v
  IFS=. read -r -a v <<<"${1%%[-+]*}"
  echo "${v[0]:-0}.${v[1]:-0}.0"
}
# components <ref> <plugin>: skills/<n>, hooks/<n>, commands/<n>, bin/<n>; helpers named _* left out
components() {
  git ls-tree -r --name-only "$1" -- "plugins/$2/" | sed -nE 's#^plugins/[^/]+/(skills/[^/]+)/SKILL\.md$#\1#p
    s#^plugins/[^/]+/(hooks/[^_/][^/]*)\.sh$#\1#p; s#^plugins/[^/]+/(commands/[^/]+)\.md$#\1#p
    s#^plugins/[^/]+/(bin/[^_/][^/]*)$#\1#p' | LC_ALL=C sort
}
desc() { # desc <ref> <path>: plugin.json .description, or a SKILL.md front-matter description block
  case "$2" in
    *.json) git show "$1:$2" 2>/dev/null | jq -r '.description // empty' 2>/dev/null ;;
    *) git show "$1:$2" 2>/dev/null | awk 'NR == 1 && /^---/ { f = 1; next } f && /^---/ { exit }
      f && /^[^[:space:]]/ { d = /^description:/ } f && d' ;;
  esac
}
described() { # described <plugin>: a skill or plugin description changed between mb and head
  local f a b
  while IFS= read -r f; do
    a="$(desc "$mb" "$f")" b="$(desc "$head" "$f")"
    [ -n "$a" ] && [ -n "$b" ] && [ "$a" != "$b" ] && return 0
  done < <(git diff --name-only "$mb" "$head" -- "plugins/$1/skills/*/SKILL.md" "plugins/$1/.claude-plugin/plugin.json")
  return 1
}

bad=0
checked=0
fail() { bad=$((bad + 1)); echo "FAIL $*"; }
semver_re='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$'

mapfile -t plugins < <(git diff --name-only "$mb" "$head" -- plugins/ | cut -d/ -f2 | LC_ALL=C sort -u)

unrel_re='^## \[?Unreleased\]?([[:space:]]|$)'
# bump_plan: fills rows with the --plan lines; the largest SPEC §9.1 rule wins (Behavior/Removed major;
# Added, Deprecated or a changed description minor; else patch). A new plugin keeps its version.
rows=()
bump_plan() {
  local p manifest old cur log sec size M m n next
  for p in "${plugins[@]}"; do
    [ -n "$p" ] || continue
    manifest="plugins/$p/.claude-plugin/plugin.json"
    git cat-file -e "$head:$manifest" 2>/dev/null || continue
    cur="$(git show "$head:$manifest" | jq -r '.version // empty' 2>/dev/null)"
    old="$(git show "$mb:$manifest" 2>/dev/null | jq -r '.version // empty' 2>/dev/null)"
    [ -z "$old" ] || [ "$cur" = "$old" ] || continue # already bumped: the check judges it
    log="$(git show "$head:plugins/$p/CHANGELOG.md" 2>/dev/null)"
    if ! grep -qE "$unrel_re" <<<"$log"; then
      [ -z "$old" ] || fail "plugins/$p changed since $base but its CHANGELOG has no Unreleased section"
      continue
    fi
    sec="$(AK_HEADING_RE="$unrel_re" awk '/^## / { on = ($0 ~ ENVIRON["AK_HEADING_RE"]); next } on' <<<"$log")"
    if awk '/^### / { exit } /^[[:space:]]*[-*] / { f = 1 } END { exit !f }' <<<"$sec"; then
      fail "plugins/$p/CHANGELOG.md has Unreleased entries outside a ### subsection"
      continue
    fi
    if [ -z "$old" ]; then
      rows+=("$p"$'\t'new$'\t'keep$'\t'"$cur")
      continue
    fi
    [[ "$old" =~ $semver_re ]] || { fail "$p: version '$old' in $manifest is not semver"; continue; }
    if grep -qE '^### (Behavior|Removed)' <<<"$sec"; then size=major
    elif grep -qE '^### (Added|Deprecated)' <<<"$sec" || described "$p"; then size=minor
    else size="patch"; fi
    IFS=. read -r M m n <<<"${old%%[-+]*}"
    case "$size" in
      major) next="$((10#$M + 1)).0.0" ;;
      minor) next="$M.$((10#$m + 1)).0" ;;
      *) next="$M.$m.$((10#$n + 1))" ;;
    esac
    rows+=("$p"$'\t'"$old"$'\t'"$size"$'\t'"$next")
  done
}

if [ "$mode" != check ]; then
  bump_plan
  [ "$bad" = 0 ] || exit 1
  [ ${#rows[@]} -eq 0 ] || printf '%s\n' "${rows[@]}"
  [ "$mode" = plan ] && exit 0
  for row in "${rows[@]}"; do
    IFS=$'\t' read -r p _ _ next <<<"$row"
    f="plugins/$p/.claude-plugin/plugin.json"
    jq --arg v "$next" '.version = $v' "$f" >"$f.tmp" && mv "$f.tmp" "$f" || exit 1
    f="plugins/$p/CHANGELOG.md"
    AK_HEADING_RE="$unrel_re" V="$next" awk '!d && $0 ~ ENVIRON["AK_HEADING_RE"] { print "## " ENVIRON["V"]; d = 1; next } 1' \
      "$f" >"$f.tmp" && mv "$f.tmp" "$f" || exit 1
  done
  exit 0
fi
for p in "${plugins[@]}"; do
  [ -n "$p" ] || continue
  manifest="plugins/$p/.claude-plugin/plugin.json"
  git cat-file -e "$head:$manifest" 2>/dev/null || { echo "skip $p: removed in $head"; continue; }
  checked=$((checked + 1))
  new="$(git show "$head:$manifest" | jq -r '.version // empty' 2>/dev/null)"
  old="$(git show "$mb:$manifest" 2>/dev/null | jq -r '.version // empty' 2>/dev/null)"
  [[ "$new" =~ $semver_re ]] || { fail "$p: version '$new' in $manifest is not semver"; continue; }
  if [ -n "$old" ]; then
    [ "$(semver_cmp "$new" "$old")" = 1 ] || { fail "$p: files changed but version $old -> $new is not a bump"; continue; }
  fi
  log="$(git show "$head:plugins/$p/CHANGELOG.md" 2>/dev/null)" || { fail "$p: CHANGELOG.md missing"; continue; }
  ver_re="${new//./\\.}"
  grep -qE "^## \[?v?${ver_re}\]?([[:space:]]|$)" <<<"$log" || { fail "$p: CHANGELOG.md has no '## $new' heading"; continue; }
  # ENVIRON, not -v: -v escape-processes the value and gawk strips \[ (mawk keeps it),
  # turning the heading regex into a bracket expression on gawk runners.
  section="$(AK_HEADING_RE="^## \\[?v?${ver_re}\\]?([[:space:]]|$)" \
    awk '/^## / { on = ($0 ~ ENVIRON["AK_HEADING_RE"]); next } on' <<<"$log")"
  # a component on the released baseline that is gone at head: under ### Removed here, ### Deprecated earlier
  removed="$(awk '/^### / { on = ($2 == "Removed") } on' <<<"$section")"
  deprecated="$(AK_HEADING_RE="^## \\[?v?${ver_re}\\]?([[:space:]]|$)" awk '
    /^## / { if (cur) past = 1; cur = ($0 ~ ENVIRON["AK_HEADING_RE"]); dep = 0; next }
    /^### / { dep = ($2 == "Deprecated"); next } past && dep' <<<"$log")"
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    n="${c##*/}"
    re='`/?'"${n//./\\.}"'(\.sh|\.md)?`'
    grep -qE "$re" <<<"$removed" || { fail "$p: $c is gone since $base but no \`${c##*/}\` under ### Removed in $new"; continue; }
    grep -qE "$re" <<<"$deprecated" || fail "$p: $c is removed in $new with no \`${c##*/}\` under ### Deprecated in an earlier release (SPEC §9.1)"
  done < <(comm -23 <(components "$base" "$p") <(components "$head" "$p"))
  if [ -n "$old" ] && grep -qE '^### (Behavior|Removed)' <<<"$section"; then
    [ "${new%%.*}" -gt "${old%%.*}" ] || fail "$p: $new lists Behavior/Removed changes but is not a major bump over $old"
  elif [ -n "$old" ] && { grep -qE '^### (Added|Deprecated)' <<<"$section" || described "$p"; }; then
    [ "$(semver_cmp "$(minor0 "$new")" "$(minor0 "$old")")" = 1 ] \
      || fail "$p: $new lists Added or Deprecated or changes a skill/plugin description but is a patch bump over $old"
  fi
  [ "$bad" = 0 ] && echo "PASS $p: ${old:-new} -> $new"
done
echo "check-release-bump: $bad failure(s), $checked changed plugin(s) since $(git rev-parse --short "$mb")"
[ "$bad" = 0 ]
