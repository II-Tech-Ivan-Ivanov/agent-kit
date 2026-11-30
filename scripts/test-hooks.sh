#!/usr/bin/env bash
# Hook decision-table runner: pipes each tests/hooks/<plugin>/<hook>/[<group>/]<case>.json payload to its hook,
# compares the decision with .expect and checks fixture coverage. Format and modes: tests/README.md.
set -u
shopt -s extglob

KIT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SELF="$KIT_ROOT/scripts/test-hooks.sh"
ROOT="$KIT_ROOT"
SELF_TEST=0
RED_BASE=""
MUTATE=0
WINJQ=""
PORTED=0
targets=()

usage() {
  echo "usage: test-hooks.sh [--root DIR] [--self-test | --red-on-base REF | --mutate | --windows-jq | --ported] [case.json | dir ...]" >&2
  exit 64
}

while [ $# -gt 0 ]; do
  case "$1" in
    --root)
      [ $# -ge 2 ] || usage
      ROOT="$(cd "$2" 2>/dev/null && pwd)" || { echo "test-hooks: no such root: $2" >&2; exit 64; }
      shift 2
      ;;
    --self-test) SELF_TEST=1; shift ;;
    --mutate) MUTATE=1; shift ;;
    --windows-jq) WINJQ=1; shift ;;
    --ported) PORTED=1; shift ;;
    --red-on-base)
      [ $# -ge 2 ] || usage
      RED_BASE="$2"
      shift 2
      ;;
    -h | --help) usage ;;
    -*) usage ;;
    *) targets+=("$1"); shift ;;
  esac
done

command -v jq >/dev/null || { echo "test-hooks: jq is required" >&2; exit 1; }
command -v timeout >/dev/null || { echo "test-hooks: coreutils timeout is required" >&2; exit 1; }

FIXTURE_KEYS='["hook","setup","config","localConfig","env","payload","expect","reasonContains","noContext","shown","shownLacks","description","sweep","os"]'
# OS: a fixture's "os" names (Node's process.platform) where it runs; elsewhere it prints SKIP
case "${OSTYPE:-}" in msys* | cygwin*) OS=win32 ;; darwin*) OS=darwin ;; *) OS=linux ;; esac
HOOK_TIMEOUT="${AK_HOOK_TIMEOUT:-60}"
# Fixtures, coverage hooks and mutants run AK_PARALLEL_JOBS at a time (default: half the CPUs); AK_PARALLEL_JOBS=1 is serial.
JOBS="${AK_PARALLEL_JOBS:-$(( $(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 8) / 2 ))}" # default: half the CPUs, leaving the rest for the user
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || JOBS=1
passed=0
failed=0
# Runner-made files: generated cases, a gh that always fails (no case reaches GitHub) unless the case's env names
# its own canned gh script in AK_TEST_GH, a PATH without jq.
GEN="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-hookgen.XXXXXX")" && pwd -P)" # physical: macOS /var is /private/var, and git and lsof print that
trap 'rm -rf "$GEN"' EXIT
mkdir -p "$GEN/stub-bin"
printf '#!/bin/sh\n[ -n "${AK_TEST_GH:-}" ] && exec sh "$AK_TEST_GH" "$@"\necho "gh: not available in hook tests" >&2\nexit 1\n' \
  >"$GEN/stub-bin/gh"
chmod +x "$GEN/stub-bin/gh"
# setsid (util-linux) for fixture setups that start a detached process; macOS has none, perl does the same
command -v setsid >/dev/null ||
  printf '#!/bin/sh\nexec perl -MPOSIX -e '"'"'POSIX::setsid() > 0 or do { exit if fork; POSIX::setsid() }; exec @ARGV or die "setsid: $ARGV[0]: $!\\n"'"'"' "$@"\n' >"$GEN/stub-bin/setsid"
chmod +x "$GEN/stub-bin/"*
NOJQ=""
# --windows-jq: hooks run as under Git Bash with a native jq.exe, whose text-mode stdout turns each LF into
# CRLF unless given -b: OSTYPE=msys, and a jq in front of the real one that does just that.
if [ -n "$WINJQ" ]; then
  mkdir -p "$GEN/winjq-bin"
  printf '%s\n' '#!/usr/bin/env bash' 'set -o pipefail' \
    "for a in \"\$@\"; do case \"\$a\" in -b | --binary) exec $(printf %q "$(type -P jq)") \"\$@\" ;; esac; done" \
    "$(printf %q "$(type -P jq)") \"\$@\" | perl -pe 's/\\n/\\r\\n/'" >"$GEN/winjq-bin/jq"
  chmod +x "$GEN/winjq-bin/jq"
fi

