#!/usr/bin/env bash
# Proves ak-check-citations (ak-team) on a toy repository: a findings file whose citations hold passes; each planted
# problem (missing path, line past the end, snippet not in the file, no path:line, no Evidence) is one FAIL line and
# exit 1; findings outside `## Findings`, `## ` lines inside a code fence (nested fences too) and a file without
# findings are not checked; an unclosed fence and `### Finding` without `## Findings` fail; paths with [ ] ( ) count and
# a link, parenthesis or bold around a cite is dropped; double-backtick Evidence is read whole; `--list` prints one row
# per finding with its anchor; `--dups` pairs containing snippets on one path. Also /tech.audit's follow-through bins:
# ak-evidence-status (present across lines and files / gone with the removing commit) and ak-audit-dir (folder,
# previous fix queue, a non-Latin topic's own slug).
# Run by `ci-local.sh citations`.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$KIT/plugins/ak-team/bin/ak-check-citations"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/ak-citations.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
fail=0
check() { # check <label> <command...>
  local l="$1"
  shift
  if "$@"; then echo "PASS $l"; else fail=1; printf 'FAIL %s; output:\n%s\n' "$l" "$out"; fi
}
run() { out=$("$BIN" --root "$tmp/repo" "$@" 2>&1); rc=$?; }

mkdir -p "$tmp/repo/src"
printf 'export function total(items) {\n  return items.reduce((s, i) =>   s + i.price, 0);\n}\n' >"$tmp/repo/src/cart.js"
printf 'a\nb\n' >"$tmp/repo/Makefile"

cat >"$tmp/good.md" <<'MD'
# Quality Findings

## Findings

### Finding 1: Total ignores quantity {#finding-architect-quality-1}

- **Location**: `src/cart.js:2`
- **Current State**: the reducer adds one price per line
- **Evidence**: `return items.reduce((s, i) => s + i.price, 0);`
- **Severity**: high

### Finding 2: Two places

- **Location**: `src/cart.js:1-3`, `Makefile:2`
- **Evidence**: `b`

## Needs Validation

### Finding 9: not a finding
- **Location**: nowhere

## Summary

2 findings.
MD
run "$tmp/good.md"
check "citations that hold pass (exit 0)" test "$rc" = 0
check "summary counts the two findings" grep -qF '2 finding(s), 0 broken' <<<"$out"

cat >"$tmp/bad.md" <<'MD'
## Findings

### Finding 1: Missing file
- **Location**: `src/gone.js:4`
- **Evidence**: `x`

### Finding 2: Past the end
- **Location**: `src/cart.js:2-9`
- **Evidence**: `export function total`

### Finding 3: Invented snippet
- **Location**: `src/cart.js:2`
- **Evidence**: `return items.map(i => i.price)`

### Finding 4: No line
- **Location**: src/cart.js, the reducer

### Finding 5: No evidence
- **Location**: `src/cart.js:1`

### Finding 6: Outside the repo
- **Location**: `../etc/passwd:1`
- **Evidence**: `root`

## Summary
MD
run "$tmp/bad.md"
check "planted problems exit 1" test "$rc" = 1
check "missing path" grep -qF 'Finding 1: Missing file: src/gone.js does not exist' <<<"$out"
check "line past the end" grep -qF 'src/cart.js:2-9 is outside the file (3 lines)' <<<"$out"
check "snippet not found" grep -qF 'Finding 3: Invented snippet: Evidence snippet not found' <<<"$out"
check "no path:line" grep -qF 'Finding 4: No line: no path:line in Location' <<<"$out"
check "no evidence" grep -qF 'Finding 5: No evidence: no Evidence snippet' <<<"$out"
check "path outside the repository" grep -qF 'is not a path inside the repository' <<<"$out"
check "six broken, each with its file:line" grep -qF '6 finding(s), 6 broken' <<<"$out"
check "FAIL lines name the findings file line" grep -qF "FAIL $tmp/bad.md:3 Finding 1" <<<"$out"

mkdir -p "$tmp/repo/pages/jobs" "$tmp/repo/app/(g)"
echo 'const id = useRoute().params.id' >"$tmp/repo/pages/jobs/[id].vue"
echo 'export default function P() {}' >"$tmp/repo/app/(g)/p.ts"
cat >"$tmp/routes.md" <<'MD'
## Findings

