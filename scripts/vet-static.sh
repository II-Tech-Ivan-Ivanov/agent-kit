#!/usr/bin/env bash
# Gate: the mechanical scans of the vet-external-agent-content skill run on the kit itself — hidden unicode
# and personal paths repo-wide; injection/exfil/settings/MCP/Node patterns in plugins/ and templates/.
# Usage: vet-static.sh [ROOT]   (needs rg: docs/setup.md section 1)
set -u
ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
ALLOW="$ROOT/scripts/vet-allowlist.txt"
# the vet skill's patterns, one copy (read from this kit, not ROOT: selftests pass a temp ROOT)
pats="$(node "$(cd "$(dirname "$0")/.." && pwd)/plugins/ak-discipline/skills/vet-external-agent-content/scripts/vet-scan.mts" --patterns)" || exit 1
while IFS=$'\t' read -r k v; do printf -v "$k" '%s' "$v"; done <<<"$pats"
export LC_ALL=C.UTF-8

findings=0
allowed=0
declare -A allow_hit=()

# allowed <scan-id> <rel-path>: rc 0 when scripts/vet-allowlist.txt lists the pair
allowed() {
  [ -f "$ALLOW" ] || return 1
  awk -v s="$1" -v p="$2" '$1 == s && $2 == p { found = 1 } END { exit !found }' "$ALLOW"
}

# emit <scan-id> <grep -n output lines on stdin, "path:line:text">
emit() {
  local scan="$1" line path
  while IFS= read -r line; do
    path="${line%%:*}"
    if allowed "$scan" "$path"; then
      allowed=$((allowed + 1))
      allow_hit["$scan $path"]=1
    else
      findings=$((findings + 1))
      echo "FINDING [$scan] ${line:0:240}"
    fi
  done
}

cd "$ROOT" || exit 1
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  mapfile -t all_files < <(git ls-files -co --exclude-standard | LC_ALL=C sort)
else
  mapfile -t all_files < <(find . -type f -not -path './.git/*' -not -path './.tools/*' | sed 's|^\./||' | LC_ALL=C sort)
fi
shipped=()
for f in "${all_files[@]}"; do
  [ -f "$f" ] || continue
  case "$f" in plugins/* | templates/*) shipped+=("$f") ;; esac
done
md=()
code=()
pkg=()
json=()
for f in "${shipped[@]}"; do
  case "$f" in
    *.md) md+=("$f") ;;
    *.js | *.mjs | *.cjs | *.ts | *.mts) code+=("$f") ;;
    *.json) json+=("$f") ;;
  esac
  [ "$(basename "$f")" = package.json ] && pkg+=("$f")
done

# rg, as the vet skill's vet-scan.mts: BSD grep (macOS) has no -P, and grep's error was hidden, so the gate passed blind.
scan() { # scan <scan-id> <-P|-iP|-E> <pattern> <files...>; a binary file is skipped (grep -I did that)
  local id="$1" flags="$2" pat="$3" out rc
  shift 3
  [ "$flags" = -E ] && flags="" # rg's default engine reads these ERE patterns; rg -E is --encoding
  [ $# -gt 0 ] || return 0
  out="$(rg --no-config -Hn ${flags:+"$flags"} -e "$pat" -- "$@")"
  rc=$?
  if [ "$rc" -gt 1 ]; then
    findings=$((findings + 1))
    echo "FAIL [$id] rg exited $rc: the scan did not run"
  fi
  emit "$id" < <(grep -v '^[^:]*: binary file matches (found ' <<<"$out" | grep -v '^$')
}

existing=()
for f in "${all_files[@]}"; do [ -f "$f" ] && existing+=("$f"); done

# 1. Hidden unicode (pattern in vet-scan.mts)
scan hidden-unicode -P "$VET_UNICODE" "${existing[@]}"
# 2. Hidden blocks and encoded payloads in prompt files (pattern in vet-scan.mts)
scan hidden-block -E "$VET_HIDDEN_BLOCK" "${md[@]}"
# 3. Config-surface attacks (pattern in vet-scan.mts)
scan config-surface -P "$VET_CONFIG_SURFACE" "${shipped[@]}"
# 3b. JSON spread over lines: mutable MCP refs and a bare "Bash" allow rule (pattern in vet-scan.mts)
for f in "${json[@]}"; do
  emit config-surface < <(jq -r --arg f "$f" "$VET_MCP_JQ"' | "\($f):1:\(.)"' "$f" 2>/dev/null)
done
# 4. Injection phrasing in prompt files (pattern in vet-scan.mts)
scan injection -iP "$VET_INJECTION" "${md[@]}"
# Scans 5 (persistence) and 6 (scripts) are for external repos (vet-scan.mts runs them); the kit legitimately does both, so the gate numbers its own from 7.
# 7. Node: child processes, network modules, dynamic code
scan node -P 'child_process|require\(\s*["'"'"'](node:)?(https?|net)["'"'"']\)|from\s+["'"'"'](node:)?(https?|net)["'"'"']|\bfetch\s*\(|undici|\beval\s*\(|new\s+Function\b' "${code[@]}"
# 8. Personal paths: a real home directory leaks a username (placeholders like user, dev, <name> pass)
ph='(?:user|me|dev|runner|you|name|example|Public)'
scan personal-path -P "/home/(?!$ph/)[a-z_][a-z0-9._-]*/|/Users/(?!$ph/)[A-Za-z][^/\s]*/|[A-Za-z]:\\\\{1,2}Users\\\\{1,2}(?!$ph\\\\)[A-Za-z][^\\\\\s\"]*\\\\" "${existing[@]}"
# 9. npm lifecycle scripts
for f in "${pkg[@]}"; do
  emit npm-lifecycle < <(jq -r --arg f "$f" '(.scripts // {}) | to_entries[]
    | select(.key | IN("preinstall", "install", "postinstall"))
    | "\($f):1:scripts.\(.key) = \(.value)"' "$f" 2>/dev/null)
done

if [ -f "$ALLOW" ]; then
  while read -r s p _; do
    case "$s" in "" | \#*) continue ;; esac
    [ -n "${allow_hit["$s $p"]:-}" ] || echo "note: allowlist entry matched nothing: $s $p"
  done <"$ALLOW"
fi

echo "vet-static: $findings finding(s), $allowed allowlisted (${#existing[@]} files, ${#shipped[@]} shipped)"
[ "$findings" = 0 ]