# ---------------------------------------------------------------- self-test mode
if [ "$SELF_TEST" = 1 ]; then
  unset AK_HOOK_SHARD # the self-test's runs are whole
  st="$KIT_ROOT/tests/selftest"
  ok=0
  bad=0
  check() { if [ "$1" = 0 ]; then ok=$((ok + 1)); echo "SELFTEST PASS $2"; else bad=$((bad + 1)); echo "SELFTEST FAIL $2"; fi; }

  # Outer HOOK_* switches must never leak into a case: the toy deny cases still expect deny.
  out="$(HOOK_TOY=off HOOK_TOY_STOP=off HOOK_TOY_CONFIG=off "$SELF" --root "$st")"
  rc=$?
  printf '%s\n' "$out" | sed 's/^/  | /'
  check "$rc" "toy suite passes (outer HOOK_* switches exported and ignored)"

  for f in "$st"/must-fail/*.json; do
    [ -e "$f" ] || continue
    want="$(jq -r '.description // empty' "$f")"
    out="$("$SELF" --root "$st" "$f")"
    rc=$?
    if [ "$rc" != 0 ] && [ -n "$want" ] && grep -F -- "$want" <<<"$out" | grep -q '^FAIL '; then
      check 0 "must-fail $(basename "$f"): runner reported '$want'"
    else
      printf '%s\n' "$out" | sed 's/^/  | /'
      check 1 "must-fail $(basename "$f"): expected a FAIL line containing '$want' (rc=$rc)"
    fi
  done

  out="$(AK_PARALLEL_JOBS=1 "$SELF" --root "$st")"
  out2="$(AK_PARALLEL_JOBS=3 "$SELF" --root "$st")"
  if [ "$out" = "$out2" ]; then check 0 "AK_PARALLEL_JOBS=1 and AK_PARALLEL_JOBS=3 print the same lines"; else
    diff <(echo "$out") <(echo "$out2") | sed 's/^/  | /'
    check 1 "AK_PARALLEL_JOBS=1 and AK_PARALLEL_JOBS=3 print the same lines"
  fi

  out="$("$SELF" --root "$st/mismatch")"
  rc=$?
  if [ "$rc" != 0 ] && grep -q '^FAIL .*case names' <<<"$out"; then
    check 0 "fixture-folder vs hook name mismatch is reported"
  else
    printf '%s\n' "$out" | sed 's/^/  | /'
    check 1 "fixture-folder vs hook name mismatch is reported (rc=$rc)"
  fi

  out="$("$SELF" --root "$st/uncovered")"
  rc=$?
  if [ "$rc" != 0 ] && grep -q '^FAIL coverage .*HOOK_UNCOVERED' <<<"$out" \
    && grep -q '^FAIL coverage .*absent-config' <<<"$out"; then
    check 0 "coverage gaps are reported (missing switch case, missing absent-config case)"
  else
    printf '%s\n' "$out" | sed 's/^/  | /'
    check 1 "coverage gaps are reported (rc=$rc)"
  fi

  out="$("$SELF" --root "$st/gaps")"
  rc=$?
  if [ "$rc" != 0 ] && grep -q '^FAIL entry .*: empty stdin' <<<"$out" && grep -q '^FAIL entry .*: no jq on PATH' <<<"$out" \
    && grep -q '^FAIL entry .*: > 64 KB payload' <<<"$out" && grep -q '^FAIL entry plugins/g/bin/ak-gbin: no jq on PATH' <<<"$out"; then
    check 0 "a hook (also one hooks.json runs from bin/) that fails closed on empty stdin, without jq or on a > 64 KB payload is reported"
  else
    printf '%s\n' "$out" | sed 's/^/  | /'
    check 1 "entry gaps are reported (rc=$rc)"
  fi

  mkdir -p "$GEN/empty-root"
  out="$("$SELF" --root "$GEN/empty-root")"
  rc=$?
  out2="$("$SELF" "$GEN/empty-root")"
  rc2=$?
  if [ "$rc" != 0 ] && [ "$rc2" != 0 ] && grep -q '^FAIL .*no cases found' <<<"$out$out2"; then
    check 0 "a run that collects zero cases fails"
  else
    printf '%s\n' "$out" "$out2" | sed 's/^/  | /'
    check 1 "a zero-case run fails (rc=$rc, $rc2)"
  fi

  out="$("$SELF" --root "$st" --mutate)"
  rc=$?
  out2="$("$SELF" --root "$st/gaps" --mutate)"
  rc2=$?
  if [ "$rc" = 0 ] && grep -q '^PASS mutate .*toy-deny.sh:[0-9]* ask — killed' <<<"$out" \
    && [ "$rc2" != 0 ] && grep -q '^FAIL mutate plugins/g/hooks/g.sh:[0-9]* deny — survives' <<<"$out2"; then
    check 0 "mutate: every toy deny/ask is killed; an unguarded deny is named"
  else
    printf '%s\n' "$out" "$out2" | sed 's/^/  | /'
    check 1 "mutate (rc=$rc, $rc2)"
  fi

  # red on base: a fix commit's new fixture must fail on the merge-base hook
  r="$GEN/rob"
  mkdir -p "$r"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  cp -R "$st/plugins" "$st/tests" "$r/"
  g() { git -C "$r" -c user.name=t -c user.email=t@example.invalid "$@" >/dev/null 2>&1; }
  h="$r/plugins/selftest/hooks/toy-deny.sh"
  fx="$r/tests/hooks/selftest/toy-deny"
  g init -q -b main && g add -A && g commit -qm init && g checkout -q -b good \
    && sed -i.bak 's/^  \*sudo\*)/  *shred*) deny "toy: shred is blocked" ;;\n&/' "$h" && rm "$h.bak" \
    && jq '.payload.tool_input.command = "shred x" | .expect = "deny"' "$fx/plain-pass.json" >"$fx/deny-shred.json" \
    && g add -A && g commit -qm "fix(selftest): deny shred" && g checkout -q -b bad main \
    && echo '# reworded' >>"$h" && cp "$fx/plain-pass.json" "$fx/plain-pass-2.json" \
    && g add -A && g commit -qm "fix(selftest): reword"
  out="$(g checkout -q good && "$SELF" --root "$r" --red-on-base main)"
  rc=$?
  out2="$(g checkout -q bad && "$SELF" --root "$r" --red-on-base main)"
  rc2=$?
  if [ "$rc" = 0 ] && grep -q '^PASS red-on-base .*1 of 1 new fixture' <<<"$out" \
    && [ "$rc2" != 0 ] && grep -q '^FAIL red-on-base .*none of its 1 new fixture' <<<"$out2"; then
    check 0 "red on base: a fix fixture that fails on the base hook passes, one that passes there fails"
  else
    printf '%s\n' "$out" "$out2" | sed 's/^/  | /'
    check 1 "red on base (rc=$rc, $rc2)"
  fi
  g checkout -q -b split main && g checkout good -- plugins tests && g commit -qm "fix(selftest): deny shred (split out)" \
    && g checkout -q good && g merge -q --no-edit split
  out="$("$SELF" --root "$r" --red-on-base split)"
  rc=$?
  [ "$rc" = 0 ] && grep -q '^PASS red-on-base .*same as the base' <<<"$out"
  check $? "red on base: a fix that reached the base by another commit passes"
  out="$("$SELF" --root "$r" --red-on-base no-such-ref)" && grep -q '^red-on-base: skipped' <<<"$out"
  check $? "red on base: a clone without the base ref skips (the bad branch would fail)"

  echo "test-hooks self-test: $ok passed, $bad failed"
  [ "$bad" = 0 ]
  exit
fi

# ---------------------------------------------------------------- one case
# subst <string>: replace every literal {{PROJ}} with $proj
# shellcheck disable=SC2016 # jq program, not shell
jq_subst='def subst($p): if type == "string" then split("{{PROJ}}") | join($p) else . end;'

report() { # report <PASS|FAIL> <case> <detail>
  if [ "$1" = PASS ]; then passed=$((passed + 1)); else failed=$((failed + 1)); fi
  echo "$1 $2${3:+ — $3}"
}

# par <fn> <arg...>: runs `<fn> <arg>` for each arg, $JOBS at a time, each in a subshell with its own
# TMPDIR and stdout file; then prints the outputs in arg order and counts their PASS/FAIL lines.
par() {
  local fn="$1" d a i=0 n=0
  shift
  d="$(mktemp -d "$GEN/par.XXXXXX")"
  for a in "$@"; do
    [ "$n" -lt "$JOBS" ] || { wait -n; n=$((n - 1)); }
    mkdir "$d/$i.tmp"
    TMPDIR="$d/$i.tmp" "$fn" "$a" >"$d/$i" &
    i=$((i + 1)) n=$((n + 1))
  done
  wait
  for ((n = 0; n < i; n++)); do cat "$d/$n"; done >"$d/all"
  cat "$d/all"
  passed=$((passed + $(grep -c '^PASS ' "$d/all")))
  failed=$((failed + $(grep -c '^FAIL ' "$d/all")))
  rm -rf "$d"
}

# snap <dir>: one line per entry below <dir>; files carry size and mtime, so a rewrite shows (perl: BSD find has no -printf)
snap() {
  perl -MFile::Find -MTime::HiRes=lstat -e 'my $r = shift; find({no_chdir => 1, wanted => sub {
    return if $_ eq $r; (my $p = $_) =~ s{^\Q$r\E/}{}; my @s = lstat $_; my $t = -l $_ ? "l" : -d $_ ? "d" : "f";
    print $t eq "d" ? "$p\td\n" : "$p\t$t\t$s[7]\t$s[9]\n" }}, $r)' "$1" | LC_ALL=C sort
}

# writes_globs <hook>: its header's `writes: ${TMPDIR}/…` entries as extglob patterns relative to $TMPDIR
# (<name> and [optional] parts match anything, {a,b} either word); none = the hook may write nothing there.
writes_globs() {
  # BSD sed (macOS): no `{...}` without `;`, no \n in a replacement
  sed -n '2,4s/.*writes: *//p' "$1" | head -n1 | sed 's/ [a-z]*:.*//' | awk '{ gsub(/, /, "\n") } 1' \
    | sed -n 's|^\${TMPDIR}/||p' | sed -E 's/<[^>]*>/*/g; s/\[[^]]*\]/*/g; s/\{([^}]*)\}/@(\1)/g; s/,/|/g'
}