### Finding 1: Dynamic route
- **Location**: `pages/jobs/[id].vue:1`
- **Evidence**: `const id = useRoute().params.id`

### Finding 2: Route group
- **Location**: `app/(g)/p.ts:1`
- **Evidence**: `export default function P() {}`
MD
run "$tmp/routes.md"
check "paths with [ ] ( ) pass (exit 0)" test "$rc" = 0
check "both route findings counted" grep -qF '2 finding(s), 0 broken' <<<"$out"

cat >"$tmp/fence.md" <<'MD'
## Findings

### Finding 1: Setup block
- **Location**: `Makefile:1`
- **Current State**:

```
## setup
a
```

- **Evidence**: `a`

### Finding 2: Cites a missing file
- **Location**: `nope.sh:9`
- **Evidence**: `x`
MD
run "$tmp/fence.md"
check "a ## line inside a fence is not a heading (exit 1)" test "$rc" = 1
check "only Finding 2 fails" test "$(grep -c '^FAIL' <<<"$out")" = 1
check "the FAIL names Finding 2" grep -qF 'Finding 2: Cites a missing file: nope.sh does not exist' <<<"$out"
check "both fenced findings counted" grep -qF '2 finding(s), 1 broken' <<<"$out"

cat >"$tmp/nested.md" <<'MD'
## Findings

### Finding 1: Nested fence
- **Location**: `Makefile:1`
- **Current State**:

````markdown
```
## not a heading
```
````

- **Evidence**: `a`

### Finding 2: After the nested fence
- **Location**: `src/nope.js:9`
- **Evidence**: `x`
- **Severity**: critical
MD
run "$tmp/nested.md"
check "a 3-backtick line does not close a 4-backtick fence: the FAIL names Finding 2" grep -qF 'Finding 2: After the nested fence: src/nope.js does not exist' <<<"$out"
run --list "$tmp/nested.md"
check "--list keeps the finding after a nested fence" test "$(grep -c "^$tmp/nested.md" <<<"$out")" = 2

printf '## Findings\n\n### Finding 1: Open\n- **Location**: `Makefile:1`\n- **Evidence**: `a`\n\n```\nstray\n' >"$tmp/unclosed.md"
run "$tmp/unclosed.md"
check "an unclosed fence fails (exit 1)" test "$rc" = 1
check "the FAIL names the fence line" grep -qF "FAIL $tmp/unclosed.md:7: unclosed code fence" <<<"$out"
run --list "$tmp/unclosed.md"
check "--list exits 1 on an unclosed fence" test "$rc" = 1

printf '## Key Findings\n\n### Finding 1: Lost\n- **Location**: `src/nope.js:9`\n- **Evidence**: `x`\n' >"$tmp/nosec.md"
run "$tmp/nosec.md"
check "### Finding without a ## Findings section fails (exit 1)" test "$rc" = 1
check "the FAIL says the section is missing" grep -qF 'no ## Findings section' <<<"$out"

cat >"$tmp/wrapped.md" <<'MD'
## Findings

