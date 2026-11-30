#!/usr/bin/env bash
# Gate: every plugins/*/src/lib.ts is byte-identical to scripts/lib.canonical.ts, every plugins/*/hooks/main.mjs to
# scripts/hooks-main.canonical.mjs and the bin/<name> of every plugins/*/src/bin/<name>.ts (but ak-doctor's) to
# scripts/bin-launcher.canonical. Usage: check-lib-identical.sh [ROOT]
set -u
ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
n=0
bad=0
check() { # check <canonical> <copy...>
  local canon="$1" f
  shift
  for f in "$@"; do
    [ -e "$f" ] || continue
    n=$((n + 1))
    [ -f "$canon" ] || { bad=$((bad + 1)); echo "FAIL ${f#"$ROOT"/}: ${canon#"$ROOT"/} missing"; continue; }
    if cmp -s "$canon" "$f"; then
      echo "PASS ${f#"$ROOT"/}"
    else
      bad=$((bad + 1))
      echo "FAIL ${f#"$ROOT"/} differs from ${canon#"$ROOT"/}"
    fi
  done
}
check "$ROOT/scripts/lib.canonical.ts" "$ROOT"/plugins/*/src/lib.ts
check "$ROOT/scripts/hooks-main.canonical.mjs" "$ROOT"/plugins/*/hooks/main.mjs
# every TypeScript bin (src/bin/<name>.ts, not a _helper) runs through the shared launcher bin/<name>
launchers=()
for f in "$ROOT"/plugins/*/src/bin/*.ts; do
  [ -e "$f" ] || continue
  # ak-doctor.ts runs from an sh preflight (bin/ak-doctor), not the launcher: the doctor must report a missing node
  case "$(basename "$f")" in _* | ak-doctor.ts) continue ;; esac
  b="${f%/src/bin/*}/bin/$(basename "$f" .ts)"
  if [ -f "$b" ]; then launchers+=("$b"); else bad=$((bad + 1)) n=$((n + 1)); echo "FAIL ${f#"$ROOT"/}: no launcher ${b#"$ROOT"/}"; fi
done
check "$ROOT/scripts/bin-launcher.canonical" "${launchers[@]}"
echo "check-lib-identical: $((n - bad)) identical, $bad differ ($n copies)"
[ "$bad" = 0 ]