# ts_events <plugin dir> <check>: the events whose hooks.json command is `node ".../hooks/main.mjs" <event> ... <check>`,
# one per line. That registration is the per-hook switch: a hook it names is ported and runs as its TypeScript check
# (src/hooks/<check>.ts, loaded by the hooks/main.mjs launcher); any other runs as hooks/<check>.sh.
ts_events() {
  [ -f "$1/hooks/hooks.json" ] || return 0
  jq -r --arg c "$2" '.hooks // {} | to_entries[] | .value[]?.hooks[]? | if .args? then [.command] + .args else .command? // "" | split(" ") end
    | select(length > 3 and .[0] == "node" and (.[1] | test("/hooks/main\\.mjs\"?$")) and any(.[3:][]; . == $c)) | .[2]' \
    "$1/hooks/hooks.json" 2>/dev/null | awk '!seen[$0]++'
}

# ported_hooks: every ported hook as the fixture names it (plugins/<p>/hooks/<check>.sh), one per line.
ported_hooks() {
  local hj
  for hj in "$ROOT"/plugins/*/hooks/hooks.json; do
    [ -e "$hj" ] || continue
    jq -r --arg p "${hj#"$ROOT"/}" '.hooks // {} | to_entries[] | .value[]?.hooks[]? | if .args? then [.command] + .args else .command? // "" | split(" ") end
      | select(length > 3 and .[0] == "node" and (.[1] | test("/hooks/main\\.mjs\"?$"))) | .[3:][]
      | "\($p | sub("/hooks\\.json$"; ""))/\(.).sh"' "$hj" 2>/dev/null
  done | LC_ALL=C sort -u
}

# ts_src <hook>: the TypeScript source of a fixture's hook path: plugins/<p>/hooks/<check>.sh -> plugins/<p>/src/hooks/<check>.ts,
# plugins/<p>/bin/<name> -> plugins/<p>/src/bin/<name>.ts
ts_src() { local h="${1%.sh}" d; d="${h%/*}"; printf '%s/src/%s/%s.ts' "${d%/*}" "${d##*/}" "${h##*/}"; }

# run_case <fixture> [label] [stdin file] [hook PATH]: the last three serve the runner's generated cases.
run_case() {
  local f="$1" label="${2:-}" stdin_file="${3:-}" hook_path="${4:-}" rel hook expect want_reason hook_abs plugin_root
  local work proj tmp home rc got reason p q g ok shown="" shown_none shown_want shown_bad="" event plain src check
  local -a setup_cmds=() case_env=() baseline=() globs=() shown_lacks=() fx=() out=() entry=() tsev=()
  rel="${label:-${f#"$ROOT"/}}"

  if ! jq -e --argjson keys "$FIXTURE_KEYS" '
      type == "object"
      and (.hook | type == "string")
      and (.payload | type == "object")
      and (.expect | IN("deny", "ask", "block", "pass"))
      and ((.setup // []) | type == "array" and all(type == "string"))
      and ((.env // {}) | type == "object" and all(.[]; type == "string"))
      and ((.config // {}) | type == "object")
      and ((.localConfig // {}) | type == "object")
      and ((.reasonContains // "") | type == "string")
      and ((.sweep // false) | type == "boolean")
      and ((.noContext // false) | type == "boolean")
      and ((has("shown") | not) or (.shown | type == "string" or . == false))
      and ((.shownLacks // []) | type == "array" and all(type == "string"))
      and ((.os // ["linux"]) | type == "array" and length > 0 and all(IN("linux", "darwin", "win32")))
      and (keys - $keys | length == 0)' "$f" >/dev/null 2>&1; then
    report FAIL "$rel" "invalid fixture: needs hook, payload, expect (deny|ask|block|pass); allowed keys $FIXTURE_KEYS"
    return
  fi

  # every field in one jq call, NUL-separated, trailing newlines cut in jq as $(jq -r …) did (a bash ${v%%+(…)} is quadratic)
  mapfile -d '' fx < <(jq -j '[.hook, .expect, (.reasonContains // ""), (.noContext // false), (.shown == false),
    ((.shown | strings) // ""), ((.shownLacks // []) | map(. + "\n") | add // ""), has("config"), has("localConfig"),
    (.payload.hook_event_name | strings) // "", ((.os // []) | join(" "))] | .[] | tostring | sub("\n+\\z"; "") + "\u0000"' "$f")
  hook="${fx[0]}" expect="${fx[1]}" want_reason="${fx[2]}" no_context="${fx[3]}"
  shown_none="${fx[4]}" shown_want="${fx[5]}" event="${fx[9]}"
  mapfile -t shown_lacks < <(printf '%s' "${fx[6]}")
  hook_abs="$ROOT/$hook"
  if [ -n "${fx[10]}" ] && [[ " ${fx[10]} " != *" $OS "* ]]; then
    echo "SKIP $rel — runs on ${fx[10]} only"
    return
  fi

  if [[ "$f" == "$ROOT/tests/hooks/"* ]]; then
    local sub="${f#"$ROOT/tests/hooks/"}"
    local plugin="${sub%%/*}" folder hookbase
    # The hook folder is the one under the plugin; deeper folders only group cases by rule.
    folder="${sub#*/}"; folder="${folder%%/*}"
    hookbase="${hook##*/}"; hookbase="${hookbase%.sh}"; hookbase="${hookbase#ak-}"
    case "$hook" in
      "plugins/$plugin/hooks/"* | "plugins/$plugin/bin/"*) ;;
      *) report FAIL "$rel" "fixture folder expects a hook under plugins/$plugin/{hooks,bin}/, case names $hook"; return ;;
    esac
    [ "$hookbase" = "$folder" ] || { report FAIL "$rel" "fixture folder $folder expects a hook named $folder, case names $hook"; return; }
  fi
  plugin_root="$(cd "$(dirname "$hook_abs")/.." 2>/dev/null && pwd)" || { report FAIL "$rel" "hook not found: $hook"; return; }
  check="${hook##*/}" check="${check%.sh}"
  [[ "$hook" == plugins/*/hooks/* ]] && mapfile -t tsev < <(ts_events "$plugin_root" "$check")
  if [ "${#tsev[@]}" -gt 0 ]; then # ported: its TypeScript check, for the payload's event when registered for it
    src="$ROOT/$(ts_src "$hook")"
    p="${tsev[0]}"
    for q in "${tsev[@]}"; do [ "$q" = "$event" ] && p="$q"; done
    entry=(node "$plugin_root/hooks/main.mjs" "$p" "$check")
    if [ ! -f "$src" ] || [ ! -f "$plugin_root/hooks/main.mjs" ]; then
      report FAIL "$rel" "ported hook not found: $(ts_src "$hook") and its hooks/main.mjs"
      return
    fi
  elif [[ "$hook" == plugins/*/bin/* ]] && head -n1 "$hook_abs" 2>/dev/null | grep -q '^#!.*node'; then # a TypeScript bin
    src="$ROOT/$(ts_src "$hook")"
    entry=(node "$hook_abs")
  else
    src="$hook_abs"
    entry=(bash "$hook_abs")
    [ -f "$hook_abs" ] || { report FAIL "$rel" "hook not found: $hook"; return; }
  fi

  work="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-hooktest.XXXXXX")" && pwd -P)"
  proj="$work/proj"
  tmp="$work/tmp"
  home="$work/home"
  mkdir -p "$proj" "$tmp" "$home"

  # Sealed: a fresh HOME per case, so no hook reads or writes the machine's own.
  baseline=(
    "PATH=$GEN/stub-bin:$PATH" "HOME=$home" "LANG=C.UTF-8" "TMPDIR=$tmp" "SHELL=/bin/bash" "CLAUDE_CODE_TMPDIR=$work/claude-tmp"
    "GIT_CONFIG_NOSYSTEM=1" "GIT_CONFIG_GLOBAL=/dev/null"
    "GIT_AUTHOR_NAME=agent-kit-test" "GIT_AUTHOR_EMAIL=agent-kit-test@example.invalid"
    "GIT_COMMITTER_NAME=agent-kit-test" "GIT_COMMITTER_EMAIL=agent-kit-test@example.invalid"
    "CLAUDE_PLUGIN_ROOT=$plugin_root" "CLAUDE_PLUGIN_DATA=$work/plugin-data"
  )
  mapfile -d '' case_env < <(jq -j --arg p "$proj" "$jq_subst"'
    (.env // {}) | to_entries[] | "\(.key)=\(.value | subst($p))\u0000"' "$f")
  local kv
  for kv in "${case_env[@]}"; do
    [[ "${kv%%=*}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || { report FAIL "$rel" "bad env name: ${kv%%=*}"; rm -rf "$work"; return; }
  done

  mapfile -d '' setup_cmds < <(jq -j --arg p "$proj" "$jq_subst"'(.setup // [])[] | "\(subst($p))\u0000"' "$f")
  local cmd
  for cmd in "${setup_cmds[@]}"; do
    # the baseline PATH even when env sets one, so setup can build the PATH a case names (a PATH without jq)
    if ! (cd "$proj" && env -i "${baseline[@]}" "${case_env[@]}" "${baseline[0]}" bash -c "$cmd") >"$work/setup.log" 2>&1; then
      report FAIL "$rel" "setup failed: $cmd :: $(tail -n 3 "$work/setup.log" | tr '\n' ' ')"
      rm -rf "$work"
      return
    fi
  done

  if [ "${fx[7]}" = true ]; then
    mkdir -p "$proj/.agent-kit"
    jq '.config' "$f" >"$proj/.agent-kit/config.json"
  fi
  if [ "${fx[8]}" = true ]; then
    mkdir -p "$proj/.agent-kit"
    jq '.localConfig' "$f" >"$proj/.agent-kit/config.local.json"
  fi
  jq -c --arg p "$proj" "$jq_subst"'.payload | walk(subst($p))' "$f" >"$work/payload.json"

  snap "$home" >"$work/home.before"
  snap "$tmp" >"$work/tmp.before"
  (cd "$proj" && env -i "${baseline[@]}" "${case_env[@]}" ${WINJQ:+"PATH=$GEN/winjq-bin:$GEN/stub-bin:$PATH" OSTYPE=msys} \
    ${hook_path:+"PATH=$hook_path"} timeout "$HOOK_TIMEOUT" "${entry[@]}") \
    <"${stdin_file:-$work/payload.json}" >"$work/stdout" 2>"$work/stderr"
  rc=$?

  # Constitution I: a hook writes only under ${TMPDIR}, and there only what its header's writes: names.
  p="$(snap "$home" | diff - "$work/home.before" | sed -n 's/^[<>] //p' | cut -f1 | head -n1)"
  if [ -n "$p" ]; then
    report FAIL "$rel" "hook changed \$HOME: $p"
    rm -rf "$work"
    return
  fi
  mapfile -t globs < <(writes_globs "$src")
  while IFS= read -r p; do
    ok=0 q="$p"
    while [ "$ok" = 0 ]; do
      # shellcheck disable=SC2053 # $g is a pattern
      for g in "${globs[@]}"; do [[ $q == $g ]] && ok=1; done
      [[ $q == */* ]] || break
      q="${q%/*}"
    done
    if [ "$ok" = 0 ]; then
      report FAIL "$rel" "hook left \${TMPDIR}/$p, which its header's writes: does not name"
      rm -rf "$work"
      return
    fi
  done < <(LC_ALL=C comm -23 <(snap "$tmp") "$work/tmp.before" | cut -f1)

  case "$rc" in
    0)
      # Claude Code reads exit-0 stdout as one JSON object; only SessionStart and UserPromptSubmit
      # take plain text (it becomes context). Anything else — text, a non-object, several values — is a broken hook.
      out=() plain=0
      [[ "$event" =~ ^(SessionStart|UserPromptSubmit)$ ]] && [ "$(tr -d ' \t\r\n' <"$work/stdout" | head -c 1)" != "{" ] && plain=1
      # decision, reason and systemMessage in one jq call; no output = not one JSON object
      [ "$plain" = 1 ] || mapfile -d '' out < <(jq -sj 'select(length == 0 or (length == 1 and (.[0] | type) == "object"))
          | (.[0] // {}) as $o
          | [if ($o.hookSpecificOutput.permissionDecision? // "") | IN("deny", "ask") then $o.hookSpecificOutput.permissionDecision
             elif $o.decision? == "block" then "block" else "pass" end,
             ($o.hookSpecificOutput.permissionDecisionReason? // $o.hookSpecificOutput.additionalContext? // $o.reason? // $o.systemMessage? // ""),
             ($o.systemMessage? // "")]
          | .[] | (if type == "string" then . else tojson end) | sub("\n+\\z"; "") + "\u0000"' "$work/stdout" 2>/dev/null)
      if [ "$plain" = 1 ]; then
        got=pass
        reason="$(cat "$work/stdout")"
      elif [ "${#out[@]}" = 3 ]; then
        got="${out[0]}" reason="${out[1]}" shown="${out[2]}"
      else
        report FAIL "$rel" "stdout must be empty or one JSON object, got: $(head -c 120 "$work/stdout" | tr '\n' ' ')"
        rm -rf "$work"
        return
      fi
      ;;
    2)
      got=block
      reason=""
      ;;
    *)
      report FAIL "$rel" "hook exited $rc (only 0 and 2 are decisions) :: $(tail -n 3 "$work/stderr" | tr '\n' ' ')"
      rm -rf "$work"
      return
      ;;
  esac
  ctx="$reason"
  reason="$reason"$'\n'"$(cat "$work/stderr")"
  for p in "${shown_lacks[@]}"; do
    grep -qF -- "$p" <<<"$shown" && shown_bad="$p" && break
  done

  if [ "$got" != "$expect" ]; then
    report FAIL "$rel" "expected $expect, got $got :: $(head -c 300 <<<"$reason" | tr '\n' ' ')"
  elif [ "$no_context" = true ] && [ -n "$ctx" ]; then
    report FAIL "$rel" "decision $got, but noContext and the hook added: $(head -c 300 <<<"$ctx" | tr '\n' ' ')"
  elif [ -n "$want_reason" ] && ! grep -qF -- "$want_reason" <<<"$reason"; then
    report FAIL "$rel" "decision $got, but reason lacks '$want_reason' :: $(head -c 300 <<<"$reason" | tr '\n' ' ')"
  elif [ "$shown_none" = true ] && [ -n "$shown" ]; then
    report FAIL "$rel" "decision $got, but shown is false and the hook showed: $(head -c 300 <<<"$shown" | tr '\n' ' ')"
  elif [ -n "$shown_want" ] && ! grep -qF -- "$shown_want" <<<"$shown"; then
    report FAIL "$rel" "decision $got, but the systemMessage lacks '$shown_want' :: $(head -c 300 <<<"$shown" | tr '\n' ' ')"
  elif [ -n "$shown_bad" ]; then
    report FAIL "$rel" "decision $got, but the systemMessage shows '$shown_bad' :: $(head -c 300 <<<"$shown" | tr '\n' ' ')"
  else
    report PASS "$rel" "$got"
  fi
  rm -rf "$work"
}

# ---------------------------------------------------------------- input sweeps ("sweep": true)
# Rewrites of a Bash command that ak-guard/README.md says change nothing: a NAME=value prefix, extra
# spaces and tabs, quotes (around option values in an unquoted command; the other quote style in a
# quoted one) and a leading `cd <session dir> &&`. A rewrite equal to the command is skipped.
# shellcheck disable=SC2016 # jq program, not shell
jq_sweep='.payload.tool_input.command as $c | (.payload.cwd // "{{PROJ}}") as $d
  | "(?<f>(^|\\s)-[A-Za-z-]+\\s+)(?<v>[A-Za-z0-9_./:=@+][A-Za-z0-9_./:=@+-]*)(?=\\s|$)" as $val
  | [["name-prefix", "AK_SWEEP=1 \($c)"], ["spaces", "  \($c | gsub(" "; "   "))  "], ["tabs", ($c | gsub(" "; "\t"))],
     ["cd-same-dir", "cd \($d) && \($c)"]]
    + if ($c | test("[\"\u0027]") | not) then
        [["double-quotes", ($c | gsub($val; "\(.f)\"\(.v)\""))], ["single-quotes", ($c | gsub($val; "\(.f)\u0027\(.v)\u0027"))]]
      elif ($c | test("\u0027") | not) then [["swap-quotes", ($c | gsub("\""; "\u0027"))]]
      elif ($c | test("\"") | not) then [["swap-quotes", ($c | gsub("\u0027"; "\""))]]
      else [] end
  | .[] | select(.[1] != $c)'

sweep_case() { # sweep_case <fixture>: each rewrite runs as its own case and must give the same decision
  local f="$1" rel="${1#"$ROOT"/}" v n=0 sd
  jq -e '.sweep == true' "$f" >/dev/null 2>&1 || return 0
  if ! jq -e '.payload.tool_input.command | type == "string"' "$f" >/dev/null 2>&1; then
    report FAIL "$rel" "\"sweep\": true needs a Bash payload (.payload.tool_input.command)"
    return
  fi
  sd="$(mktemp -d "$GEN/sweep.XXXXXX")"
  while IFS= read -r v; do
    n=$((n + 1))
    jq --argjson v "$v" 'del(.sweep) | .payload.tool_input.command = $v[1]' "$f" >"$sd/$n.json"
    run_case "$sd/$n.json" "$rel [sweep $(jq -r '.[0]' <<<"$v")]"
  done < <(jq -c "$jq_sweep" "$f")
}

# ---------------------------------------------------------------- entry checks (full runs only)
# entry_checks <hook>: fail open (constitution I) on empty stdin, with no jq on PATH, and on a > 64 KB
# payload with every switch off (the hook may exit before reading it; Claude Code 2.1.332 shows no error).
entry_checks() {
  local hook="$1" rel="${1#"$ROOT"/}" d env
  d="$GEN/entry/${rel%.sh}"
  [[ $rel == plugins/*/src/hooks/*.ts ]] && rel="${rel%/src/*}/hooks/$(basename "$rel" .ts).sh" # a ported check: its fixture name
  mkdir -p "$d"
  env="$(grep -oE '\bHOOK_[A-Z0-9_]+' "$hook" | grep -v '_STRICT$' | sort -u | jq -Rn '[inputs | {(.): "off"}] | add // {}')"
  head -c 200000 /dev/zero | tr '\0' a >"$d/big.txt"
  jq -n --arg h "$rel" '{hook: $h, expect: "pass", payload: {hook_event_name: "PreToolUse", session_id: "entry",
    tool_name: "Write", tool_input: {file_path: "{{PROJ}}/x.txt", content: "x"}, cwd: "{{PROJ}}"}}' >"$d/small.json"
  jq --argjson env "$env" --rawfile big "$d/big.txt" '.env = $env | .payload.tool_input.content = $big' "$d/small.json" >"$d/big.json"
  : >"$d/empty"
  run_case "$d/small.json" "entry $rel: empty stdin" "$d/empty"
  run_case "$d/small.json" "entry $rel: no jq on PATH" "" "$NOJQ"
  run_case "$d/big.json" "entry $rel: > 64 KB payload, switches off" "" ""
}

# ---------------------------------------------------------------- coverage (full runs only)
check_coverage() {
  local hook dirs dir
  local -a hooks=()
  # NOJQ: the PATH without jq, made once before the jobs that use it. A PATH folder holding jq becomes a folder linking
  # its other files; only those: Git Bash's ln -s copies, and copying every PATH folder outlasted a Windows CI job.
  local i=0
  NOJQ=""
  IFS=: read -ra dirs <<<"$GEN/stub-bin:$PATH"
  for dir in "${dirs[@]}"; do
    [ -d "$dir" ] || continue
    if [ -e "$dir/jq" ] || [ -e "$dir/jq.exe" ]; then
      i=$((i + 1))
      mkdir -p "$GEN/nojq-bin/$i" && ln -s "$dir"/* "$GEN/nojq-bin/$i"/ 2>/dev/null
      rm -f "$GEN/nojq-bin/$i/jq" "$GEN/nojq-bin/$i/jq.exe"
      dir="$GEN/nojq-bin/$i"
    fi
    NOJQ+="${NOJQ:+:}$dir"
  done
  for hook in "$ROOT"/plugins/*/hooks/*.sh; do
    [ -e "$hook" ] && [ "$(basename "$hook")" != _lib.sh ] && hooks+=("$hook")
  done
  while IFS= read -r hook; do # ported hooks: their TypeScript check
    [ -n "$hook" ] && hooks+=("$ROOT/$(ts_src "$hook")")
  done < <(ported_hooks)
  # a hooks.json command under bin/ is a hook too (ak-git's SessionStart upkeep): same entry checks and coverage
  # shellcheck disable=SC2016 # the literal ${CLAUDE_PLUGIN_ROOT} of hooks.json
  for dir in "$ROOT"/plugins/*/hooks/hooks.json; do
    [ -e "$dir" ] || continue
    while IFS= read -r hook; do
      [ -f "${dir%/hooks/hooks.json}/$hook" ] && hooks+=("${dir%/hooks/hooks.json}/$hook")
    done < <(jq -r '.. | objects | select(has("command")) | if .args? then .args[0]? // "" else .command end | strings' "$dir" \
      | sed -n 's|^"\{0,1\}${CLAUDE_PLUGIN_ROOT}/\(bin/[^" ]*\).*|\1|p' | LC_ALL=C sort -u)
  done
  par cover_hook "${hooks[@]}"
}

cover_hook() { # cover_hook <hook>: its entry checks, then fixture coverage of its decisions and switches
  local hook="$1" base plugin dir sw cases src="$1"
  base="$(basename "$(basename "$hook" .sh)" .ts)"
  base="${base#ak-}" # a bin/ hook's fixture folder drops the ak- prefix, as run_case expects
  # a TypeScript bin's file is the shared launcher: its config reads and switches live in its source
  [[ $hook == */bin/* ]] && head -n1 "$hook" | grep -q '^#!.*node' && src="$ROOT/$(ts_src "${hook#"$ROOT"/}")"
  entry_checks "$hook"
  plugin="${hook#"$ROOT"/plugins/}" plugin="${plugin%%/*}"
  dir="$ROOT/tests/hooks/$plugin/$base"
  if [ -z "$(find "$dir" -type f -name '*.json' -print -quit 2>/dev/null)" ]; then
    report FAIL "coverage $plugin/$base" "no fixtures under tests/hooks/$plugin/$base/"
    return
  fi
  cases="$(find "$dir" -type f -name '*.json' -exec cat {} + | jq -s '.' 2>/dev/null)" || { report FAIL "coverage $plugin/$base" "unreadable fixture JSON"; return; }
  jq -e 'any(.[]; .expect == "pass")' <<<"$cases" >/dev/null \
    || report FAIL "coverage $plugin/$base" "no plain pass case"
  if grep -qE 'ak_config|akConfig' "$src"; then
    jq -e 'any(.[]; .expect == "pass" and (has("config") | not) and (has("localConfig") | not))' <<<"$cases" >/dev/null \
      || report FAIL "coverage $plugin/$base" "config-driven hook has no absent-config pass case"
  fi
  while IFS= read -r sw; do
    jq -e --arg s "$sw" 'any(.[]; .expect == "pass" and (.env[$s]? == "off"))' <<<"$cases" >/dev/null \
      || report FAIL "coverage $plugin/$base" "no pass case with $sw=off"
  done < <(grep -oE '\bHOOK_[A-Z0-9_]+' "$src" | grep -v '_STRICT$' | sort -u)
}

# ---------------------------------------------------------------- red on base (SPEC §9.1: a fix brings its repro)
# red_on_base <ref>: for each hook a fix commit since the merge-base with <ref> changed, at least one fixture
# added since then fails when run against the merge-base version of the plugins.
red_on_base() {
  local mb sha hook f n red out skipped
  local -a fixed=() added=()
  git -C "$ROOT" rev-parse -q --verify "$1^{commit}" >/dev/null || { echo "red-on-base: skipped, no $1 in this clone"; return; }
  mb="$(git -C "$ROOT" merge-base "$1" HEAD)" || { report FAIL "red-on-base" "no merge-base between $1 and HEAD"; return; }
  while read -r sha; do
    git -C "$ROOT" diff-tree --no-commit-id --name-only -r "$sha"
  done < <(git -C "$ROOT" log --no-merges --format='%H %s' "$mb..HEAD" | awk '$2 ~ /^fix(\(.*\))?!?:$/ { print $1 }') \
    | sed -E 's|^(plugins/[^/]+)/src/hooks/([^/]+)\.ts$|\1/hooks/\2.sh|' | LC_ALL=C sort -u >"$GEN/fixed"
  mapfile -t added < <(git -C "$ROOT" diff --diff-filter=A --name-only "$mb" HEAD -- tests/hooks | grep '\.json$')
  # only files some fixture runs count as hooks
  mapfile -t fixed < <(find "$ROOT/tests/hooks" -type f -name '*.json' -exec jq -r '.hook // empty' {} + 2>/dev/null \
    | LC_ALL=C sort -u | LC_ALL=C comm -12 - "$GEN/fixed")
  if [ "${#fixed[@]}" = 0 ]; then
    echo "red-on-base: no fix commit since $(git -C "$ROOT" rev-parse --short "$mb") changes a hook"
    return
  fi
  mkdir -p "$GEN/base"
  git -C "$ROOT" archive "$mb" plugins | tar -x -C "$GEN/base"
  for hook in "${fixed[@]}"; do
    if [ ! -f "$GEN/base/$hook" ] && [ ! -f "$GEN/base/$(ts_src "$hook")" ]; then
      report PASS "red-on-base $hook" "new since the base"
      continue
    fi
    # The fix reached the base by another commit (a split-out PR merged back): nothing left to reproduce.
    if git -C "$ROOT" diff --quiet "$mb" HEAD -- "$hook" "$(ts_src "$hook")"; then
      report PASS "red-on-base $hook" "same as the base, the fix is already there"
      continue
    fi
    n=0 red=0 skipped=0
    for f in "${added[@]}"; do
      [ "$(jq -r '.hook // empty' "$ROOT/$f" 2>/dev/null)" = "$hook" ] || continue
      n=$((n + 1))
      mkdir -p "$GEN/base/$(dirname "$f")"
      cp "$ROOT/$f" "$GEN/base/$f"
      out="$(ROOT="$GEN/base" run_case "$GEN/base/$f")"
      [[ $out == FAIL* ]] && red=$((red + 1))
      [[ $out == SKIP* ]] && n=$((n - 1)) skipped=$((skipped + 1))
    done
    if [ "$n" = 0 ] && [ "$skipped" -gt 0 ]; then
      echo "SKIP red-on-base $hook — its new fixture(s) run on another OS only"
    elif [ "$n" = 0 ]; then
      report FAIL "red-on-base $hook" "a fix commit changes it but adds no fixture that reproduces the bug"
    elif [ "$red" = 0 ]; then
      report FAIL "red-on-base $hook" "none of its $n new fixture(s) fails on the base hook, so none reproduces the bug"
    else
      report PASS "red-on-base $hook" "$red of $n new fixture(s) fail on the base hook"
    fi
  done
}

# ---------------------------------------------------------------- mutation gate
# mutate: each deny/ask call of a hook becomes exit 0, one at a time, in a temp copy per mutant; one of that
# hook's fixtures must turn red (cases expecting that decision run first; the first red one ends the search).
mutate() {
  local hook ln call
  local -a mutants=()
  for hook in "$ROOT"/plugins/*/hooks/*.sh; do
    case "$hook" in */_lib.sh) continue ;; esac
    [ -e "$hook" ] || continue
    while IFS=: read -r ln call; do
      call="$(grep -oE '(^|[^[:alnum:]_-])(ask|deny)[[:space:]]' <<<"$call" | head -n1 | tr -dc '[:lower:]')"
      mutants+=("$hook:$ln:$call")
    done < <(grep -nE '(^|[^[:alnum:]_-])(ask|deny)[[:space:]]' "$hook" | grep -vE '^[0-9]+:[[:space:]]*#')
  done
  # a ported check: each ask(/deny( call (lib.ts defines them, main.ts routes)
  for hook in "$ROOT"/plugins/*/src/hooks/*.ts; do
    case "$hook" in */main.ts) continue ;; esac
    [ -e "$hook" ] || continue
    while IFS=: read -r ln call; do
      call="$(grep -oE '(^|[^[:alnum:]_.])(ask|deny)\(' <<<"$call" | head -n1 | tr -dc '[:lower:]')"
      mutants+=("$hook:$ln:$call")
    done < <(grep -nE '(^|[^[:alnum:]_.])(ask|deny)\(' "$hook" | grep -vE '^[0-9]+:[[:space:]]*(//|\*|import )')
  done
  par mutant "${mutants[@]}"
}

mutant() { # mutant <hook>:<line>:<ask|deny>
  local call="${1##*:}" ln="${1%:*}" hook m rel plugin base f out killed rows
  local -a cases=()
  hook="${ln%:*}" ln="${ln##*:}"
  m="$(mktemp -d "$GEN/mut.XXXXXX")"
  mkdir -p "$m/tests"
  cp -R "$ROOT/plugins" "$m/"
  cp -R "$ROOT/tests/hooks" "$m/tests/"
  base="$(basename "$(basename "$hook" .sh)" .ts)"
  rel="${hook#"$ROOT"/}"
  plugin="${rel#plugins/}"
  plugin="${plugin%%/*}"
  rows="$(find "$m/tests/hooks/$plugin/$base" -type f -name '*.json' -exec jq -r '[.expect, input_filename] | @tsv' {} + 2>/dev/null)"
  mapfile -t cases < <(awk -F'\t' -v c="$call" 'NF { print ($1 == c ? 0 : ($1 == "pass" ? 2 : 1)) "\t" $2 }' <<<"$rows" \
    | LC_ALL=C sort | cut -f2)
  killed=""
  if [[ $hook == *.ts ]]; then # ask(…)/deny(…) calls a no-op instead: the check returns nothing, a pass
    sed -E "${ln}s/(^|[^[:alnum:]_.])(ask|deny)\(/\1(() => undefined)(/" "$hook" >"$m/$rel"
  else
    sed -E "${ln}s/(^|[^[:alnum:]_-])(ask|deny)([[:space:]])/\1ak_mutant_exit\3/; 1a ak_mutant_exit() { exit 0; }" "$hook" >"$m/$rel"
  fi
  local skipped=0
  for f in "${cases[@]}"; do
    out="$(ROOT="$m" run_case "$f")"
    [[ $out == SKIP* ]] && skipped=$((skipped + 1))
    if [[ $out == FAIL* ]]; then
      killed="${f#"$m"/}"
      break
    fi
  done
  if [ -n "$killed" ]; then
    report PASS "mutate $rel:$ln $call" "killed by $killed"
  elif [ "$skipped" -gt 0 ]; then
    echo "SKIP mutate $rel:$ln $call — not killed here, and $skipped of its fixture(s) run on another OS only"
  else
    report FAIL "mutate $rel:$ln $call" "survives: no fixture turns red when this $call becomes exit 0"
  fi
  rm -rf "$m"
}

# ---------------------------------------------------------------- main
if [ "$MUTATE" = 1 ]; then
  mutate
  echo "test-hooks mutate: $passed killed, $failed survived"
  [ "$failed" = 0 ]
  exit
fi
if [ -n "$RED_BASE" ]; then
  red_on_base "$RED_BASE"
  echo "test-hooks red-on-base: $passed passed, $failed failed"
  [ "$failed" = 0 ]
  exit
fi

files=()
if [ "${#targets[@]}" = 0 ]; then
  [ -d "$ROOT/tests/hooks" ] && mapfile -t files < <(find "$ROOT/tests/hooks" -type f -name '*.json' | LC_ALL=C sort)
else
  for t in "${targets[@]}"; do
    if [ -d "$t" ]; then
      mapfile -t -O "${#files[@]}" files < <(find "$t" -type f -name '*.json' | LC_ALL=C sort)
    elif [ -f "$t" ]; then
      files+=("$(cd "$(dirname "$t")" && pwd)/$(basename "$t")")
    else
      report FAIL "$t" "no such file or directory"
    fi
  done
fi

if [ "$PORTED" = 1 ]; then # only the fixtures of ported hooks (their hooks.json runs hooks/main.mjs)
  mapfile -t files < <(printf '%s\n' "${files[@]}" | { [ "${#files[@]}" = 0 ] || xargs -d '\n' jq -r '[input_filename, .hook // ""] | @tsv' 2>/dev/null; } \
    | LC_ALL=C sort -t$'\t' -k2,2 | LC_ALL=C join -t$'\t' -1 2 -2 1 -o 1.1 - <(ported_hooks) | LC_ALL=C sort)
fi
# AK_HOOK_SHARD=<k>/<n> (a CI job per share, where one run outlasts a job's time limit): every n-th case from the
# k-th of a full run; share 1 also runs the coverage and entry checks
shard_k=1
if [[ ${AK_HOOK_SHARD:-} =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] && [ "${#targets[@]}" = 0 ]; then
  shard_k="${BASH_REMATCH[1]}"
  mapfile -t files < <(printf '%s\n' "${files[@]}" | awk -v k="$shard_k" -v n="${BASH_REMATCH[2]}" 'NF && (NR - 1) % n == k - 1')
fi
# an empty run proves nothing
[ "${#files[@]}" -gt 0 ] || report FAIL "${targets[*]:-tests/hooks}" "no cases found"
fixture() { # fixture <case.json>: the case, then its sweep rewrites
  local f
  f="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
  run_case "$f"
  sweep_case "$f"
}
par fixture "${files[@]}"
[ "${#targets[@]}" = 0 ] && [ -z "$WINJQ" ] && [ "$PORTED" = 0 ] && [ "$shard_k" = 1 ] && check_coverage

shown_root="${ROOT#"$KIT_ROOT"}"
echo "test-hooks: $passed passed, $failed failed (${#files[@]} cases, root .${shown_root})"
[ "$failed" = 0 ]
