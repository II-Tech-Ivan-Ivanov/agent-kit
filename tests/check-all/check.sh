#!/usr/bin/env bash
# Proves ak-check-all's output modes on a toy passing gate and a toy failing gate (40 output lines):
# compact (agent, no TTY), AK_COMPACT_QUALITY_LOGS override, AK_VERBOSE, human default; exit codes never change.
# Then gate rows read verbatim, ak-config's lookup, "parallel": true groups (overlap, barrier, config order,
# failure, AK_PARALLEL_JOBS=1 serial) and the skip rule: qualityGates.skippedFiles globs on toy change sets.
# Then --stop: stamps, AK_EDITED_FILES, reuse, the --stamp hash, the lock and the gates' process group.
# Last, the record-edits hook appends the edited path the stop gate reads (its hook fixtures only see a pass).
# It runs the script by path, as the check-all skill does, so a lost executable bit fails here.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$KIT/plugins/ak-quality/bin/ak-check-all"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/ak-check-all.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/p/.agent-kit" "$tmp/tmp"
cat >"$tmp/p/.agent-kit/config.json" <<'JSON'
{"qualityGates":{"ci":[
 {"name":"toy-pass","run":"echo pass-line-1; echo pass-line-2"},
 {"name":"toy-fail","run":"for i in $(seq 40); do echo fail-line-$i; done; exit 3"}]}}
