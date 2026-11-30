#!/usr/bin/env bash
# Runs the kit CI gates (spec §9.3) locally, AK_PARALLEL_JOBS at a time, printed in gate order, continuing past failures; only `modules` skips (no claude).
# Compact output (a pass is one line, a failure its last 30 lines plus the log path) when Claude Code
# runs it (CLAUDECODE=1) with stdout not a TTY, or AK_COMPACT_QUALITY_LOGS=1; AK_VERBOSE=1 forces the full output.
# Usage: ci-local.sh [--root DIR] [gate ...]   (no gate = all; names listed in GATES below; AK_SKIP_GATES="g ..." drops gates, named in the summary)
set -u
KIT="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$KIT"
if [ "${1:-}" = "--root" ]; then
  ROOT="$(cd "$2" && pwd)"
  shift 2
fi
S="$KIT/scripts"
GATES=(syntax shellcheck manifests modules lib-identical hook-headers ts-typecheck ts-unit skills hook-tests hook-fixtures-node hook-mutate gate-selftests context-audit reflect doctor check-all spec-bins citations startup-numbers startup-reviews work-state pr-wait forge forge-gitlab resolver graders vet-static standalone-skills
  secrets pins smoke-install constitution changelog-entry commit-attribution landscape public-export)

shell_files() { # every tracked .sh plus bash-shebang executables in plugins/*/bin/
  (cd "$ROOT" && {
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      git ls-files -co --exclude-standard -- '*.sh'
    else
      find . -name '*.sh' -not -path './.git/*' -not -path './.tools/*' | sed 's|^\./||' # no -printf: BSD find
    fi
    for f in plugins/*/bin/*; do
      [ -f "$f" ] && head -n1 "$f" | grep -qE '^#!.*\b(ba)?sh\b' && echo "$f"
    done
  } | LC_ALL=C sort -u)
}

gate_syntax() {
  local bad=0 n=0 f
  while IFS= read -r f; do
    n=$((n + 1))
    bash -n "$ROOT/$f" || { bad=$((bad + 1)); echo "FAIL bash -n $f"; }
  done < <(shell_files)
  echo "syntax: $((n - bad)) ok, $bad failed"
  # A pushed merge left markers in a CHANGELOG once (#97); no other gate reads Markdown that strictly.
  if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 &&
    git -C "$ROOT" grep -nE '^(<<<<<<<|>>>>>>>)( |$)'; then
    echo "FAIL merge conflict markers (above)"; bad=$((bad + 1))
  fi
  [ "$bad" = 0 ]
}

gate_shellcheck() {
  local files sc="$KIT/.tools/shellcheck"
  [ -x "$sc" ] || sc="$(command -v shellcheck)" || { echo "FAIL shellcheck not found (.tools/ or PATH)"; return 1; }
  mapfile -t files < <(shell_files)
  (cd "$ROOT" && "$sc" "${files[@]}") || return 1
  echo "shellcheck: ${#files[@]} file(s) clean"
}

gate_manifests() {
  local bad=0 mp="$ROOT/.claude-plugin/marketplace.json" name src dir got
  claude plugin validate --strict "$mp" || bad=$((bad + 1))
  # validate passes even when a relative source folder is missing, so check each folder here
  while IFS=$'\t' read -r name src; do
    dir="$ROOT/${src#./}"
    if [ ! -d "$dir" ]; then
      bad=$((bad + 1))
      echo "FAIL $name: source folder $src does not exist"
      continue
    fi
    claude plugin validate --strict "$dir" || { bad=$((bad + 1)); echo "FAIL $name: plugin validate"; }
    got="$(jq -r '.name // empty' "$dir/.claude-plugin/plugin.json" 2>/dev/null)"
    [ "$got" = "$name" ] || { bad=$((bad + 1)); echo "FAIL $name: plugin.json name is '$got'"; }
    jq -e '.version | type == "string"' "$dir/.claude-plugin/plugin.json" >/dev/null 2>&1 \
      || { bad=$((bad + 1)); echo "FAIL $name: plugin.json has no version"; }
  done < <(jq -r '.plugins[] | select(.source | type == "string") | [.name, .source] | @tsv' "$mp")
  # the kit's own commits and PRs carry no AI attribution (SPEC §9.3); selftest-gates.sh runs this filter.
  # The public tree has no .claude/ (SPEC §9.1): there the commit-attribution gate alone enforces it.
  local no_attr='.attribution | .commit == "" and .pr == "" and .sessionUrl == false'
  if [ ! -d "$ROOT/.claude" ]; then echo "manifests: attribution check skipped, no .claude/ in this tree"
  elif ! jq -e "$no_attr" "$ROOT/.claude/settings.json" >/dev/null 2>&1; then
    bad=$((bad + 1)); echo "FAIL .claude/settings.json: keep \"attribution\": {\"commit\": \"\", \"pr\": \"\", \"sessionUrl\": false}"
  fi
  echo "manifests: $bad failure(s)"
  [ "$bad" = 0 ]
}

gate_modules() { # every plugin whose hooks.json names a hooks module: validate, then its *.test.ts(x)
  command -v claude >/dev/null 2>&1 || { echo "modules: SKIP, claude is not on PATH (CI installs it)"; return 0; }
  local bad=0 n=0 hj dir
  for hj in "$ROOT"/plugins/*/hooks/hooks.json; do
    jq -e '(.modules // []) | length > 0' "$hj" >/dev/null 2>&1 || continue
    dir="${hj%/hooks/hooks.json}"
    n=$((n + 1))
    claude plugin validate --strict "$dir" >/dev/null 2>&1 \
      || { bad=$((bad + 1)); claude plugin validate --strict "$dir" 2>&1 | grep -E '✘|⚠|❯ ' | tail -n 20; echo "FAIL ${dir#"$ROOT"/}: plugin validate"; }
    claude plugin test "$dir" || { bad=$((bad + 1)); echo "FAIL ${dir#"$ROOT"/}: plugin test"; }
  done
  echo "modules: $n plugin(s) with a hooks module, $bad failure(s)"
  [ "$bad" = 0 ]
}

gate_hook_tests() {
  local rc=0 base=origin/develop
  # a clone of the public repository has main only
  git -C "$ROOT" rev-parse -q --verify "$base^{commit}" >/dev/null || base=origin/main
  "$S/test-hooks.sh" --root "$ROOT" || rc=1 # AK_HOOK_SHARD=<k>/<n> passes through: share k of the fixtures
  case "${AK_HOOK_SHARD:-1/}" in 1/*) ;; *) return "$rc" ;; esac # one share runs the rest
  "$S/test-hooks.sh" --root "$ROOT" --red-on-base "$base" || rc=1
  case "${OSTYPE:-}" in
    msys* | cygwin*) echo "hook-tests: --windows-jq skipped: on Git Bash it repeats the run above (jq is the native jq.exe here)" ;;
    *) "$S/test-hooks.sh" --root "$ROOT" --windows-jq || rc=1 ;; # every fixture again, as under Git Bash with jq.exe
  esac
  "$S/test-hooks.sh" --self-test || rc=1
  return "$rc"
}

gate_ts_typecheck() { # strict tsc over plugins/*/src and the skills' .mts scripts (Node runs the .ts as is; no build): docs/hooks-typescript.md
  local tsc="$KIT/node_modules/.bin/tsc"
  [ -f "$ROOT/tsconfig.json" ] || { echo "ts-typecheck: skipped, no tsconfig.json in this tree"; return 0; }
  [ -x "$tsc" ] || { echo "FAIL ts-typecheck: no $tsc (run npm ci in the kit checkout)"; return 1; }
  "$tsc" -p "$ROOT/tsconfig.json" || return 1
  echo "ts-typecheck: plugins/*/src and skill scripts typecheck clean"
}

gate_constitution() { # **Version** equals the newest (first) Version History entry; PR checker self-test passes
  local doc="$ROOT/docs/constitution.md" ver hist
  "$S/check-constitution-version.sh" --self-test || return 1
  [ -f "$doc" ] || { echo "constitution: skipped, no docs/constitution.md in this tree"; return 0; }
  ver="$(sed -n 's/^\*\*Version\*\*: *\([^ |]*\).*/\1/p' "$doc" | head -n1)"
  hist="$(sed -n '/^## Version History/,$s/^- \([^ ]*\) (.*/\1/p' "$doc" | head -n1)"
  [[ -n "$ver" && "$ver" = "$hist" ]] || { echo "FAIL constitution: Version '$ver' != newest history entry '$hist'"; return 1; }
  echo "constitution: version $ver matches history"
}

gate_landscape() { # the reference page builds: every skill, hook, bin and team has its reference.yaml row
  local out rc=0
  [ -f "$S/landscape/gen.py" ] || { echo "landscape: skipped, no reference page generator in this tree"; return 0; }
  out="$(mktemp -d "${TMPDIR:-/tmp}/ak-landscape.XXXXXX")"
  python3 -I "$S/landscape/gen.py" "$ROOT" "$out/landscape.html" || rc=1
  # What changed: the section exists and holds each plugin's first Unreleased bullet (first line, tags stripped)
  [ "$rc" = 0 ] && { python3 -I - "$out/landscape.html" "$ROOT"/plugins/*/CHANGELOG.md <<'PY' || rc=1
import re, sys
from html.parser import HTMLParser
class Text(HTMLParser):
    parts = []
    def handle_data(self, d): self.parts.append(d)
page = open(sys.argv[1], encoding="utf-8").read()
t = Text(); t.feed(page); t.close()
text = " ".join("".join(t.parts).split())
bad = [] if 'id="changes"' in page else ["no What changed section"]
for f in sys.argv[2:]:
    m = re.search(r"^## Unreleased\n(.*?)(?=^## |\Z)", open(f, encoding="utf-8").read(), re.S | re.M)
    first = re.search(r"^- (.*)", m.group(1), re.M) if m else None
    if first and " ".join(re.sub(r"[`*]", "", first.group(1)).split()) not in text:
        bad.append(f"{f}: first Unreleased bullet missing from What changed")
print("\n".join(bad) or "landscape: What changed lists every plugin's Unreleased entries")
sys.exit(1 if bad else 0)
PY
  }
  rm -rf "$out"
  return "$rc"
}

gate_public_export() { # a dry-run publish of HEAD: the export holds no internal path, word or private plugin, and versions
  local out rc=0 x="$S/export/export-public.sh"
  [ -f "$x" ] || { echo "public-export: skipped, no export tooling in this tree"; return 0; }
  "$x" --self-test || return 1
  "$S/export/publish.sh" --self-test || return 1
  out="$(mktemp -d "${TMPDIR:-/tmp}/ak-export.XXXXXX")"
  (cd "$ROOT" && "$S/export/publish.sh" HEAD "$out/tree") || rc=1
  rm -rf "$out"
  return "$rc"
}

run_gate() {
  case "$1" in
    syntax) gate_syntax ;;
    shellcheck) gate_shellcheck ;;
    manifests) gate_manifests ;;
    lib-identical) "$S/check-lib-identical.sh" "$ROOT" ;;
    hook-headers) "$S/check-hook-headers.sh" "$ROOT" ;;
    skills) "$S/check-skills.sh" "$ROOT" ;;
    modules) gate_modules ;;
    hook-tests) gate_hook_tests ;;
    hook-mutate) "$S/test-hooks.sh" --root "$ROOT" --mutate ;;
    ts-typecheck) gate_ts_typecheck ;;
    ts-unit) node --test "$ROOT/tests/ts/*.test.mjs" ;;
    hook-fixtures-node) node "$S/run-hook-fixtures.mjs" --root "$ROOT" ;;
    gate-selftests) "$S/selftest-gates.sh" ;;
    context-audit) python3 "$ROOT/tests/audit/check.py" ;;
    reflect) python3 "$ROOT/tests/reflect/check.py" ;;
    doctor) "$ROOT/tests/doctor/check.sh" ;;
    check-all) "$ROOT/tests/check-all/check.sh" ;;
    spec-bins) "$ROOT/tests/spec-bins/check.sh" ;;
    citations) "$ROOT/tests/citations/check.sh" ;;
    startup-numbers) "$ROOT/tests/startup-numbers/check.sh" ;;
    startup-reviews) "$ROOT/tests/startup-reviews/check.sh" ;;
    work-state) "$ROOT/tests/work-state/check.sh" ;;
    pr-wait) "$ROOT/tests/pr-wait/check.sh" ;;
    forge) "$ROOT/tests/forge/check.sh" ;;
    forge-gitlab) "$ROOT/tests/forge/gitlab.sh" ;;
    resolver) "$S/test-resolver.sh" --root "$ROOT" && node "$ROOT/tests/workflows/gather-engine.test.mjs" "$ROOT" ;;
    graders) python3 "$ROOT/tests/graders/check.py" ;;
    vet-static) "$S/vet-static.sh" "$ROOT" && "$ROOT/tests/vet/check.sh" ;;
    standalone-skills) node "$ROOT/tests/standalone/check.mjs" "$ROOT" ;;
    secrets) "$S/check-template-vars.sh" "$ROOT" ;;
    pins) "$S/check-sha-pins.sh" "$ROOT" ;;
    smoke-install) "$S/smoke-install.sh" "$ROOT" ;;
    constitution) gate_constitution ;;
    landscape) gate_landscape ;;
    public-export) gate_public_export ;;
    changelog-entry) (cd "$ROOT" && "$S/check-changelog-entry.sh") ;;
    commit-attribution) (cd "$ROOT" && "$S/check-commit-attribution.sh") ;;
    *)
      echo "unknown gate '$1' (known: ${GATES[*]})"
      return 2
      ;;
  esac
}

# shellcheck source=_compact.sh
source "$S/_compact.sh"
ak_compact_mode ci-local

# Off Linux x86_64 (no pinned binaries) the gates use shellcheck/gitleaks/rg from the PATH (docs/setup.md).
"$S/tools.sh" || echo "ci-local: tools.sh failed; gates fall back to shellcheck/gitleaks/rg on the PATH"
export PATH="$PATH:$KIT/.tools" # last: a PATH rg wins; the pinned one serves a runner without it (the vet test needs rg)
# Git Bash: a native jq.exe writes CRLF unless given -b (ak-config passes it; vet-scan.mts drops the CR); the gates and tests
# call jq bare, so here jq is a -b wrapper (scripts/test-hooks.sh --windows-jq still proves the hooks pass -b).
case "${OSTYPE:-}" in msys* | cygwin*)
  mkdir -p "$KIT/.tools/jq-b" && printf '#!/bin/sh\nexec %q -b "$@"\n' "$(type -P jq)" >"$KIT/.tools/jq-b/jq" &&
    chmod +x "$KIT/.tools/jq-b/jq" && export PATH="$KIT/.tools/jq-b:$PATH" ;;
esac
[ $# -gt 0 ] || set -- "${GATES[@]}"
gates=("$@")
results=()
failed=0
for g in ${AK_SKIP_GATES:-}; do # gates a CI job cannot run on its OS; the job names each with its reason
  for i in "${!gates[@]}"; do [ "${gates[$i]}" = "$g" ] && unset 'gates[i]' && results+=("SKIP $g (AK_SKIP_GATES)"); done
done
gates=("${gates[@]}")

# Gates run AK_PARALLEL_JOBS at a time (default: half the CPUs; AK_PARALLEL_JOBS=1 is serial), each into its own log that is
# printed whole, in gate order. A SERIAL entry's gates share state, so they run one after another in one job.
JOBS="${AK_PARALLEL_JOBS:-$(( $(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 8) / 2 ))}" # default: half the CPUs, leaving the rest for the user
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || JOBS=1
SERIAL=(
  "manifests modules smoke-install" # the claude CLI: shared real ~/.claude state; modules may lay types/ into plugin dirs smoke-install copies
)
d="$(mktemp -d "${TMPDIR:-/tmp}/ak-ci-local.XXXXXX")"
trap 'rm -rf "$d"' EXIT
units=()
declare -A planned=()
for i in "${!gates[@]}"; do
  [ -z "${planned[$i]:-}" ] || continue
  u="$i"
  for grp in "${SERIAL[@]}"; do
    [[ " $grp " == *" ${gates[$i]} "* ]] || continue
    for ((j = i + 1; j < ${#gates[@]}; j++)); do
      [[ " $grp " == *" ${gates[$j]} "* ]] && u+=" $j" && planned[$j]=1
    done
  done
  units+=("$u")
done
run_unit() { # run_unit "<gate index> ...": each gate's output into $d/<i>.log, its seconds into $d/<i>.s, then its status into $d/<i>.rc
  local i rc t
  for i in $1; do
    rc=0 t=$SECONDS
    ak_run_gate "${gates[$i]}" run_gate "${gates[$i]}" >"$d/$i.log" 2>&1 </dev/null || rc=$?
    echo "$((SECONDS - t))" >"$d/$i.s"
    [ -z "${CI:-}" ] || echo "ci-local: ${gates[$i]} ended (rc $rc) after $((SECONDS - t)) s" >&2 # CI: a cancelled job's log still shows it
    echo "$rc" >"$d/$i.tmp" && mv "$d/$i.tmp" "$d/$i.rc"
  done
}
next=0
flush() { # print every finished gate not yet printed, in gate order
  while [ "$next" -lt "${#gates[@]}" ] && [ -e "$d/$next.rc" ]; do
    echo "=== ${gates[$next]}"
    cat "$d/$next.log" 2>/dev/null
    if [ "$(cat "$d/$next.rc")" = 0 ]; then
      results+=("PASS ${gates[$next]} ($(cat "$d/$next.s" 2>/dev/null) s)")
    else
      results+=("FAIL ${gates[$next]} ($(cat "$d/$next.s" 2>/dev/null) s)")
      failed=$((failed + 1))
    fi
    next=$((next + 1))
  done
}
running=0
for u in "${units[@]}"; do
  while [ "$running" -ge "$JOBS" ]; do
    wait -n
    running=$((running - 1))
    flush
  done
  run_unit "$u" &
  running=$((running + 1))
done
while [ "$next" -lt "${#gates[@]}" ]; do
  wait -n
  rc=$?
  flush
  [ "$rc" != 127 ] && continue # 127: no job left
  echo "ci-local: gate ${gates[$next]} did not finish" >>"$d/$next.log"
  echo 1 >"$d/$next.rc"
done
echo "=== summary"
printf '%s\n' "${results[@]}"
echo "ci-local: $((${#gates[@]} - failed)) passed, $failed failed${AK_SKIP_GATES:+, skipped: $AK_SKIP_GATES}"
[ "$failed" = 0 ]
