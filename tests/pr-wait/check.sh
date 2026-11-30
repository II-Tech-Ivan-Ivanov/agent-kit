#!/usr/bin/env bash
# Proves ak-pr-wait (ak-git) offline: a gh stub replays one scripted JSON line per call (the last line repeats)
# and AK_PR_WAIT_SLEEP_LOG logs each wait. Covers green after pending (one line per state change), fail fast, zero checks
# then start, zero checks forever, a late-registering check after green, timeout, merged / closed meanwhile,
# --sync with an ak-git-sync stub that succeeds or fails, --sync's remote head delete (a merged feature branch goes;
# develop, main, a moved tip, a fork and an already-gone branch stay), gh not authenticated, gh or node not installed,
# checks output that is not a list (a forge failure, never green), and bad arguments.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-pr-wait.XXXXXX")" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
fail=0

# The bin under test runs from a copy of the plugin whose ak-git-sync is a stub (it calls the sibling by path).
mkdir -p "$tmp/stub"
cp -R "$KIT/plugins/ak-git" "$tmp/ak-git"
B="$tmp/ak-git/bin"
cat >"$B/ak-git-sync" <<'EOF'
#!/usr/bin/env bash
touch "$FAKE/synced"
echo "done: landed develop"
exit "${SYNC_RC:-0}"
EOF
cat >"$tmp/stub/gh" <<'EOF'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "auth status") [ -f "$FAKE/noauth" ] && exit 1; exit 0 ;;
  "pr view") k=view ;;
  "pr checks") k=checks ;;
  *) exit 1 ;;