JSON
pass=0
failn=0
ok() { # ok <label>: records the exit status of the command just before it
  if [ "$?" = 0 ]; then pass=$((pass + 1)); echo "PASS $1"; else failn=$((failn + 1)); echo "FAIL $1"; fi
}
out="$tmp/out" err="$tmp/err"
run() { # run <env assignments...>: sets rc; stdout in $out, stderr in $err
  (cd "$tmp/p" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$@" "$BIN") >"$out" 2>"$err"
  rc=$?
}
has() { grep -q -- "$2" "$1"; }

run CLAUDECODE=1
[ "$rc" = 1 ]; ok "compact: exit code 1 on a failing gate"
has "$out" '^ok: toy-pass$' && ! has "$out" pass-line-1; ok "compact: a pass is one line"
has "$out" fail-line-40 && has "$out" 'fail-line-11$' && ! has "$out" 'fail-line-10$'; ok "compact: last 30 lines of a failure"
has "$out" '10 earlier lines omitted'; ok "compact: omitted count"
log="$(sed -n 's/.*full log: \([^]]*\)\].*/\1/p' "$out")"
[ -f "$log" ] && [ "$(wc -l <"$log")" -eq 40 ] && has "$log" 'fail-line-1$'; ok "compact: log holds the full output"
! compgen -G "$tmp/tmp/*toy-pass*" >/dev/null; ok "compact: passing gate's log removed"
has "$err" 'compact output'; ok "compact: says why on stderr"
has "$out" 'FAIL toy-fail' && has "$out" 'check-all: 1 passed, 1 failed'; ok "compact: summary intact"

run CLAUDECODE=1 AK_VERBOSE=1
[ "$rc" = 1 ] && has "$out" 'fail-line-1$' && has "$out" pass-line-1 && ! has "$err" compact; ok "AK_VERBOSE=1: full output, same exit"

run
[ "$rc" = 1 ] && has "$out" 'fail-line-1$' && ! has "$err" compact; ok "no agent var: full output"

run AK_COMPACT_QUALITY_LOGS=1
[ "$rc" = 1 ] && has "$out" '^ok: toy-pass$'; ok "AK_COMPACT_QUALITY_LOGS=1: compact without CLAUDECODE"

# every gate passing: exit 0 in compact mode
sed -i.bak 's/exit 3/exit 0/' "$tmp/p/.agent-kit/config.json" && rm "$tmp/p/.agent-kit/config.json.bak"
run CLAUDECODE=1
[ "$rc" = 0 ] && has "$out" '^ok: toy-fail$'; ok "compact: exit 0 when all pass"

# gate rows are read verbatim: backslashes and newlines survive; a gate without a name or run is reported
mkdir -p "$tmp/e/.agent-kit"
cat >"$tmp/e/.agent-kit/config.json" <<'JSON'
{"qualityGates":{"ci":[
 {"name":"esc","run":"x='a\\b'; [ ${#x} = 3 ]"},
 {"name":"multi","run":"true\necho second-line"},
 {"run":"false"},
 {"name":"norun"}]}}
JSON
(cd "$tmp/e" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN") >"$out" 2>"$err"
rc=$?
has "$out" '^PASS esc$'; ok "a backslash in run reaches bash once"
has "$out" '^PASS multi$' && has "$out" '^second-line$'; ok "a newline in run separates two commands"
has "$out" '^FAIL gate$' && [ "$rc" = 1 ]; ok "a gate without a name runs, named gate"
has "$out" '^FAIL norun (no run command)$'; ok "a gate without run fails"

# ak-config: walks up from $PWD and merges config.local.json over config.json
mkdir -p "$tmp/p/sub"
echo '{"qualityGates":{"ci":[]}}' >"$tmp/p/.agent-kit/config.local.json"
[ "$(cd "$tmp/p/sub" && "$KIT/plugins/ak-quality/bin/ak-config" '.qualityGates.ci | length')" = 0 ]; ok "ak-config: local file merged, found from a subfolder"
rm "$tmp/p/.agent-kit/config.local.json"
[ "$(cd "$tmp/p/sub" && "$KIT/plugins/ak-quality/bin/ak-config" '.qualityGates.ci | length')" = 2 ]; ok "ak-config: config.json alone"
[ -z "$(cd "$tmp" && "$KIT/plugins/ak-quality/bin/ak-config" '.qualityGates')" ]; ok "ak-config: no config prints nothing"
# --- parallel groups: a and b only pass if they overlap (each waits up to 5 s for the other's marker) ---
mkdir -p "$tmp/q/.agent-kit"
cat >"$tmp/q/.agent-kit/config.json" <<'JSON'
{"qualityGates":{"ci":[
 {"name":"a","parallel":true,"run":"touch a.on; for i in $(seq 50); do [ -e b.on ] && break; sleep 0.1; done; [ -e b.on ] || exit 1; sleep 0.3; echo a-out; touch a.done"},
 {"name":"b","parallel":true,"run":"touch b.on; for i in $(seq 50); do [ -e a.on ] && break; sleep 0.1; done; [ -e a.on ] || exit 1; echo b-out; touch b.done"},
 {"name":"mid","run":"[ -e a.done ] && [ -e b.done ] && [ ! -e c.on ] && touch mid.done"},
 {"name":"c","parallel":true,"run":"touch c.on; [ -e mid.done ]"},
 {"name":"d","parallel":true,"run":"echo d-out; exit 4"},
 {"name":"e","run":"grep -q '^a\\.b$' <<<a.b"}]}}
JSON
runq() { # runq <dir> <env assignments...>: like run, in a fresh copy of <dir>'s config
  local dir=$1
  shift
  rm -f "$dir"/*.on "$dir"/*.done
  (cd "$dir" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$@" "$BIN") >"$out" 2>"$err"
  rc=$?
}
runq "$tmp/q" AK_PARALLEL_JOBS=4
has "$out" '^PASS a$' && has "$out" '^PASS b$'; ok "parallel: a group's gates overlap"
has "$out" '^PASS mid$' && has "$out" '^PASS c$'; ok "parallel: an unmarked gate is a barrier between groups"
[ "$(grep -E '^(=== ([a-e]|mid)|[a-d]-out)$' "$out" | tr '\n' ' ')" = "=== a a-out === b b-out === mid === c === d d-out === e " ]
ok "parallel: output in config order, each gate's output under its header"
[ "$rc" = 1 ] && has "$out" '^FAIL d$' && has "$out" 'check-all: 5 passed, 1 failed, 0 skipped'; ok "parallel: a failing gate in a group fails the run"
has "$out" '^PASS e$'; ok "a backslash in a run command reaches bash unchanged"
runq "$tmp/q" AK_PARALLEL_JOBS=4 CLAUDECODE=1
[ "$rc" = 1 ] && has "$out" '^ok: a$' && has "$out" '^d-out$' && has "$out" '^FAIL d$'; ok "parallel: compact mode per gate"
mkdir -p "$tmp/s/.agent-kit"
xy() { # xy <polls>: gate x fails once y's marker appears while it polls (0.1 s each); serial runs can never fail it
  printf '{"qualityGates":{"ci":[{"name":"x","parallel":true,"run":"for i in $(seq %s); do [ -e y.on ] \u0026\u0026 exit 1; sleep 0.1; done"},{"name":"y","parallel":true,"run":"touch y.on"}]}}' \
    "$1" >"$tmp/s/.agent-kit/config.json"
}
xy 5
runq "$tmp/s" AK_PARALLEL_JOBS=1
[ "$rc" = 0 ]; ok "AK_PARALLEL_JOBS=1: a group runs serially"
runq "$tmp/s" AK_PARALLEL_JOBS=abc
[ "$rc" = 0 ]; ok "AK_PARALLEL_JOBS invalid: serial"
xy 100 # x returns as soon as y starts
runq "$tmp/s" AK_PARALLEL_JOBS=2
[ "$rc" = 1 ]; ok "AK_PARALLEL_JOBS=2: the same group overlaps"

# --- skip rule: every changed file matches a qualityGates.skippedFiles glob -> SKIP; else the gates run ---
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
  GIT_COMMITTER_EMAIL=t@t
# skips <label> <SKIP|RUN> <extra qualityGates JSON, e.g. ,"skippedFiles":["*.md"]> <changed file>...
skips() {
  local label=$1 want=$2 extra=$3 f got
  shift 3
  rm -rf "$tmp/g" && mkdir -p "$tmp/g/.agent-kit"
  printf '{"protectedBranches":["main"],"qualityGates":{"ci":[{"name":"g","run":"true"}]%s}}' "$extra" \
    >"$tmp/g/.agent-kit/config.json"
  (cd "$tmp/g" && git init -q -b main && git add -A && git commit -qm base)
  for f in "$@"; do mkdir -p "$tmp/g/$(dirname "$f")" && echo x >"$tmp/g/$f"; done
  (cd "$tmp/g" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN") >"$out" 2>"$err"
  if grep -q '^SKIP g' "$out"; then got=SKIP; else got=RUN; fi
  [ "$got" = "$want" ]; ok "$label ($want)"
}
skips "default list: a Markdown file" SKIP "" README.md
skips "default list: case-insensitive, any depth" SKIP "" docs/guide/Intro.MD img/Logo.PNG
skips "default list: one code file runs everything" RUN "" README.md src/app.ts
skips "untracked folder: its files count one by one" RUN "" docs/new/a.md docs/new/b.ts
skips "no change set: gates run" RUN ""
skips "no slash: basename at any depth" SKIP ',"skippedFiles":["*.md"]' a/b/c.md
skips "no slash: a folder named like the glob is no match" RUN ',"skippedFiles":["*.md"]' a/b.md/c.ts
skips "slash: anchored at the root" SKIP ',"skippedFiles":["docs/**"]' docs/a/b/c.ts
skips "slash: not under another folder" RUN ',"skippedFiles":["docs/**"]' src/docs/x.ts
skips "trailing slash: everything under it" SKIP ',"skippedFiles":["docs/"]' docs/a/b.ts
skips "* stays inside one segment" RUN ',"skippedFiles":["docs/*.md"]' docs/sub/a.md
skips "* within a segment" SKIP ',"skippedFiles":["docs/*.md"]' docs/a.md
skips "**/ matches zero or more folders" SKIP ',"skippedFiles":["**/fixtures/**"]' fixtures/a.json t/x/fixtures/b.json
skips "? is one character, not /" RUN ',"skippedFiles":["a?b.txt"]' a/b.txt
skips "[...] is a class" SKIP ',"skippedFiles":["[ab].txt"]' b.txt
skips "[...] class: other names do not match" RUN ',"skippedFiles":["[ab].txt"]' c.txt
skips "[...] class with code changed runs" RUN ',"skippedFiles":["[ab].txt"]' b.txt src/app.ts
skips "[!...] negates" RUN ',"skippedFiles":["[!a].txt"]' a.txt
skips "[!...] matches the others" SKIP ',"skippedFiles":["[!a].txt"]' b.txt
skips ". is literal" RUN ',"skippedFiles":["a.txt"]' abtxt
skips "skippedFiles replaces the default list" RUN ',"skippedFiles":["docs/**"]' README.md
skips "skippedFiles [] never skips" RUN ',"skippedFiles":[]' README.md
skips "spaced and non-ASCII Markdown names skip" SKIP "" 'docs/my notes.md' 'docs/café.md'
skips "backslash escapes a bracket" SKIP ',"skippedFiles":["app/\\[locale\\]/**"]' 'app/[locale]/page.tsx'
skips "backslash-escaped bracket is literal" RUN ',"skippedFiles":["app/\\[locale\\]/**"]' 'app/l/page.tsx'
skips "an invalid class runs every gate" RUN ',"skippedFiles":["[z-a].md"]' README.md
has "$out" "cannot read skippedFiles glob '\[z-a\].md'"; ok "an invalid skippedFiles glob prints its notice"

# no branch keys in the config: the development branch falls back to origin/HEAD, then main
rm -rf "$tmp/g" && mkdir -p "$tmp/g/.agent-kit"
echo '{"qualityGates":{"ci":[{"name":"g","run":"true"}]}}' >"$tmp/g/.agent-kit/config.json"
(cd "$tmp/g" && git init -q -b main && git add -A && git commit -qm base && git checkout -qb feat && echo x >README.md)
(cd "$tmp/g" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN" --changed-files) >"$out" 2>"$err" &&
  [ "$(cat "$out")" = README.md ]; ok "no branch keys: --changed-files diffs against main"
(cd "$tmp/g" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN") >"$out" 2>"$err"
has "$out" '^SKIP g'; ok "no branch keys: the skip rule still applies"

# origin/HEAD before the first protectedBranches name: a develop-default origin, protectedBranches [main, develop]
rm -rf "$tmp/g" && mkdir -p "$tmp/g/.agent-kit"
echo '{"protectedBranches":["main","develop"]}' >"$tmp/g/.agent-kit/config.json"
(cd "$tmp/g" && git init -q -b main && git add -A && git commit -qm base && git checkout -qb develop &&
  echo d >dev.txt && git add dev.txt && git commit -qm dev && git checkout -qb feat && echo x >README.md &&
  git update-ref refs/remotes/origin/develop develop && git update-ref refs/remotes/origin/main main &&
  git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop)
(cd "$tmp/g" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN" --changed-files) >"$out" 2>"$err" &&
  [ "$(cat "$out")" = README.md ]; ok "no branchStrategy: --changed-files diffs against origin/HEAD (develop), not protectedBranches[0]"

# --- --changed-files: the change set (committed since the merge-base + working tree), --base, --checklists ---
cf() { (cd "$tmp/g" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN" "$@") >"$out" 2>"$err"; rc=$?; }
rm -rf "$tmp/g" && mkdir -p "$tmp/g/.agent-kit" "$tmp/g/src"
echo '{"protectedBranches":["main"],"review":{"pathChecklists":{"src/**":"docs/src.md","*.sql":"docs/db.md","*.MD":"docs/md.md","":"docs/empty.md"}}}' \
  >"$tmp/g/.agent-kit/config.json"
(cd "$tmp/g" && git init -q -b main && git add -A && git commit -qm base && git checkout -qb feat &&
  echo x >src/a.ts && echo x >src/b.ts && git add -A && git commit -qm feat && echo x >README.md)
cf --changed-files
[ "$rc" = 0 ] && [ "$(cat "$out")" = "README.md"$'\n'"src/a.ts"$'\n'"src/b.ts" ]; ok "--changed-files: committed since main plus untracked"
cf --changed-files --checklists
[ "$rc" = 0 ] && [ "$(cat "$out")" = "src/**"$'\t'"docs/src.md"$'\t'"2"$'\n'"*.MD"$'\t'"docs/md.md"$'\t'"1" ]
ok "--checklists: touched entries with match counts, case-insensitive, untouched and empty globs left out"
cf --changed-files --base HEAD
[ "$rc" = 0 ] && [ "$(cat "$out")" = README.md ]; ok "--base: the merge-base with that ref"
(cd "$tmp/g" && git add -A && git commit -qm readme)
cf --changed-files --base HEAD
[ "$rc" = 1 ] && [ ! -s "$out" ] && has "$err" 'empty change set'; ok "--changed-files: empty change set exits 1"
cf --changed-files --base no-such-ref
[ "$rc" = 2 ] && has "$err" "no merge-base with 'no-such-ref'"; ok "--base: an unknown ref exits 2"
cf --checklists
[ "$rc" = 2 ] && has "$err" usage; ok "--checklists without --changed-files is a usage error"
cf --changed-files --base
[ "$rc" = 2 ] && has "$err" usage; ok "--base without a ref is a usage error"
(cd "$tmp/g" && echo x >'src/my file.ts' && echo x >'src/café.ts')
cf --changed-files --base HEAD
[ "$rc" = 0 ] && [ "$(cat "$out")" = "src/café.ts"$'\n'"src/my file.ts" ]; ok "--changed-files: spaced and non-ASCII names print raw"
echo '{"protectedBranches":["main"],"review":{"pathChecklists":{"[z-a].ts":"docs/bad.md"}}}' >"$tmp/g/.agent-kit/config.json"
cf --changed-files --checklists --base HEAD
[ "$rc" = 0 ] && [ "$(cat "$out")" = "[z-a].ts"$'\t'"docs/bad.md"$'\t'"?" ] && has "$err" 'cannot read pathChecklists glob'
ok "--checklists: a glob bash cannot compile is listed with ? and a notice"

# --- --stop: qualityGates.stop on the change set, one stamp per file state, lock, process group ---
st="$tmp/st"
sr() { (cd "$st" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN" --stop) >"$out" 2>"$err"; rc=$?; }
stamp() { (cd "$st" && env -i PATH="$PATH" HOME="$tmp" "$BIN" --stamp); }
setcfg() { printf '%s' "$1" >"$st/.agent-kit/config.json"; }
srbg() { # srbg: sr in the background; sets srpid (wait "$srpid" gives its exit status)
  (cd "$st" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN" --stop) >"$out" 2>"$err" &
  srpid=$!
}
until_file() { # until_file <file> [pattern]: waits up to 10 s for the file (holding the pattern)
  local i
  for i in $(seq 100); do [ -e "$1" ] && { [ -z "${2:-}" ] || grep -q -- "$2" "$1"; } && return 0; sleep 0.1; done
  return 1
}
gone() { # gone <pid>: the pid ends within 10 s
  local i
  for i in $(seq 50); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.2; done
  return 1
}
rm -rf "$st" && mkdir -p "$st/.agent-kit"
(cd "$st" && printf '.agent-kit/config.json\n' >.gitignore && echo a >tracked.txt && echo d >deleted.txt && git init -q -b main &&
  git add -A && git commit -qm base && echo b >>tracked.txt && echo n >new.txt && rm deleted.txt)
cat >"$st/.agent-kit/config.json" <<'JSON'
{"qualityGates":{"stop":[
 {"name":"lists","run":"printf %s \"$AK_EDITED_FILES\" | cmp -s - \"$AK_EDITED_FILES_FILE\" && printf 'new.txt\\ntracked.txt\\n' | cmp -s - \"$AK_EDITED_FILES_FILE\""},
 {"name":"stdin-eater","run":"cat >/dev/null; echo FAIL not-a-gate"},
 {"name":"count","run":"echo run >>\"$HOME/count\"; exit 3"}],
 "formatCheck":"printf 'fmt:%s\\n'"}}
JSON
p0=$(stamp)
sr
[ "$rc" = 1 ] && [ -f "$p0" ] && [ "$(jq -c '[.result, .failed]' "$p0")" = '["fail",["count"]]' ]; ok "--stop: failing stamp names the failed gate only (gate output FAIL lines ignored)"
grep -q '^PASS lists$' "${p0%.json}.log"; ok "--stop: AK_EDITED_FILES = AK_EDITED_FILES_FILE = the changed files, deleted ones left out"
grep -q '^PASS stdin-eater$' "${p0%.json}.log" && grep -q '^FAIL count$' "${p0%.json}.log"; ok "--stop: a gate reading stdin gets /dev/null; later gates still run"
grep -q '^fmt:new.txt$' "${p0%.json}.log" && grep -q '^fmt:tracked.txt$' "${p0%.json}.log"; ok "--stop: formatCheck gets the changed files as arguments"
[ "$(cat "$st/.agent-kit/state/checks/.gitignore")" = '*' ] && [ -z "$(cd "$st" && git status --porcelain --ignored=no -- .agent-kit/state)" ] && [ "$(stamp)" = "$p0" ]
ok "--stop: the stamp folder ignores itself, so the file state is unchanged"
sr
[ "$rc" = 1 ] && grep -q 'reused the result' "$out" && [ "$(wc -l <"$tmp/count")" -eq 1 ]; ok "--stop: the same file state reuses its stamp (gates not run again)"
echo c >>"$st/new.txt"
[ "$(stamp)" != "$p0" ]; ok "--stamp: an untracked file's content changes the hash"
p1=$(stamp); (cd "$st" && git add tracked.txt); [ "$(stamp)" = "$p1" ]; ok "--stamp: staging a tracked change keeps the hash"
echo '{"qualityGates":{"stop":[]}}' >"$st/.agent-kit/config.local.json"
[ "$(stamp)" != "$p1" ]; ok "--stamp: a stop-gate change in config.local.json changes the hash"
rm "$st/.agent-kit/config.local.json" && rm -f "$tmp/count"
# lock: a live pid is waited for, a dead one taken over
setcfg '{"qualityGates":{"stop":[{"name":"ok","run":"echo run >>\"$HOME/count\""}]}}'
p2=$(stamp)
mkdir -p "$(dirname "$p2")"
sleep 300 &
lp=$!
echo "$lp" >"${p2%.json}.lock"
srbg
until_file "$out" 'waiting for it' # the live pid was seen; only then does it die
kill "$lp" && wait "$lp" 2>/dev/null # reaped: a zombie still answers kill -0
wait "$srpid"
rc=$?
[ "$rc" = 0 ] && grep -q 'waiting for it' "$out" && grep -q 'took over the stale lock' "$out" && [ "$(jq -r .result "$p2")" = pass ] && [ ! -e "${p2%.json}.lock" ]
ok "--stop: waits on a live lock, takes it over once its pid is dead, releases it"
# a lock whose pid now names another process (reused: its start time differs) is stale: taken over, never waited for
echo reuse >>"$st/new.txt" && rm -f "$tmp/count"
p4=$(stamp)
sleep 30 &
reused=$!
echo "$reused Mon Jan  1 00:00:00 2001" >"${p4%.json}.lock"
(cd "$st" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" timeout 20 "$BIN" --stop) >"$out" 2>"$err"; rc=$?
kill "$reused" 2>/dev/null; wait "$reused" 2>/dev/null
[ "$rc" = 0 ] && ! grep -q 'waiting for it' "$out" && grep -q 'took over the stale lock' "$out" && [ "$(jq -r .result "$p4")" = pass ]
ok "--stop: a lock naming a live pid with another start time (pid reused) is taken over at once"
# a second caller waits for the running one and reuses its result
echo c >>"$st/new.txt" && rm -f "$tmp/count"
rm -f "$tmp/release"
setcfg '{"qualityGates":{"stop":[{"name":"slow","run":"for i in $(seq 100); do [ -e \"$HOME/release\" ] \u0026\u0026 break; sleep 0.1; done; echo run >>\"$HOME/count\""}]}}'
p4=$(stamp)
(cd "$st" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN" --stop >"$tmp/first" 2>&1) &
first=$!
until_file "${p4%.json}.lock" # the first run holds the lock, its gate waits for the release file
read -r hpid hst <"${p4%.json}.lock"
want=$(ps -o lstart= -p "$hpid" 2>/dev/null | awk '{ $1 = $1; print }')
srbg
until_file "$out" 'waiting for it'
touch "$tmp/release"
wait "$srpid"
rc=$?
wait "$first"
[ -n "$hst" ] && [ "$hst" = "$want" ]; ok "--stop: the lock holds the running pid and its start time"
[ "$rc" = 0 ] && grep -q 'waiting for it' "$out" && grep -q 'reused the result' "$out" && [ "$(wc -l <"$tmp/count")" -eq 1 ]
ok "--stop: one run per file state: a second caller waits and reuses it"
# parallel stop gates finish (the in-group watchdog is no job the group's wait waits for)
echo par >>"$st/new.txt"
setcfg '{"qualityGates":{"stop":[{"name":"pa","run":"echo pa","parallel":true},{"name":"pb","run":"echo pb","parallel":true}]}}'
(cd "$st" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" timeout 20 "$BIN" --stop) >"$out" 2>"$err"; rc=$?
[ "$rc" = 0 ] && [ "$(jq -r .result "$(stamp)")" = pass ]; ok "--stop: parallel stop gates run and finish"
# process group: the gates and what they start die with the run (stopped, caller gone, parent killed outright)
setcfg '{"qualityGates":{"stop":[{"name":"server","run":"sleep 300 & echo $! >\"$HOME/srv\"; sleep 300"}]}}'
srv_up() { # srv_up: waits up to 10 s for the gate's server pid
  local i
  for i in $(seq 50); do [ -s "$tmp/srv" ] && return 0; sleep 0.2; done
  return 1
}
for how in TERM caller KILL; do
  rm -f "$tmp/srv" && echo "$how" >>"$st/new.txt"
  p3=$(stamp)
  if [ "$how" = caller ]; then
    (cd "$st" && env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" bash -c '"$0" --stop >/dev/null 2>&1 & echo $! >"$HOME/run"
      for i in $(seq 100); do [ -s "$HOME/srv" ] && break; sleep 0.1; done' "$BIN") & # the caller leaves once the gate is up
    srv_up && run_pid=$(cat "$tmp/run")
  else
    (cd "$st" && exec env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/tmp" "$BIN" --stop >/dev/null 2>&1) &
    run_pid=$!
    disown "$run_pid" # no "Killed" job notice
    srv_up && kill "-$how" "$run_pid"
  fi
  srv=$(cat "$tmp/srv" 2>/dev/null)
  [ -n "$srv" ] && gone "$srv" && gone "$run_pid" && [ ! -e "$p3" ]; ok "--stop: $how: the gates' process group is killed, no stamp written"
  [ "$how" = KILL ] || [ ! -e "${p3%.json}.lock" ]; ok "--stop: $how: the lock is released (a KILLed run leaves a stale one)"
done

# a change set over the 100000-byte environment limit fails the stop gates with the cause, never an exec error
setcfg '{"qualityGates":{"stop":[{"name":"lint-all","run":"exit 0"}]}}'
mkdir -p "$st/gen" && (cd "$st/gen" && for i in $(seq -w 1 2500); do : >"module-$i-with-a-long-descriptive-name.txt"; done)
sr
[ "$rc" = 1 ] && grep -q 'over the 100000-byte limit for AK_EDITED_FILES' "$(stamp | sed 's/json$/log/')"; ok "--stop: an oversized change set fails its gates naming the limit"
rm -rf "$st/gen" && (cd "$st" && git add -A && git commit -qm all)
sr
[ "$rc" = 0 ] && grep -q 'no changed files' "$out" && [ "$(jq -r .result "$(stamp)")" = pass ]; ok "--stop: no changed files is a pass"

# the record-edits hook feeds stop-quality-gate.sh: its hook fixtures only see a pass, so prove the append here
re() { # re <project> <file_path>: the hook on an Edit payload, session s1, TMPDIR $tmp/re
  mkdir -p "$tmp/re"
  printf '{"session_id":"s1","tool_name":"Edit","tool_input":{"file_path":"%s"},"cwd":"%s"}' "$2" "$1" \
    | env -i PATH="$PATH" HOME="$tmp" TMPDIR="$tmp/re" node "$KIT/plugins/ak-quality/hooks/main.mjs" PostToolUse record-edits
}
re "$st" "$st/a.txt" && re "$st" 'C:\\w\\b.txt' \
  && [ "$(cat "$tmp/re/agent-kit-edited-s1.txt")" = "$st/a.txt"$'\n'"/c/w/b.txt" ]
ok "record-edits: appends each edited path (a Windows one in Git Bash form) where the stop gate reads it"
rm -rf "$tmp/re" && re "$tmp/p" "$tmp/p/a.txt" && [ ! -e "$tmp/re/agent-kit-edited-s1.txt" ]
ok "record-edits: no qualityGates.stop or formatCheck records nothing"

echo "check-all: $pass passed, $failn failed"
[ "$failn" = 0 ]
