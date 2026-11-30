#!/usr/bin/env bash
# Proves ak-forge (ak-git) offline: a gh stub logs each call's argv (one line, printf %q) to $FAKE/gh.log, prints
# $FAKE/out.<arg1>_<arg2> (else {}) and $FAKE/err.<…> on stderr, exits $FAKE/rc.<…>, and applies --jq with real jq.
# Covers pr view's normalised fields and gh args, ref forms, pr checks (pending, no checks, run id), pr merge's
# default subject, the attribution refusal, pr create (number from the URL, no shell evaluation of the title),
# pr list / edit / diff / checkout args, gh's stderr on success, an empty option value, me, run list / log,
# comments, gh missing, not authenticated, a failing gh call and bad arguments.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
B="$KIT/plugins/ak-git/bin/ak-forge"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-forge.XXXXXX")" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
fail=0

mkdir -p "$tmp/stub" "$tmp/nogh"
cat >"$tmp/stub/gh" <<'EOF'
#!/usr/bin/env bash
{ printf '%q ' "$@"; echo; } >>"$FAKE/gh.log"
echo "${GH_PROMPT_DISABLED:-unset}" >"$FAKE/prompt"
# gh pr merge --delete-branch removes the linked worktree holding the head (git worktree remove) and runs git branch -D
for a in "$@"; do [ "$a" = --delete-branch ] && [ -f "$FAKE/wt" ] && git worktree remove --force "$(cat "$FAKE/wt")"; done
k=$(printf '%s_%s' "${1:-}" "${2:-}" | tr / _)
f=""
while [ $# -gt 0 ]; do [ "$1" = --jq ] && f=$2; shift; done
[ -f "$FAKE/err.$k" ] && cat "$FAKE/err.$k" >&2
if [ -f "$FAKE/out.$k" ]; then o=$(cat "$FAKE/out.$k"); else o='{}'; fi
if [ -n "$f" ]; then jq -r "$f" <<<"$o"; else printf '%s\n' "$o"; fi
exit "$(cat "$FAKE/rc.$k" 2>/dev/null || echo 0)"
EOF
chmod +x "$tmp/stub/gh"
for c in node bash jq mktemp rm head tail grep cat dirname readlink sed; do ln -s "$(command -v "$c")" "$tmp/nogh/$c"; done

n=0
fresh() { n=$((n + 1)); F="$tmp/case$n"; mkdir -p "$F"; }
run() { # run <args...> in $F: sets out, err, rc
  rc=0
  out=$(cd "$F" && FAKE=$F PATH="$tmp/stub:$PATH" "$B" "$@" 2>"$F/stderr") || rc=$?
  err=$(cat "$F/stderr")
}
log() { cat "$F/gh.log" 2>/dev/null; }
q() { printf '%q ' "$@"; } # one expected gh.log line
check() { # check <name> <want> <got>
  if [ "$2" = "$3" ]; then echo "ok $1"
  else fail=1; echo "FAIL $1:"; diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | sed 's/^/  /'; fi
}

VIEW='number,title,url,state,isDraft,author,headRefName,baseRefName,headRefOid,isCrossRepository,mergeCommit,mergeable,mergeStateStatus'
fresh
echo '{"number":12,"title":"t","url":"u","state":"OPEN","isDraft":false,"author":{"login":"a"},"headRefName":"feat/x","baseRefName":"develop","headRefOid":"abc","isCrossRepository":false,"mergeCommit":null,"mergeable":"UNKNOWN","mergeStateStatus":"CLEAN"}' >"$F/out.pr_view"
run pr view 12
check "pr view: gh args" "$(q pr view 12 --json "$VIEW")" "$(log)"
check "pr view: keys" '["author","base","crossRepo","draft","head","headSha","mergeCommit","mergeState","number","state","title","url"]' "$(jq -c keys <<<"$out")"
check "pr view: not MERGEABLE + CLEAN is UNKNOWN" UNKNOWN "$(jq -r .mergeState <<<"$out")"
check "pr view: author login, no merge commit" '"a" null' "$(jq -c '.author, .mergeCommit' <<<"$out" | paste -sd' ' -)"
check "pr view: GH_PROMPT_DISABLED exported" 1 "$(cat "$F/prompt")"

fresh
echo '{"state":"MERGED","mergeCommit":{"oid":"def"},"mergeable":"MERGEABLE","mergeStateStatus":"CLEAN"}' >"$F/out.pr_view"
run pr view
check "pr view (current branch): gh args" "$(q pr view --json "$VIEW")" "$(log)"
check "pr view: merge commit oid, MERGEABLE + CLEAN stays CLEAN" '"MERGED" "def" "CLEAN"' "$(jq -c '.state, .mergeCommit, .mergeState' <<<"$out" | paste -sd' ' -)"

fresh
echo '{"mergeable":"UNKNOWN","mergeStateStatus":"HAS_HOOKS"}' >"$F/out.pr_view"
run pr view 12
check "pr view: not MERGEABLE + HAS_HOOKS is UNKNOWN" UNKNOWN "$(jq -r .mergeState <<<"$out")"

for r in '#12' 'https://github.com/o/r/pull/12' 'https://github.com/o/r/pull/12/files?x#y' 'https://github.com/o/r/pull/12#c'; do
  fresh; run pr view "$r"
  check "ref '$r'" "$(q pr view 12)" "$(log | cut -d' ' -f1-3) "
done
for r in '12a' '../12' '' 'https://github.com/o/r/pull/12x' 'https://evil.example/o/r/pull/12' '#-1'; do
  fresh; run pr view "$r"
  check "bad ref '$r': exit 64, gh not called" "64 0" "$rc $(log | wc -l | tr -d ' ')"
done

fresh
echo '[{"name":"gates","bucket":"pending","link":"https://github.com/o/r/actions/runs/123/job/9"}]' >"$F/out.pr_checks"
echo 8 >"$F/rc.pr_checks"
run pr checks 5
check "pr checks: gh args" "$(q pr checks 5 --json name,bucket,link)" "$(log)"
check "pr checks: gh exit 8 (pending) is success, id from the run link" \
  '0 [{"name":"gates","bucket":"pending","link":"https://github.com/o/r/actions/runs/123/job/9","id":"123"}]' "$rc $out"
fresh
echo '[{"name":"ext","bucket":"pass","link":"https://example.com/check/1"}]' >"$F/out.pr_checks"
run pr checks 5
check "pr checks: a link without a run id" "0 null" "$rc $(jq -c '.[0].id' <<<"$out")"
fresh
echo "no checks reported on the 'x' branch" >"$F/err.pr_checks"; echo 1 >"$F/rc.pr_checks"
run pr checks 5
check "pr checks: no checks reported is []" "0 []" "$rc $out"
fresh
echo "HTTP 502: bad gateway" >"$F/err.pr_checks"; echo 1 >"$F/rc.pr_checks"
run pr checks 5
check "pr checks: another gh error is exit 1 with its first line" "1 ak-forge: HTTP 502: bad gateway" "$rc $err"

gitrepo() { git init -q "$F"; } # --delete-branch asks ak-git-sync --is-protected, which needs a repo
V='{"title":"fix: x","headRefName":"feat/x","headRefOid":"abc1234","isCrossRepository":false}'
fresh; gitrepo
echo "$V" >"$F/out.pr_view"; echo body >"$F/b"
run pr merge 12 --sha abc1234 --body-file b
check "pr merge: default subject '<title> (#n)', squash, only the green sha" "$(q pr merge 12 --squash --match-head-commit abc1234 --subject 'fix: x (#12)' --body-file b)" "$(log | grep '^pr merge')"
check "pr merge: exit 0, no output, one pr view" "0  1" "$rc $out $(log | grep -c '^pr view')"
fresh
echo "$V" >"$F/out.pr_view"; echo body >"$F/b"; echo 'a note' >"$F/err.pr_merge"
run pr merge 12 --sha abc1234 --body-file b
check "pr merge: gh's stderr forwarded on success" "0 a note" "$rc $err"
fresh
jq -c '.headRefOid = "def5678"' <<<"$V" >"$F/out.pr_view"; echo body >"$F/b"
run pr merge 12 --sha abc1234 --body-file b
check "pr merge: a head other than --sha is exit 6, no pr merge" \
  "6 ak-forge: head moved: PR 12 is at def5678, not abc1234; wait for its checks again 0" "$rc $err $(log | grep -c '^pr merge')"
for a in "--body-file b" "--sha abc --body-file b" "--sha ABC1234 --body-file b" "--sha abc1234;x --body-file b"; do
  fresh; echo body >"$F/b"
  # shellcheck disable=SC2086  # word splitting builds the argument list
  run pr merge 12 $a
  check "pr merge without a valid --sha ($a): exit 64, gh not called" "64 0" "$rc $(log | wc -l | tr -d ' ')"
done
for h in main develop release/1.2 prod; do # the default, protectedBranches, release/*, the production branch
  fresh; gitrepo
  mkdir -p "$F/.agent-kit"
  echo '{"protectedBranches":["develop"],"branchStrategy":{"development":"main","production":"prod"}}' >"$F/.agent-kit/config.json"
  jq -c --arg h "$h" '.headRefName = $h' <<<"$V" >"$F/out.pr_view"; echo body >"$F/b"
  run pr merge 12 --sha abc1234 --body-file b --delete-branch
  check "pr merge --delete-branch on protected head $h: exit 2, no pr merge" \
    "2 ak-forge: refused, --delete-branch on protected branch $h; merge without it 0" "$rc $err $(log | grep -c '^pr merge')"
done
fresh # not a git repo: ak-git-sync cannot tell, so the head counts as protected
echo "$V" >"$F/out.pr_view"; echo body >"$F/b"
run pr merge 12 --sha abc1234 --body-file b --delete-branch
check "pr merge --delete-branch where protection cannot be read: exit 2, no pr merge" "2 0" "$rc $(log | grep -c '^pr merge')"

# --delete-branch never reaches gh (gh would remove the linked worktree holding the head and git branch -D it; the
# stub does that when given the flag): ak-forge deletes the remote branch itself under ak-pr-wait --sync's guards.
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t # CI has no git identity
dr() { # dr <head> [isCrossRepository]: $F a clone of a bare origin with <head> pushed and checked out in a linked
  # worktree holding an ignored .env.local; the PR view names <head> at the pushed sha
  fresh; git init -q --bare "$F/origin.git"; git init -q "$F/w"
  git -C "$F/w" remote add origin "$F/origin.git"
  echo .env.local >"$F/w/.gitignore"; git -C "$F/w" add .gitignore; git -C "$F/w" commit -q -m base
  git -C "$F/w" branch "$1"; git -C "$F/w" push -q origin HEAD "$1"
  git -C "$F/w" worktree add -q "$F/w/.claude/worktrees/x" "$1"; echo SECRET=1 >"$F/w/.claude/worktrees/x/.env.local"
  echo "$F/w/.claude/worktrees/x" >"$F/wt"
  S=$(git -C "$F/w" rev-parse "$1"); echo body >"$F/b"
  jq -n -c --arg h "$1" --arg s "$S" --argjson c "${2:-false}" \
    '{title: "fix: x", headRefName: $h, headRefOid: $s, isCrossRepository: $c}' >"$F/out.pr_view"
}
drun() { rc=0; out=$(cd "$F/w" && FAKE=$F PATH="$tmp/stub:$PATH" "$B" "$@" 2>"$F/stderr") || rc=$?; err=$(cat "$F/stderr"); }
dr feat/x; drun pr merge 12 --sha "$S" --body-file ../b --delete-branch
check "--delete-branch: gh pr merge never gets --delete-branch" "0 0" "$rc $(log | grep '^pr merge' | grep -c -- --delete-branch)"
check "--delete-branch: the linked worktree, its ignored .env.local and the local branch stay" "SECRET=1 feat/x" \
  "$(cat "$F/w/.claude/worktrees/x/.env.local" 2>/dev/null) $(git -C "$F/w" branch --list feat/x | tr -d ' *+')"
check "--delete-branch: the remote branch is deleted" "deleted remote branch feat/x 0" \
  "$err $(git -C "$F/w" ls-remote origin refs/heads/feat/x | wc -l | tr -d ' ')"
dr feat/x; git -C "$F/w" push -q origin --delete feat/x; drun pr merge 12 --sha "$S" --body-file ../b --delete-branch
check "--delete-branch, remote branch already gone: kept, exit 0" "0 kept remote branch feat/x: already gone" "$rc $err"
dr feat/x; git -C "$F/w/.claude/worktrees/x" commit -q --allow-empty -m late; git -C "$F/w/.claude/worktrees/x" push -q origin feat/x
drun pr merge 12 --sha "$S" --body-file ../b --delete-branch
check "--delete-branch, a push after the merge: kept, exit 0" "0 1" "$rc $(grep -c '^kept remote branch feat/x: its tip moved after the merge' <<<"$err")"
dr feat/x true; drun pr merge 12 --sha "$S" --body-file ../b --delete-branch
check "--delete-branch on a fork's PR: kept, the branch stays" "0 kept remote branch feat/x: the PR comes from a fork 1" \
  "$rc $err $(git -C "$F/w" ls-remote origin refs/heads/feat/x | wc -l | tr -d ' ')"
dr feat/x; echo 'Head branch was modified' >"$F/err.pr_merge"; echo 1 >"$F/rc.pr_merge"
drun pr merge 12 --sha "$S" --body-file ../b --delete-branch
check "--delete-branch, gh refuses the merge: exit 1, nothing deleted" "1 ak-forge: Head branch was modified 1" \
  "$rc $err $(git -C "$F/w" ls-remote origin refs/heads/feat/x | wc -l | tr -d ' ')"

fresh
echo 'HTTP 404' >"$F/err.pr_view"; echo 1 >"$F/rc.pr_view"; echo body >"$F/b"
run pr merge 12 --sha abc1234 --body-file b
check "pr merge: a failing pr view is exit 1 with its line, no pr merge" "1 ak-forge: HTTP 404 0" "$rc $err $(log | grep -c '^pr merge')"
fresh
jq -c '.title = "Generated with x"' <<<"$V" >"$F/out.pr_view"; echo body >"$F/b"
run pr merge 12 --sha abc1234 --body-file b
check "attribution in the PR title (default subject): exit 2, no pr merge" "2 0" "$rc $(log | grep -c '^pr merge')"
fresh
echo 'feat: y' >"$F/s"; echo body >"$F/b"; echo "$V" >"$F/out.pr_view"
run pr merge '#12' --sha abc1234 --subject-file s --body-file b
check "pr merge --subject-file: that subject" "$(q pr merge 12 --squash --match-head-commit abc1234 --subject 'feat: y' --body-file b)" "$(log | grep '^pr merge')"

fresh
printf 'body\n\nco-authored-by: a <a@b>\n' >"$F/b"; echo "$V" >"$F/out.pr_view"
run pr merge 12 --sha abc1234 --body-file b
check "attribution in the body: exit 2, no gh call (not even pr view)" "2 0" "$rc $(log | wc -l | tr -d ' ')"
for l in '🤖 Generated with [Claude Code](https://claude.com/claude-code)' ' Co-authored-by: a <a@b>' \
  'Generated  with x' '- GENERATED WITH x'; do
  fresh
  printf 'body\n\n%s\n' "$l" >"$F/b"
  run pr merge 12 --sha abc1234 --body-file b
  check "attribution line '$l' in the body: exit 2, no gh call" "2 0" "$rc $(log | wc -l | tr -d ' ')"
done
fresh
printf 'Regenerated with care.\nGenerated within limits.\n' >"$F/b"; echo "$V" >"$F/out.pr_view"
run pr merge 12 --sha abc1234 --body-file b
check "no attribution line: 'Regenerated with', 'Generated within' merge" "0 1" "$rc $(log | grep -c '^pr merge')"
fresh
echo 'Generated with x' >"$F/s"; echo body >"$F/b"
run pr merge 12 --sha abc1234 --subject-file s --body-file b
check "attribution in the subject file: exit 2, no pr merge" "2 0" "$rc $(log | grep -c '^pr merge')"
fresh
echo 'Generated with x' >"$F/t"; echo body >"$F/b"
run pr create --base develop --head feat/x --title-file t --body-file b
check "attribution in the pr create title: exit 2, no gh call" "2 0" "$rc $(log | wc -l | tr -d ' ')"
fresh
echo 'feat: z' >"$F/t"; printf 'body\n\nco-authored-by: a <a@b>\n' >"$F/b"
run pr create --base develop --head feat/x --title-file t --body-file b
check "attribution in the pr create body: exit 2, no gh call" "2 0" "$rc $(log | wc -l | tr -d ' ')"
fresh
echo 'Generated with x' >"$F/t"
run pr edit 3 --title-file t
check "attribution in the pr edit title: exit 2, no gh call" "2 0" "$rc $(log | wc -l | tr -d ' ')"

fresh
echo 'feat: z' >"$F/t"; echo body >"$F/b"; echo 'https://github.com/o/r/pull/41' >"$F/out.pr_create"
run pr create --base develop --head feat/x --title-file t --body-file b
check "pr create: gh args" "$(q pr create --base develop --head feat/x --title 'feat: z' --body-file b)" "$(log)"
check "pr create: number from the printed URL" '{"number":41,"url":"https://github.com/o/r/pull/41"}' "$out"
fresh
# shellcheck disable=SC2016  # the literal text is the point: it must reach gh unevaluated
printf '%s\n' '$(touch $FAKE/pwned)' >"$F/t"; echo body >"$F/b"; echo 'https://github.com/o/r/pull/42' >"$F/out.pr_create"
run pr create --base develop --head feat/x --title-file t --body-file b
check "pr create: the title is not evaluated" "0 no" "$rc $([ -e "$F/pwned" ] && echo yes || echo no)"
# shellcheck disable=SC2016
check "pr create: the literal title reached gh" "$(q pr create --base develop --head feat/x --title '$(touch $FAKE/pwned)' --body-file b)" "$(log)"

fresh
echo '[{"number":5,"state":"MERGED","headRefName":"feat/x","headRefOid":"abc","title":"x"}]' >"$F/out.pr_list"
run pr list --state merged --head feat/x
check "pr list: gh args" "$(q pr list --head feat/x --state merged --json number,title,url,state,headRefName,headRefOid)" "$(log)"
check "pr list: normalised" '[{"number":5,"title":"x","url":null,"state":"MERGED","head":"feat/x","headSha":"abc"}]' "$out"
fresh
run pr list --base x --state open --limit 3
check "pr list --base --limit: gh args" "$(q pr list --base x --state open --limit 3 --json number,title,url,state,headRefName,headRefOid)" "$(log)"
fresh
run pr edit 3 --base d
check "pr edit --base: gh args" "0 $(q pr edit 3 --base d)" "$rc $(log)"
fresh
echo 'a.sh' >"$F/out.pr_diff"
run pr diff 3 --name-only
check "pr diff --name-only: gh args, names on stdout" "$(q pr diff 3 --name-only)a.sh" "$(log)$out"
fresh
echo "Switched to branch 'feat/x'" >"$F/err.pr_checkout"
run pr checkout 3
check "pr checkout: gh args, gh's stderr forwarded" "$(q pr checkout 3)Switched to branch 'feat/x'" "$(log)$err"

fresh
echo '{"login":"ivan"}' >"$F/out.api_user"
run me
check "me: login" "$(q api user --jq .login)ivan" "$(log)$out"

fresh
echo '[{"databaseId":7,"name":"ci","status":"completed","conclusion":"failure","url":"u","event":"push"}]' >"$F/out.run_list"
run run list --branch feat/x --limit 3
check "run list: gh args" "$(q run list --branch feat/x --limit 3 --json databaseId,name,status,conclusion,url)" "$(log)"
check "run list: normalised" '[{"id":"7","name":"ci","status":"completed","conclusion":"failure","url":"u"}]' "$out"
fresh
seq 1 200 >"$F/out.run_view"
run run log 7
check "run log: last 150 lines of the failed steps" "$(q run view 7 --log-failed)150 51 200" "$(log)$(wc -l <<<"$out" | tr -d ' ') $(head -n1 <<<"$out") $(tail -n1 <<<"$out")"
fresh
run run rerun 7 --failed
check "run rerun --failed" "$(q run rerun 7 --failed)" "$(log)"

fresh
echo '[{"path":"a.sh","line":3,"body":"nit","id":1}]' >"$F/out.api_repos_{owner}_{repo}_pulls_9_comments"
run pr comments 9
check "pr comments: gh args" "$(q api 'repos/{owner}/{repo}/pulls/9/comments')" "$(log)"
check "pr comments: normalised" '[{"path":"a.sh","line":3,"body":"nit"}]' "$out"

fresh
echo "no pull requests found for branch \"x\"" >"$F/err.pr_view"; echo 1 >"$F/rc.pr_view"
run pr view
check "gh fails: exit 1, its first stderr line" "1 ak-forge: no pull requests found for branch \"x\"" "$rc $err"

fresh
rc=0; err=$(cd "$F" && FAKE=$F PATH="$tmp/nogh" "$B" auth 2>&1 >/dev/null) || rc=$?
check "gh not installed: exit 3" "3 yes" "$rc $(grep -q 'gh not found' <<<"$err" && echo yes || echo no)"
fresh
echo 1 >"$F/rc.auth_status"
run auth
check "auth: not authenticated is exit 4" 4 "$rc"
fresh
run auth
check "auth: ok" "0 $(q auth status)" "$rc $(log)"

for a in "" "pr" "pr bogus 1" "bogus" "me x" "pr merge 12" "pr merge 12 --body-file missing" "pr list --state open2" \
  "pr list --limit x" "pr create --base d --head h --title-file t" "pr edit 3" "pr view 1 2" "run log x" "run list" \
  "pr checks" "pr view --bogus"; do
  fresh; echo t >"$F/t"
  # shellcheck disable=SC2086  # word splitting builds the argument list
  run $a
  check "usage '$a': exit 64, gh not called" "64 0" "$rc $(log | wc -l | tr -d ' ')"
done
empty() { # empty <args…>: an empty argument is usage (exit 64), gh not called
  fresh; echo t >"$F/t"
  run "$@"
  check "usage with an empty argument: $(q "$@")" "64 0" "$rc $(log | wc -l | tr -d ' ')"
}
empty pr list ""
empty run list --branch x ""
empty pr diff 1 ""
empty pr merge 1 --sha abc1234 --body-file t ""
empty pr merge 1 --sha "" --body-file t
empty "pr list" # one word holding a space is no verb
empty pr list --base "" --state open
empty pr edit 3 --base ""
empty run list --branch "" --limit 3

# Forge detection (git.forge, git.forgeHost, the origin host, the glab probe): a glab stub logs to $FAKE/glab.log and
# answers from $FAKE/gout|gerr|grc.<arg1>_<arg2>; repo makes $F a git repo with an origin and a config.
cat >"$tmp/stub/glab" <<'EOF'
#!/usr/bin/env bash
{ printf '%q ' "$@"; echo; } >>"$FAKE/glab.log"
k=$(printf '%s_%s' "${1:-}" "${2:-}" | tr / _)
[ -f "$FAKE/gerr.$k" ] && cat "$FAKE/gerr.$k" >&2
[ -f "$FAKE/gout.$k" ] && cat "$FAKE/gout.$k"
exit "$(cat "$FAKE/grc.$k" 2>/dev/null || echo 0)"
EOF
chmod +x "$tmp/stub/glab"
mkdir -p "$tmp/noforge"
for c in node bash jq mktemp rm head tail grep cat dirname readlink sed git; do ln -s "$(command -v "$c")" "$tmp/noforge/$c"; done
repo() { # repo <origin|-> [config json]: a fresh git repo in $F with that origin and .agent-kit/config.json
  fresh; git init -q "$F"
  [ "$1" = - ] || git -C "$F" remote add origin "$1"
  [ -z "${2:-}" ] || { mkdir -p "$F/.agent-kit"; printf '%s\n' "$2" >"$F/.agent-kit/config.json"; }
}
glog() { cat "$F/glab.log" 2>/dev/null; }
calls() { glog | wc -l | tr -d ' '; }
for c in 'git@gitlab.com:grp/sub/proj.git|gitlab gitlab.com grp/sub/proj' \
  'git@gitlab.com-acct:acme/widget.git|gitlab gitlab.com acme/widget' \
  'git@github.com-acct:o/r.git|github github.com o/r' 'https://github.com/o/r|github github.com o/r' \
  '/srv/x.git|github github.com -' 'file:///srv/x.git|github github.com -'; do
  repo "${c%%|*}"; run which
  check "which: origin ${c%%|*}" "0 ${c#*|} 0" "$rc $out $(calls)"
done
repo -; run which
check "which: no origin is github (gh decides)" "0 github github.com -" "$rc $out"
repo 'ssh://git@gitlab.example.com:2222/grp/proj.git' '{"git":{"forge":"gitlab"}}'; run which
check "which: git.forge gitlab on a self-hosted ssh:// origin, glab not called" "gitlab gitlab.example.com grp/proj 0" "$out $(calls)"
repo 'https://oauth2:tok123@gitlab.example.com/grp/proj.git'; run which
check "which: self-hosted host, glab logged in there" "gitlab gitlab.example.com grp/proj" "$out"
check "which: no credentials in the output" "0" "$(grep -c tok123 <<<"$out$err")"
check "which: glab probe args" "$(q auth status --hostname gitlab.example.com)" "$(glog)"
repo 'https://oauth2:tok123@gitlab.example.com/grp/proj.git'; echo 1 >"$F/grc.auth_status"; run which
check "which: an unknown host glab is not logged in to is github (gh decides, as before)" "github gitlab.example.com grp/proj" "$out"
repo 'https://oauth2:tok123@gitlab.example.com/grp/proj.git'; echo 1 >"$F/grc.auth_status"; run auth
check "unknown host, glab not logged in there: the verb runs gh, glab only probed" \
  "0 1 $(q auth status)" "$rc $(calls) $(log)"
repo 'https://oauth2:tok123@gitlab.example.com/grp/proj.git'; run which --offline
check "which --offline: no probe, github" "github gitlab.example.com grp/proj 0" "$out $(calls)"
# GitHub origins whose host is not github.com stay github (PR 1 parity): an SSH alias, GitHub's SSH-over-443 host, GHE.
for c in 'git@github-work:o/r.git|github github-work o/r' 'ssh://git@ssh.github.com:443/o/r.git|github github.com o/r' \
  'https://ghe.example.com/o/r.git|github ghe.example.com o/r'; do
  repo "${c%%|*}"; echo 1 >"$F/grc.auth_status"; echo '[]' >"$F/out.pr_list"; run which
  check "which: GitHub origin ${c%%|*}" "${c#*|}" "$out"
  run pr list
  check "pr list on ${c%%|*}: gh runs" "0 []" "$rc $out"
done
repo - '{"git":{"forge":"gitlab"}}'; run me
check "git.forge gitlab without an origin: a verb exits 5, no glab call" \
  "5 ak-forge: no origin remote; cannot name the GitLab project 0" "$rc $err $(calls)"
repo 'git@work-gl:grp/proj.git' '{"git":{"forge":"gitlab","forgeHost":"gitlab.example.com"}}'; run which
check "which: git.forgeHost replaces an SSH alias host" "gitlab gitlab.example.com grp/proj" "$out"
repo 'git@gitlab.com:acme/widget.git' '{"git":{"forge":"bitbucket"}}'; run which
check "which: an invalid git.forge is none" "0 none gitlab.com acme/widget" "$rc $out"
run me
check "invalid git.forge: a verb exits 5 naming the value" \
  '5 ak-forge: git.forge is "bitbucket"; set github or gitlab in .agent-kit/config.json' "$rc $err"
repo 'git@gitlab.com:acme/widget.git'
rc=0; err=$(cd "$F" && FAKE=$F PATH="$tmp/noforge" "$B" auth 2>&1 >/dev/null) || rc=$?
check "gitlab, glab not installed: exit 3" "3 ak-forge: glab not found; ak-doctor requirement 'glab present'" "$rc $err"
rc=0; out=$(cd "$F" && FAKE=$F PATH="$tmp/noforge" "$B" which 2>/dev/null) || rc=$?
check "which needs neither gh nor glab" "0 gitlab gitlab.com acme/widget" "$rc $out"
echo 1 >"$F/grc.auth_status"; run auth
check "gitlab auth: not authenticated is exit 4 with glab's login line" \
  "4 ak-forge: glab is not authenticated; run glab auth login --hostname gitlab.com" "$rc $err"
rm -f "$F/glab.log" "$F/grc.auth_status"; run auth
check "gitlab auth: ok, glab args" "0 $(q auth status --hostname gitlab.com)" "$rc $(glog)"
run which extra
check "usage 'which extra': exit 64" 64 "$rc"
fresh; run pr rebase 12
check "pr rebase on GitHub: exit 64, gh not called" "64 0" "$rc $(log | wc -l | tr -d ' ')"
repo 'git@github.com:o/r.git'; run project
check "project on GitHub: the path, no gh call" '0 {"path":"o/r"} 0' "$rc $out $(log | wc -l | tr -d ' ')"
fresh; run project
check "project without an origin: path null" '{"path":null}' "$out"
fresh
echo 'feat: z' >"$F/t"; echo body >"$F/b"; echo 'https://github.com/o/r/pull/41' >"$F/out.pr_create"
run pr create --base develop --head feat/x --title-file t --body-file b --no-squash
check "pr create --no-squash on GitHub: accepted, no gh flag" "0 $(q pr create --base develop --head feat/x --title 'feat: z' --body-file b)" "$rc $(log)"

if [ "$fail" = 0 ]; then echo "forge: all passed"; else echo "forge: FAILED"; exit 1; fi
