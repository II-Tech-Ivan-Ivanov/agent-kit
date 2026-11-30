#!/usr/bin/env bash
# Gate: every non-relative marketplace source pins a 40-char lowercase sha, every npx package in a
# templates/ or plugins/ JSON file is package@x.y.z, and every GitHub Actions `uses:` pins a commit sha
# with a `# vX.Y.Z` comment, checkout sets persist-credentials: false, outsider event text reaches run:
# or a prompt only through env:, permissions: is set, and no pull_request_target workflow checks out
# the PR head or refs/pull/<n> or uses actions/cache. Zero entries pass. Usage: check-sha-pins.sh [ROOT]
set -u
ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
cd "$ROOT" || exit 1
bad=0
fail() { bad=$((bad + 1)); echo "FAIL $*"; }
mp=.claude-plugin/marketplace.json
[ -f "$mp" ] || { echo "FAIL $mp missing"; exit 1; }
jq empty "$mp" 2>/dev/null || { echo "FAIL $mp: invalid JSON"; exit 1; }

n="$(jq '[.plugins[]? | select(.source | type == "object")] | length' "$mp")"
while IFS= read -r hit; do fail "$mp: $hit"; done < <(jq -r '
  .plugins[]? | select(.source | type == "object")
  | select((.source.sha // "") | test("^[0-9a-f]{40}$") | not)
  | "\(.name): source \(.source.source // "?") must pin \"sha\" to a full 40-char lowercase commit"' "$mp")
while IFS= read -r hit; do fail "$mp: $hit"; done < <(jq -r '
  .plugins[]? | select(.source | type == "string") | select(.source | startswith("./") | not)
  | "\(.name): string source \(.source) is neither ./relative nor sha-pinned"' "$mp")

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  mapfile -t files < <(git ls-files -co --exclude-standard -- 'templates/*.json' 'plugins/*.json' | LC_ALL=C sort)
else
  mapfile -t files < <(find templates plugins -type f -name '*.json' 2>/dev/null | LC_ALL=C sort)
fi
npx=0
for f in "${files[@]}"; do
  [ -f "$f" ] || continue
  while IFS=$'\t' read -r where pkg; do
    npx=$((npx + 1))
    [[ "$pkg" =~ ^(@[a-z0-9._-]+/)?[a-z0-9._-]+@[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
      || fail "$f: $where npx package '$pkg' is not pinned as package@x.y.z"
  done < <(jq -r '
    paths(objects) as $p | getpath($p)
    | select(.command? == "npx" and (.args? | type == "array"))
    | [($p | map(tostring) | join(".")), ([.args[] | select(type == "string" and (startswith("-") | not))][0] // "")]
    | @tsv' "$f" 2>/dev/null)
done
uses=0
# shipped workflow templates get the same rules: consumers copy them verbatim
for f in .github/workflows/*.yml .github/workflows/*.yaml plugins/*/templates/workflows/*.yml plugins/*/templates/workflows/*.yaml; do
  [ -f "$f" ] || continue
  while IFS=: read -r ln line; do
    uses=$((uses + 1))
    ref="$(sed -E 's/^[[:space:]-]*uses:[[:space:]]*["'"'"']?([^"'"'"'[:space:]]+).*/\1/' <<<"$line")"
    case "$ref" in ./* | docker://*) continue ;; esac
    [[ "$ref" =~ @[0-9a-f]{40}$ ]] || fail "$f:$ln: '$ref' must pin a full 40-char commit sha"
    [[ "$line" =~ \#[[:space:]]*v[0-9]+(\.[0-9]+)*[[:space:]]*$ ]] || fail "$f:$ln: '$ref' needs a '# vX.Y.Z' comment"
  done < <(grep -nE '^[[:space:]-]*uses:' "$f")
  # each checkout step (until the next step or a shallower line) must set persist-credentials: false
  while IFS= read -r ln; do fail "$f:$ln: actions/checkout must set persist-credentials: false"; done < <(awk '
    function flush() { if (open && !ok) print start; open = 0 }
    { ind = match($0, /[^ ]/) - 1 }
    open && NF && (ind < sind || (ind == sind && $0 ~ /^ *- /)) { flush() }
    /^[ -]*uses:[^a-z]*actions\/checkout@/ { flush(); open = 1; ok = 0; start = NR; sind = match($0, /-/) ? match($0, /-/) - 1 : ind }
    open && /persist-credentials:[^a-z]*false/ { ok = 1 }
    END { flush() }' "$f")
  # text an outsider writes (titles, bodies, comments, branch names) reaches run: and prompts only via env:
  while IFS= read -r ln; do
    fail "$f:$ln: outsider event text (title, body, head_ref) inline; pass it through env: and quote the variable"
  done < <(awk '
    { ind = match($0, /[^ ]/) - 1 }
    envk >= 0 && NF && ind <= envk { envk = -1 }
    /^[ -]*env:[ ]*$/ { envk = match($0, /env:/) - 1; next }
    envk < 0 && $0 !~ /^[ -]*(#|if:)/ \
      && $0 ~ /\$\{\{[^}]*github\.(head_ref|event\.[A-Za-z0-9_.*]*(title|body|head_ref|head\.ref))([^A-Za-z0-9_]|$)/ { print NR }
    BEGIN { envk = -1 }' "$f")
  # permissions: at the top or on every job; shortcut: job keys are the first indent under jobs:
  missing="$(awk '
    { ind = match($0, /[^ ]/) - 1 }
    /^permissions:/ { top = 1 }
    /^[^ #]/ { injobs = ($0 ~ /^jobs:/); next }
    !injobs || !NF || /^ *#/ { next }
    jind < 0 { jind = ind }
    ind == jind { job = $1; sub(/:.*/, "", job); jobs[++n] = job; pind = -1; next }
    pind < 0 { pind = ind }
    ind == pind && /^ *permissions:/ { has[job] = 1 }
    BEGIN { jind = -1 }
    END { if (!top) for (i = 1; i <= n; i++) if (!has[jobs[i]]) printf "%s ", jobs[i] }' "$f")"
  [ -z "$missing" ] || fail "$f: set permissions: at the top or on every job (missing on: ${missing% })"
  if grep -qE '(^|[^a-z_])pull_request_target([^a-z_]|$)' "$f"; then
    grep -qE 'github\.event\.pull_request\.head\.(sha|ref)|github\.head_ref' "$f" \
      && fail "$f: pull_request_target workflow must not check out the PR head"
    while IFS=: read -r ln _; do
      fail "$f:$ln: pull_request_target workflow must not check out refs/pull/<n> (the PR's code)"
    done < <(grep -nE '^[^#]*refs/pull/' "$f")
    while IFS=: read -r ln _; do
      fail "$f:$ln: pull_request_target workflow must not use actions/cache (a PR can poison the base cache)"
    done < <(grep -nE '^[[:space:]-]*uses:[[:space:]]*["'"'"']?actions/cache(/[a-z]+)?@' "$f")
  fi
done
echo "check-sha-pins: $bad failure(s) ($n external marketplace source(s), $npx npx package(s), $uses action use(s))"
[ "$bad" = 0 ]