### Finding 1: Link
- **Location**: [src/cart.js:2](../src/cart.js#L2)
- **Evidence**: `return items.reduce`

### Finding 2: Parenthesis
- **Location**: the handler (src/cart.js:2)
- **Evidence**: `return items.reduce`

### Finding 3: Bold
- **Location**: **src/cart.js:2**
- **Evidence**: `return items.reduce`
MD
run "$tmp/wrapped.md"
check "cites in a link, parentheses or bold pass" grep -qF '3 finding(s), 0 broken' <<<"$out"

# shellcheck disable=SC2016 # the backticks and ${id} are file content
printf 'const url = `/api/${id}`;\n' >"$tmp/repo/src/url.js"
# shellcheck disable=SC2016
printf '## Findings\n\n### Finding 1: Url\n- **Location**: `src/url.js:1`\n- **Evidence**: ``const url = `/api/${id}`;``\n' >"$tmp/ticks.md"
run "$tmp/ticks.md"
check "double-backtick Evidence passes" grep -qF '1 finding(s), 0 broken' <<<"$out"
run --list "$tmp/ticks.md"
# shellcheck disable=SC2016
check "double-backtick Evidence is the whole line" grep -qF '	const url = `/api/${id}`;	' <<<"$out"

printf '## Findings\n\n### Finding 1: A\n- **Location**: `src/cart.js:2`\n- **Evidence**: `S + i.price`\n' >"$tmp/dupa.md"
printf '## Findings\n\n### Finding 4: B\n- **Location**: `src/cart.js:1-3`, `Makefile:2`\n- **Evidence**: `return items.reduce((s, i) => s + i.price, 0);`\n\n### Finding 5: C\n- **Location**: `Makefile:2`\n- **Evidence**: `b`\n' >"$tmp/dupb.md"
run --dups "$tmp/dupa.md" "$tmp/dupb.md"
check "--dups pairs containing snippets on one path" test "$out" = "$tmp/dupa.md	3	$tmp/dupb.md	3"

run --list "$tmp/good.md"
check "--list exits 0" test "$rc" = 0
check "--list prints one row per finding" test "$(wc -l <<<"$out")" -eq 2
check "--list row has file, line, title, Location, Severity, Evidence, anchor" grep -qxF "$tmp/good.md	5	Finding 1: Total ignores quantity	\`src/cart.js:2\`	high	return items.reduce((s, i) => s + i.price, 0);	finding-architect-quality-1" <<<"$out"
check "--list row without an anchor ends with an empty column" grep -qxF "$tmp/good.md	12	Finding 2: Two places	\`src/cart.js:1-3\`, \`Makefile:2\`		b	" <<<"$out"
check "--list leaves out Needs Validation" eval '! grep -q "Finding 9" <<<"$out"'

printf '# Research\n\n## Summary\n\nnothing cited\n' >"$tmp/research.md"
run "$tmp/research.md"
check "a file without findings passes" test "$rc" = 0

run
check "no file is a usage error (exit 2)" test "$rc" = 2

# ak-evidence-status: a committed line with a quote and extra spaces is present, then gone with the removing commit.
EVS="$KIT/plugins/ak-team/bin/ak-evidence-status"
g="$tmp/git"
mkdir -p "$g"
git -C "$g" init -q
printf 'keep\nif (x ===   '"'"'a'"'"') run();\n' >"$g/a.js"
git -C "$g" add a.js
git -C "$g" -c user.name=t -c user.email=t@t commit -qm 'add a'
printf 'a.js\tif (x === '"'"'a'"'"') run();\nmissing.js\tnothing\n' >"$tmp/rows.tsv"
out=$("$EVS" --root "$g" "$tmp/rows.tsv" 2>&1)
rc=$?
check "evidence-status exits 0" test "$rc" = 0
check "spacing-normalized evidence with a quote is present" grep -qxF "a.js	present" <<<"$out"
check "a missing file is gone" grep -qxF "missing.js	gone	commit not found" <<<"$out"
printf 'keep\n' >"$g/a.js"
git -C "$g" -c user.name=t -c user.email=t@t commit -qam 'drop the quoted line'
sha=$(git -C "$g" log -n1 --format=%h)
out=$("$EVS" --root "$g" "$tmp/rows.tsv" 2>&1)
check "removed evidence is gone with the removing commit" grep -qxF "a.js	gone	$sha \"drop the quoted line\"" <<<"$out"
printf 'if (a[0].b) {\n  return x;\n}\n' >"$g/f.js"
echo 'only in b' >"$g/b.js"
git -C "$g" add f.js b.js
git -C "$g" -c user.name=t -c user.email=t@t commit -qm 'add f'
printf 'f.js\tif (a[0].b) { return x; }\na.js,b.js\tonly in b\n' >"$tmp/multi.tsv"
out=$("$EVS" --root "$g" "$tmp/multi.tsv" 2>&1)
check "evidence joining a 3-line block is present" grep -qxF "f.js	present" <<<"$out"
check "evidence in the second of several files is present" grep -qxF "a.js,b.js	present" <<<"$out"
printf 'a.js\t \n' >"$tmp/empty.tsv"
"$EVS" --root "$g" "$tmp/empty.tsv" >/dev/null 2>&1
check "an empty evidence is a usage error (exit 2)" test "$?" = 2

# ak-audit-dir: today's folder (with a -N on collision) and the newest earlier fix queue of the same slug (fixture
# dates lie before today: 01_12_2025 is newer than 30_11_2025 although it sorts first as text).
AD="$KIT/plugins/ak-team/bin/ak-audit-dir"
r="$(cd "$tmp" && pwd)/audit" # ak-audit-dir prints a normalised path; macOS TMPDIR ends in a slash
today=15_06_2030 # a fixed clock for ak-audit-dir's `date +%d_%m_%Y` (a run across midnight read two days)
mkdir -p "$tmp/clock"
printf '#!/bin/sh\n[ "$*" = +%%d_%%m_%%Y ] && { echo %s; exit 0; }\nexec %s "$@"\n' "$today" "$(command -v date)" >"$tmp/clock/date"
chmod +x "$tmp/clock/date"
export PATH="$tmp/clock:$PATH"
mkdir -p "$r/docs/tech-audit/30_11_2025-auth-handling" "$r/docs/tech-audit/01_12_2025-auth-handling" \
  "$r/docs/tech-audit/01_12_2025-auth-handling-2" "$r/docs/tech-audit/02_01_2026-other" "$r/docs/audit/15_06_2025-auth-handling"
for d in 30_11_2025-auth-handling 01_12_2025-auth-handling 01_12_2025-auth-handling-2 02_01_2026-other; do
  : >"$r/docs/tech-audit/$d/fix-queue.md"
done
: >"$r/docs/audit/15_06_2025-auth-handling/fix-queue.md"
out=$("$AD" --root "$r" 'Auth & Handling')
check "audit-dir creates today's folder" test -d "$r/docs/tech-audit/$today-auth-handling"
check "audit-dir dir is absolute" test "$(jq -r .dir <<<"$out")" = "$r/docs/tech-audit/$today-auth-handling"
check "prev: newest by date in the name, then the -N suffix" \
  test "$(jq -r .prev <<<"$out")" = "$r/docs/tech-audit/01_12_2025-auth-handling-2/fix-queue.md"
check "prev under docs/tech-audit is not legacy" test "$(jq -r .legacy <<<"$out")" = false
: >"$r/docs/tech-audit/$today-auth-handling/fix-queue.md"
out=$("$AD" --root "$r" auth handling)
check "a second run today gets -2" test "$(jq -r .dir <<<"$out")" = "$r/docs/tech-audit/$today-auth-handling-2"
check "a second run today follows the first" \
  test "$(jq -r .prev <<<"$out")" = "$r/docs/tech-audit/$today-auth-handling/fix-queue.md"
r2="$(cd "$tmp" && pwd)/legacy"
mkdir -p "$r2/docs/audit/15_06_2026-general-audit"
: >"$r2/docs/audit/15_06_2026-general-audit/fix-queue.md"
out=$("$AD" --root "$r2")
check "empty topic is general-audit" test "$(jq -r .dir <<<"$out")" = "$r2/docs/tech-audit/$today-general-audit"
check "a docs/audit prev is legacy" test "$(jq -r '"\(.legacy) \(.prev)"' <<<"$out")" = "true $r2/docs/audit/15_06_2026-general-audit/fix-queue.md"
: >"$r2/docs/tech-audit/$today-general-audit/fix-queue.md"
out=$("$AD" --root "$r2" аутентификация)
check "a topic with no a-z0-9 gets its own topic-<cksum> slug" \
  eval '[[ $(jq -r .dir <<<"$out") =~ ^$r2/docs/tech-audit/$today-topic-[0-9]+$ ]]'
check "a topic with no a-z0-9 does not follow general-audit" test "$(jq -r .prev <<<"$out")" = null
out=$("$AD" --root "$tmp/none-such" 2>&1)
check "audit-dir without a root folder exits 2" test "$?" = 2
out=$("$AD" --root "$r" topic-with-no-history)
check "no earlier queue: prev is null" test "$(jq -r .prev <<<"$out")" = null
r3="$tmp/race"
mkdir -p "$r3"
for i in 1 2 3 4 5 6 7 8; do "$AD" --root "$r3" race >"$tmp/race.$i" & done
wait
check "runs started at once each get a folder of their own" \
  test "$(cat "$tmp"/race.? | jq -r .dir | sort -u | wc -l | tr -d ' ')" = 8

[ "$fail" = 0 ] && echo "citations: all cases passed"
exit "$fail"
