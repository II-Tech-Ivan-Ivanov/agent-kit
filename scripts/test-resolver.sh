#!/usr/bin/env bash
# Runs ak-resolve-team against every tests/resolver/<case>/ fixture (spec §5.6); format in tests/resolver/README.md.
# Usage: test-resolver.sh [--root DIR] [case ...]
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ "${1:-}" = "--root" ]; then
  ROOT="$(cd "$2" && pwd)"
  shift 2
fi
T="$ROOT/tests/resolver"
RESOLVER="$ROOT/plugins/ak-team/bin/ak-resolve-team"
pass=0
failed=0

AKTEAM="$(cd "$ROOT/plugins/ak-team" && pwd -P)"
REALROOT="$(cd "$ROOT" && pwd -P)"
subst() { sed -e "s#{{KIT}}#$KIT#g" -e "s#{{PROJECT}}#$PROJECT#g" -e "s#{{HOME}}#$HOMEDIR#g" \
  -e "s#{{ORCA}}#$T/_bin/fake-orca.sh#g" -e "s#{{AKTEAM}}#$AKTEAM#g" -e "s#{{ROOT}}#$REALROOT#g" "$1"; }

run_case() {
  local dir="$T/$1" tmp out errf rc want args=() envs=() problems=()
  tmp="$(cd "$(mktemp -d)" && pwd -P)"
  KIT="$tmp/kit" PROJECT="$tmp/project" HOMEDIR="$tmp/home"
  cp -r "$T/_kit" "$KIT"
  mkdir -p "$PROJECT/.agent-kit" "$HOMEDIR"
  [ -d "$dir/kit" ] && cp -r "$dir/kit/." "$KIT/"
  [ -f "$dir/team.json" ] && cp "$dir/team.json" "$KIT/teams/spec-specify/team.json"
  [ -f "$dir/config.json" ] && cp "$dir/config.json" "$PROJECT/.agent-kit/config.json"
  [ -f "$dir/config.local.json" ] && cp "$dir/config.local.json" "$PROJECT/.agent-kit/config.local.json"
  [ -f "$dir/mcp.json" ] && cp "$dir/mcp.json" "$PROJECT/.mcp.json"
  [ -d "$dir/project" ] && cp -r "$dir/project/." "$PROJECT/"
  [ -d "$dir/home" ] && cp -r "$dir/home/." "$HOMEDIR/"
  [ -f "$dir/args" ] && mapfile -t args < <(subst "$dir/args")
  [ -f "$dir/env" ] && mapfile -t envs < <(subst "$dir/env")
  local team="$KIT/teams/spec-specify/team.json" wf=spec-specify
  if [ -f "$dir/kit-team" ]; then
    team="$REALROOT/$(head -n1 "$dir/kit-team")"
    wf="$(jq -r .workflow "$team")"
  fi
  local mode=down repos=""
  if [ -f "$dir/orca" ]; then
    mode="$(head -n1 "$dir/orca")"
    repos="$(subst "$dir/orca" | tail -n +2)"
  fi
  out="$tmp/stdout" errf="$tmp/stderr"
  env -i PATH="$PATH" HOME="$HOMEDIR" ORCA_CLI_COMMAND="$T/_bin/fake-orca.sh" FAKE_ORCA_MODE="$mode" \
    FAKE_ORCA_REPOS="$repos" "${envs[@]}" node "$RESOLVER" "$wf" --project "$PROJECT" \
    --team "$team" "${args[@]}" >"$out" 2>"$errf"
  rc=$?
  want=0
  [ -f "$dir/errors.txt" ] && want=1
  [ "$rc" = "$want" ] || problems+=("exit $rc, expected $want")
  if [ -f "$dir/expected.json" ]; then
    diff <(subst "$dir/expected.json" | jq -S .) <(jq -S . "$out" 2>&1) >"$tmp/diff" \
      || problems+=("stdout JSON differs:"$'\n'"$(cat "$tmp/diff")")
  fi
  if [ -f "$dir/errors.txt" ]; then
    diff <(subst "$dir/errors.txt") <(sed -n 's/^error: //p' "$errf") >"$tmp/diff" \
      || problems+=("error list differs:"$'\n'"$(cat "$tmp/diff")")
    [ -s "$out" ] && problems+=("stdout must be empty on failure")
  fi
  if [ -f "$dir/stderr.txt" ]; then
    local line
    while IFS= read -r line; do
      [ -n "$line" ] && ! grep -qF -- "$line" "$errf" && problems+=("stderr lacks: $line")
    done < <(subst "$dir/stderr.txt")
  fi
  if [ ${#problems[@]} -eq 0 ]; then
    pass=$((pass + 1))
  else
    failed=$((failed + 1))
    echo "FAIL $1"
    printf '  %s\n' "${problems[@]}"
    sed 's/^/  stderr| /' "$errf"
  fi
  rm -rf "$tmp"
}

cases=("$@")
if [ ${#cases[@]} -eq 0 ]; then
  for d in "$T"/*/; do
    d="$(basename "$d")"
    case "$d" in _*) ;; *) cases+=("$d") ;; esac
  done
fi
for c in "${cases[@]}"; do
  if [ -f "$T/$c/expected.json" ] || [ -f "$T/$c/errors.txt" ] || [ -f "$T/$c/stderr.txt" ]; then
    run_case "$c"
  else
    failed=$((failed + 1))
    echo "FAIL $c: needs expected.json, errors.txt or stderr.txt"
  fi
done
# Every kit team file's workflow is in the resolver's WORKFLOWS list, so its teams.<workflow> key never warns.
tmp="$(mktemp -d)"
mkdir -p "$tmp/.agent-kit"
jq -s '{teams: (map({(.workflow): {}}) | add)}' "$ROOT"/plugins/*/teams/*/team.json >"$tmp/.agent-kit/config.json"
if node "$RESOLVER" spec-specify --project "$tmp" --team "$T/_kit/teams/spec-specify/team.json" 2>&1 >/dev/null \
  | grep 'names no kit workflow'; then
  failed=$((failed + 1))
  echo "FAIL kit workflows: add the workflow above to WORKFLOWS in plugins/ak-team/bin/ak-resolve-team"
else
  pass=$((pass + 1))
fi
rm -rf "$tmp"
# Every top-level key in SPEC §4.1 is a key the resolver accepts, and the other way round (ak-doctor reads the same list).
spec_keys="$(sed -n '/^### 4.1 /,/^### 4.2 /p' "$ROOT/docs/SPEC.md" 2>/dev/null | sed -n 's/^| `\([A-Za-z]*\).*/\1/p' | sort -u)"
if [ ! -f "$ROOT/docs/SPEC.md" ]; then
  echo "config keys: skipped, no docs/SPEC.md in this tree"
elif [ -n "$spec_keys" ] && [ "$spec_keys" = "$(node "$RESOLVER" --print-config-keys | sort -u)" ]; then
  pass=$((pass + 1))
else
  failed=$((failed + 1))
  echo "FAIL config keys: SPEC §4.1 and ak-resolve-team --print-config-keys differ:"
  diff <(printf '%s\n' "$spec_keys") <(node "$RESOLVER" --print-config-keys | sort -u)
fi
echo "resolver: $pass passed, $failed failed"
[ "$failed" = 0 ] && [ "$pass" -gt 0 ]
