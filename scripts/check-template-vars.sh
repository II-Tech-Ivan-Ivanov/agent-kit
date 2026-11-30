#!/usr/bin/env bash
# Gate: no secret literals — JSON env values and secret-named keys under templates/ and plugins/ are
# ${VAR} references, token-shaped strings are rejected, then gitleaks. Usage: check-template-vars.sh [ROOT]
set -u
ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
GITLEAKS="${GITLEAKS:-$(cd "$(dirname "$0")/.." && pwd)/.tools/gitleaks}"
[ -x "$GITLEAKS" ] || GITLEAKS="$(command -v gitleaks || echo "$GITLEAKS")"
cd "$ROOT" || exit 1
bad=0
fail() { bad=$((bad + 1)); echo "FAIL $*"; }

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  mapfile -t files < <(git ls-files -co --exclude-standard -- templates plugins | LC_ALL=C sort)
else
  mapfile -t files < <(find templates plugins -type f 2>/dev/null | LC_ALL=C sort)
fi

# 1. JSON: env values strictly ${VAR}; secret-named keys ${VAR}, optionally after an auth scheme word
for f in "${files[@]}"; do
  [ -f "$f" ] || continue
  case "$f" in *.json) ;; *) continue ;; esac
  if ! jq empty "$f" 2>/dev/null; then
    fail "$f: invalid JSON"
    continue
  fi
  while IFS= read -r hit; do
    fail "$f: $hit"
  done < <(jq -r '
    def var: test("^\\$\\{[A-Z0-9_]+\\}$");
    def schemed: test("^((Bearer|Basic|Token|token) )?\\$\\{[A-Z0-9_]+\\}$");
    def secretkey: test("(?i)(secret|token|password|passwd|api[-_]?key|apikey|credential|private[-_]?key|authorization)");
    paths(type == "string") as $p
    | getpath($p) as $v
    | ($p | map(tostring)) as $s
    | if ($s | length) >= 2 and $s[-2] == "env" and ($v | var | not) then
        "\($s | join(".")) = \($v | .[0:40]) — env values must match ^${[A-Z0-9_]+}$"
      elif ($s[-1] | secretkey) and ($v | schemed | not) and ($v != "") then
        "\($s | join(".")) = \($v | .[0:40]) — secret-named key must be a ${VAR} reference"
      else empty end' "$f")
done

# 2. Token-shaped literals anywhere under templates/ and plugins/
token_re='sk-ant-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9]{32,}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|sbp_[a-f0-9]{40}|re_[A-Za-z0-9]{8}_[A-Za-z0-9]{20,}|eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----'
existing=()
for f in "${files[@]}"; do [ -f "$f" ] && existing+=("$f"); done
if [ "${#existing[@]}" -gt 0 ]; then
  while IFS= read -r hit; do
    fail "token-shaped literal: ${hit:0:160}"
  done < <(grep -HnIE -e "$token_re" -- "${existing[@]}" 2>/dev/null)
fi
echo "check-template-vars: $bad finding(s) in ${#existing[@]} files under templates/ and plugins/"

# 3. gitleaks over the working tree and, inside a git repo, the history
if [ ! -x "$GITLEAKS" ]; then
  echo "FAIL gitleaks not found at $GITLEAKS or on the PATH (run scripts/tools.sh)"
  exit 1
fi
cfg=()
[ -f "$ROOT/.gitleaks.toml" ] && cfg=(--config "$ROOT/.gitleaks.toml")
if ! "$GITLEAKS" dir "${cfg[@]}" --no-banner --redact --log-level warn "$ROOT"; then
  fail "gitleaks dir: leaks found"
fi
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  "$GITLEAKS" git "${cfg[@]}" --no-banner --redact --log-level warn "$ROOT" || fail "gitleaks git: leaks found"
fi
echo "check-template-vars: $bad failure(s) total"
[ "$bad" = 0 ]