esac
f=.
while [ $# -gt 0 ]; do [ "$1" = --jq ] && f=$2; shift; done
n=$(($(cat "$FAKE/$k.n" 2>/dev/null || echo 0) + 1))
echo "$n" >"$FAKE/$k.n"
[ -f "$FAKE/$k" ] || { echo '{"state":"OPEN","mergeCommit":null,"headRefOid":"aaa111"}' | jq -r "$f"; exit 0; }
line=$(sed -n "${n}p" "$FAKE/$k")
[ -n "$line" ] || line=$(tail -n1 "$FAKE/$k")
[ "$line" = NOCHECKS ] && { echo "no checks reported on the 'feat/x' branch" >&2; exit 1; }
echo "$line" | jq -r "$f"
[ "$k" = checks ] && grep -q '"pending"' <<<"$line" && exit 8 # gh exits 8 while a check is pending
exit 0
EOF
chmod +x "$B/ak-git-sync" "$tmp/stub/"*

# Every run's cwd: a clone of a bare origin holding main, develop, feat/x, feat/moved (a commit pushed after the
# merge) and fork-x; delete-head cases read their remote tips.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
  GIT_COMMITTER_EMAIL=t@t
P="$tmp/proj"
git init -q --bare -b main "$tmp/origin.git"
git init -q -b main "$P"
git -C "$P" remote add origin "$tmp/origin.git"
mkdir -p "$P/.agent-kit"
echo '{"branchStrategy": {"development": "develop", "production": "main"}, "protectedBranches": ["develop", "hotfix/*"]}' \
  >"$P/.agent-kit/config.json"
git -C "$P" commit -q --allow-empty -m base
for b in develop feat/x feat/moved fork-x hotfix/1/a release/2 release/3; do git -C "$P" branch "$b"; done
git -C "$P" push -q origin main develop feat/x feat/moved fork-x hotfix/1/a release/2 release/3
base=$(git -C "$P" rev-parse main)
git -C "$P" checkout -q feat/moved && git -C "$P" commit -q --allow-empty -m late && git -C "$P" push -q origin feat/moved
git -C "$P" checkout -q main
remote_has() { [ -n "$(git -C "$P" ls-remote origin "refs/heads/$1")" ]; }

n=0
run() { # run <checks lines> <view lines|-> <args...>: sets out, rc, F (the case's stub dir)
  n=$((n + 1)); F="$tmp/case$n"; mkdir -p "$F"
  printf '%s\n' "$1" >"$F/checks"
  [ "$2" = - ] || printf '%s\n' "$2" >"$F/view"
  shift 2
  rc=0
  out=$(cd "$P" && FAKE=$F AK_PR_WAIT_SLEEP_LOG="$F/sleep.log" PATH="$tmp/stub:$PATH" "$B/ak-pr-wait" "$@" 2>&1) || rc=$?
}
expect() { # expect <label> <rc> <text out must contain>...
  local label=$1 want=$2 t ok=1
  shift 2
  [ "$rc" = "$want" ] || ok=0
  for t in "$@"; do grep -qF -- "$t" <<<"$out" || ok=0; done
  if [ "$ok" = 1 ]; then echo "PASS $label"
  else fail=1; printf 'FAIL %s: wanted exit %s and %s, got exit %s:\n%s\n' "$label" "$want" "$*" "$rc" "$out"; fi
}
truth() { # truth <label> <shell test>
  if eval "$2"; then echo "PASS $1"; else fail=1; echo "FAIL $1: $2"; fi
}

L=https://github.com/o/r/actions/runs/1/job/2
pend="[{\"name\":\"gates\",\"bucket\":\"pending\",\"link\":\"$L\"}]"
pass="[{\"name\":\"gates\",\"bucket\":\"pass\",\"link\":\"$L\"}]"
merged='{"state":"MERGED","mergeCommit":{"oid":"abcdef1234567890"},"headRefName":"feat/gone","headRefOid":"0","isCrossRepository":false}'
mhead() { # mhead <head> <headRefOid> [isCrossRepository]: a MERGED view line
  printf '{"state":"MERGED","mergeCommit":{"oid":"abcdef1234567890"},"headRefName":"%s","headRefOid":"%s","isCrossRepository":%s}' \
    "$1" "$2" "${3:-false}"
}
open='{"state":"OPEN","mergeCommit":null}'

run "$pend
$pend
$pend
$pass" - 7 --interval 0
expect "green after pending" 0 "pending: gates (1/1)" "green: 1/1 checks at aaa111"
truth "green: one pending line for three pending polls" '[ "$(grep -c "^pending:" <<<"$out")" = 1 ]'
truth "green: the verdict is the last line, with the head sha it checked" '[ "$(tail -n1 <<<"$out")" = "green: 1/1 checks at aaa111" ]'
truth "green: re-read after a 30 s wait" 'grep -qx 30 "$F/sleep.log"'

run "[{\"name\":\"gates\",\"bucket\":\"fail\",\"link\":\"$L\"},{\"name\":\"lint\",\"bucket\":\"pending\",\"link\":\"x\"},{\"name\":\"e2e\",\"bucket\":\"cancel\",\"link\":\"$L\"}]" - 7 --interval 0 --timeout 1 # a lost fail fast ends in timeout, not a hang
expect "fail fast" 1 "FAIL gates $L" "FAIL e2e $L (cancelled)"
truth "fail fast: one checks call, no wait" '[ "$(cat "$F/checks.n")" = 1 ] && [ ! -f "$F/sleep.log" ]'

run "NOCHECKS
$pass" - 7
expect "zero checks, then CI starts" 0 "no checks yet" "green: 1/1 checks"
truth "zero checks: waited 60 s once" '[ "$(grep -cx 60 "$F/sleep.log")" = 1 ]'

run "[]" - 7
expect "zero checks forever" 3 "no checks: CI has not started"

run "$pass
[{\"name\":\"gates\",\"bucket\":\"pass\",\"link\":\"$L\"},{\"name\":\"late\",\"bucket\":\"pending\",\"link\":\"$L\"}]
[{\"name\":\"gates\",\"bucket\":\"pass\",\"link\":\"$L\"},{\"name\":\"late\",\"bucket\":\"skipping\",\"link\":\"$L\"}]" - 7 --interval 0
expect "late-registering check after green" 0 "pending: late (1/2)" "green: 2/2 checks"

run "$pend" - 7 --interval 0 --timeout 1
expect "timeout" 2 "still pending: gates"

# The head moves between the view before the green checks and the one after: no green for the old sha; the checks
# of the new head are read and settled, and the verdict names the new sha.
run "$pass" '{"state":"OPEN","mergeCommit":null,"headRefOid":"aaa111"}
{"state":"OPEN","mergeCommit":null,"headRefOid":"aaa111"}
{"state":"OPEN","mergeCommit":null,"headRefOid":"bbb222"}' 7 --interval 0
expect "head moved after green checks: green only for the new head" 0 "head moved to bbb222" "green: 1/1 checks at bbb222"
truth "head moved: never green at the old sha" '! grep -q "green: .* at aaa111" <<<"$out"'
run "$pass" '{"state":"OPEN","mergeCommit":null}' 7 --interval 0
expect "green without a head sha: exit 4, no green line" 4 "printed no head sha"
truth "no head sha: no green line" '! grep -q "^green" <<<"$out"'

run "$pend" "$open
$merged" 7 --interval 0
expect "merged mid-wait" 5 "merged: abcdef1"
truth "merged without --sync: ak-git-sync not run" '[ ! -f "$F/synced" ]'

run "$pend" '{"state":"CLOSED","mergeCommit":null}' 7
expect "closed without merge" 6 "closed without merge"

run "$pend" "$merged" 7 --sync
expect "merged, --sync succeeds" 5 "merged: abcdef1" "done: landed develop"
truth "--sync ran ak-git-sync" '[ -f "$F/synced" ]'

out=$(cd "$P" && SYNC_RC=3 FAKE=$F PATH="$tmp/stub:$PATH" "$B/ak-pr-wait" 7 --sync 2>&1); rc=$?
expect "merged, --sync fails" 7 "sync failed: ak-git-sync exited 3"

run "$pend" "$(mhead feat/x "$base")" 7 --sync
expect "--sync deletes the merged feature branch" 5 "deleted remote branch feat/x" "done: landed develop"
truth "feat/x is gone from origin" '! remote_has feat/x'
run "$pend" "$(mhead develop "$base")" 7 --sync
expect "--sync keeps develop" 5 "kept remote branch develop: protected"
run "$pend" "$(mhead main "$base")" 7 --sync
expect "--sync keeps main (production)" 5 "kept remote branch main: protected"
truth "develop and main stay on origin" 'remote_has develop && remote_has main'
run "$pend" "$(mhead hotfix/1/a "$base")" 7 --sync
expect "--sync keeps a branch a protectedBranches glob matches" 5 "kept remote branch hotfix/1/a: protected"
run "$pend" "$(mhead release/2 "$base")" 7 --sync
expect "--sync keeps release/* (not in protectedBranches)" 5 "kept remote branch release/2: protected"
mv "$P/.agent-kit/config.json" "$tmp/config.json"
run "$pend" "$(mhead release/3 "$base")" 7 --sync
expect "--sync keeps release/* without a config" 5 "kept remote branch release/3: protected"
mv "$tmp/config.json" "$P/.agent-kit/config.json"
truth "hotfix/1/a, release/2 and release/3 stay on origin" 'remote_has hotfix/1/a && remote_has release/2 && remote_has release/3'
run "$pend" "$(mhead feat/moved "$base")" 7 --sync
expect "--sync keeps a branch whose tip moved" 5 "kept remote branch feat/moved: its tip moved after the merge"
truth "feat/moved stays on origin" 'remote_has feat/moved'
run "$pend" "$(mhead fork-x "$base" true)" 7 --sync
expect "--sync keeps a fork PR's branch" 5 "kept remote branch fork-x: the PR comes from a fork"
truth "fork-x stays on origin" 'remote_has fork-x'
run "$pend" "$(mhead feat/x "$base")" 7 --sync
expect "--sync on an already-deleted branch" 5 "kept remote branch feat/x: already gone" "done: landed develop"
run "$pend" "$(mhead 'feat/$(x)' "$base")" 7 --sync
expect "--sync refuses a head name with shell characters" 5 "the name holds shell characters"

run '""' - 7 --interval 0
expect "empty checks output is a forge failure, never green" 4 "failed"
run "$pass" - 7; touch "$F/noauth"
out=$(cd "$P" && FAKE=$F PATH="$tmp/stub:$PATH" "$B/ak-pr-wait" 7 2>&1); rc=$?
expect "gh not authenticated" 4 "ak-doctor requirement"
# node, then gh, missing from PATH (ak-forge exits 3 for a missing gh).
mkdir -p "$tmp/nogh"
for c in bash mktemp rm head tail grep cat dirname readlink sed; do ln -s "$(command -v "$c")" "$tmp/nogh/$c"; done
ln -s "$tmp/stub/gh" "$tmp/nogh/gh"
out=$(cd "$P" && PATH="$tmp/nogh" "$B/ak-pr-wait" 7 2>&1); rc=$?
expect "node not installed: the launcher cannot start" 127 "node"
ln -s "$(command -v jq)" "$tmp/nogh/jq" && ln -s "$(command -v node)" "$tmp/nogh/node" && rm "$tmp/nogh/gh"
out=$(cd "$P" && PATH="$tmp/nogh" "$B/ak-pr-wait" 7 2>&1); rc=$?
expect "gh not installed" 4 "gh not found; ak-doctor requirement 'gh present'"

# A blocking manual job (GitLab's when: manual, allow_failure: false) is pending with blocking: true; the CLI name in
# the messages comes from ak-forge which (git.forge set in the case's config, restored after).
blk='{"name":"deploy","bucket":"pending","link":"x","blocking":true}'
run "[{\"name\":\"build\",\"bucket\":\"pass\",\"link\":\"$L\"},$blk]" - 7 --interval 0 --timeout 1
expect "a blocking manual job ends the wait" 8 "manual job deploy blocks the pipeline"
truth "blocking manual job: one poll, no wait" '[ "$(cat "$F/checks.n")" = 1 ] && [ ! -f "$F/sleep.log" ]'
run "[{\"name\":\"lint\",\"bucket\":\"pending\",\"link\":\"$L\"},$blk]
[{\"name\":\"lint\",\"bucket\":\"pass\",\"link\":\"$L\"},$blk]" - 7 --interval 0 --timeout 5
expect "a blocking manual job beside a pending check: exit 8 once the rest is done" 8 "manual job deploy blocks the pipeline"
truth "blocking manual job beside a pending check: two polls" '[ "$(cat "$F/checks.n")" = 2 ]'
run "[{\"name\":\"build\",\"bucket\":\"pass\",\"link\":\"$L\"},$blk,{\"name\":\"verify\",\"bucket\":\"pending\",\"link\":\"x\",\"blocking\":true,\"held\":true}]" - 7 --interval 0 --timeout 1
expect "exit 8 names the manual job, not the jobs it holds back" 8 "manual job deploy blocks the pipeline"
cp "$P/.agent-kit/config.json" "$tmp/config.keep"
mkdir -p "$tmp/noglab"
for c in node bash mktemp rm head tail grep cat dirname readlink sed jq git; do ln -s "$(command -v "$c")" "$tmp/noglab/$c"; done
jq '.git.forge = "gitlab"' "$tmp/config.keep" >"$P/.agent-kit/config.json"
out=$(cd "$P" && PATH="$tmp/noglab" "$B/ak-pr-wait" 7 2>&1); rc=$?
expect "gitlab, glab not installed" 4 "glab not found; ak-doctor requirement 'glab present': install the GitLab CLI and run glab auth login --hostname gitlab.com"
truth "gitlab, glab not installed: exactly one line" '[ "$out" = "glab not found; ak-doctor requirement '"'"'glab present'"'"': install the GitLab CLI and run glab auth login --hostname gitlab.com" ]'
jq '.git.forge = "svn"' "$tmp/config.keep" >"$P/.agent-kit/config.json"
out=$(cd "$P" && PATH="$tmp/stub:$PATH" "$B/ak-pr-wait" 7 2>&1); rc=$?
expect "an invalid git.forge" 4 'git.forge is "svn"; set github or gitlab in .agent-kit/config.json'
truth "an invalid git.forge: exactly ak-forge's line" '[ "$out" = "git.forge is \"svn\"; set github or gitlab in .agent-kit/config.json" ]'
cp "$tmp/config.keep" "$P/.agent-kit/config.json"

for a in "" "12a" "#5" "-1" "7 8" "7 --interval x" "7 --timeout" "7 --bogus"; do
  # shellcheck disable=SC2086  # word splitting builds the argument list
  run "$pass" - $a
  expect "bad argument '$a'" 64 "usage: ak-pr-wait"
done

if [ "$fail" = 0 ]; then echo "pr-wait: all passed"; else echo "pr-wait: FAILED"; exit 1; fi
