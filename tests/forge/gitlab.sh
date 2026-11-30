#!/usr/bin/env bash
# Proves ak-forge's GitLab backend (ak-git) offline: each case is a git repo with origin git@gitlab.com:acme/widget.git;
# a glab stub logs each call's argv (one line, printf %q) to $FAKE/glab.log, saves its stdin to $FAKE/stdin.<key> when
# an argument is "-", records GLAB_NO_PROMPT, prints $FAKE/out.<key> (else {}) and $FAKE/err.<key>, exits $FAKE/rc.<key>.
# key: <arg1>_<arg2>, for api api_<last argument>, every character outside [A-Za-z0-9._-] turned into _.
# Covers pr view's mapping (state, mergeState per detailed_merge_status, blockedBy, crossRepo, mergeCommit), ref forms
# (!n, MR URLs of this project only), pr checks' bucket per job status and pagination, pr create (body on stdin,
# squash flag per squash_option and --no-squash), pr list / edit, me, run rerun / log / list, comments, diff
# --name-only, project, the attribution refusal, and pr merge per merge method x squash option with the commit scan.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
B="$KIT/plugins/ak-git/bin/ak-forge"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-forge-gl.XXXXXX")" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
fail=0
# The runner has no global git identity: every commit below needs its own.
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

mkdir -p "$tmp/stub"
cat >"$tmp/stub/glab" <<'EOF'
#!/usr/bin/env bash
{ printf '%q ' "$@"; echo; } >>"$FAKE/glab.log"
echo "${GLAB_NO_PROMPT:-unset}" >"$FAKE/prompt"
if [ "${1:-}" = api ]; then k="api_${!#}"; else k="${1:-}_${2:-}"; fi
k=$(printf '%s' "$k" | tr -c 'A-Za-z0-9._-' _)
for a in "$@"; do [ "$a" = - ] && { cat >"$FAKE/stdin.$k"; break; }; done
[ -f "$FAKE/err.$k" ] && cat "$FAKE/err.$k" >&2
if [ -f "$FAKE/out.$k" ]; then cat "$FAKE/out.$k"; elif [[ $k == *per_page* ]]; then echo '[]'; else echo '{}'; fi
exit "$(cat "$FAKE/rc.$k" 2>/dev/null || echo 0)"
EOF
chmod +x "$tmp/stub/glab"
printf '#!/bin/sh\necho "gh called" >>"$FAKE/gh.log"; exit 1\n' >"$tmp/stub/gh"
chmod +x "$tmp/stub/gh"

# sleep stub: logs each wait; when $FAKE/drop exists the first wait removes feat/x from the fake remote (the async removal)
printf '#!/usr/bin/env bash\necho "$1" >>"$FAKE/sleep.log"\nif [ -f "$FAKE/drop" ]; then git -C "$FAKE/bare.git" update-ref -d refs/heads/feat/x; rm "$FAKE/drop"; fi\n' >"$tmp/stub/sleep"
chmod +x "$tmp/stub/sleep"

n=0
fresh() { # fresh [origin]: a git repo in $F
  n=$((n + 1)); F="$tmp/case$n"; mkdir -p "$F"; git init -q "$F"
  git -C "$F" remote add origin "${1:-git@gitlab.com:acme/widget.git}"
}
run() { # run <args...> in $F: sets out, err, rc
  rc=0
  out=$(cd "$F" && FAKE=$F PATH="$tmp/stub:$PATH" "$B" "$@" 2>"$F/stderr") || rc=$?
  err=$(cat "$F/stderr")
}
log() { cat "$F/glab.log" 2>/dev/null; }
calls() { log | wc -l | tr -d ' '; }
q() { printf '%q ' "$@"; } # one expected glab.log line
check() { # check <name> <want> <got>
  if [ "$2" = "$3" ]; then echo "ok $1"
  else fail=1; echo "FAIL $1:"; diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | sed 's/^/  /'; fi
}
R=(-R gitlab.com/acme/widget)
P=projects/acme%2Fwidget

# pr view
fresh
echo '{"iid":12,"title":"t","web_url":"u","state":"opened","draft":false,"author":{"username":"a"},"source_branch":"feat/x","target_branch":"develop","sha":"abc","source_project_id":1,"target_project_id":1,"merge_commit_sha":null,"squash_commit_sha":null,"detailed_merge_status":"mergeable"}' >"$F/out.mr_view"
run pr view 12
check "pr view: glab args" "$(q mr view 12 "${R[@]}" -F json)" "$(log)"
check "pr view: GLAB_NO_PROMPT exported" 1 "$(cat "$F/prompt")"
check "pr view: keys" '["author","base","blockedBy","crossRepo","draft","head","headSha","mergeCommit","mergeState","number","state","title","url"]' "$(jq -c keys <<<"$out")"
check "pr view: fields" '{"number":12,"title":"t","url":"u","state":"OPEN","draft":false,"author":"a","head":"feat/x","base":"develop","headSha":"abc","crossRepo":false,"mergeCommit":null,"mergeState":"CLEAN","blockedBy":[]}' "$out"
for c in mergeable:CLEAN checking:UNKNOWN unchecked:UNKNOWN preparing:UNKNOWN approvals_syncing:UNKNOWN \
  need_rebase:BEHIND conflict:DIRTY ci_must_pass:PENDING ci_still_running:PENDING not_approved:BLOCKED \
  requested_changes:BLOCKED discussions_not_resolved:BLOCKED merge_request_blocked:BLOCKED jira_association_missing:BLOCKED \
  status_checks_must_pass:BLOCKED security_policy_violations:BLOCKED draft_status:BLOCKED not_open:BLOCKED \
  commits_status:BLOCKED merge_time:BLOCKED security_policy_pipeline_check:BLOCKED locked_paths:BLOCKED \
  locked_lfs_files:BLOCKED title_regex:BLOCKED \
  bogus_new_status:BLOCKED; do
  fresh; echo "{\"state\":\"opened\",\"detailed_merge_status\":\"${c%%:*}\"}" >"$F/out.mr_view"
  run pr view 12
  b='[]'; [ "${c#*:}" = BLOCKED ] && b="[\"${c%%:*}\"]"
  check "mergeState: ${c%%:*}" "${c#*:} $b" "$(jq -r '.mergeState + " " + (.blockedBy | tojson)' <<<"$out")"
done
got=""
for s in opened merged closed locked; do
  fresh; echo "{\"state\":\"$s\"}" >"$F/out.mr_view"; run pr view 12; got="$got $(jq -r .state <<<"$out")"
done
check "state: opened merged closed locked" " OPEN MERGED CLOSED CLOSED" "$got"
fresh; echo '{"source_project_id":1,"target_project_id":2}' >"$F/out.mr_view"; run pr view 12
check "crossRepo: source project != target project" true "$(jq .crossRepo <<<"$out")"
for c in '{"state":"merged","merge_commit_sha":"m1","squash_commit_sha":"s1","sha":"h1"}|"m1"' \
  '{"state":"merged","merge_commit_sha":null,"squash_commit_sha":"s1","sha":"h1"}|"s1"' \
  '{"state":"merged","merge_commit_sha":"","squash_commit_sha":"s1","sha":"h1"}|"s1"' \
  '{"state":"merged","merge_commit_sha":null,"squash_commit_sha":null,"sha":"h1"}|"h1"' \
  '{"state":"merged","merge_commit_sha":"","squash_commit_sha":"","sha":"h1"}|"h1"' \
  '{"state":"opened","merge_commit_sha":null,"squash_commit_sha":null,"sha":"h1"}|null' \
  '{"state":"opened","merge_commit_sha":"","squash_commit_sha":"","sha":"h1"}|null'; do
  fresh; echo "${c%|*}" >"$F/out.mr_view"; run pr view 12
  check "mergeCommit of ${c%|*}" "${c#*|}" "$(jq -c .mergeCommit <<<"$out")"
done
fresh; git -C "$F" checkout -q -b feat/cur; run pr view
check "pr view (current branch): the branch name is the ref" "$(q mr view feat/cur "${R[@]}" -F json)" "$(log)"
fresh; git -C "$F" commit -q --allow-empty -m x; git -C "$F" checkout -q --detach; run pr view
check "pr view, detached HEAD: exit 1, no glab call" "1 ak-forge: no current branch 0" "$rc $err $(calls)"

# refs
for r in '!12' '#12' '12' 'https://gitlab.com/acme/widget/-/merge_requests/12' \
  'https://gitlab.com/acme/widget/-/merge_requests/12/diffs?x#y'; do
  fresh; run pr view "$r"
  check "ref '$r'" "$(q mr view 12)" "$(log | cut -d' ' -f1-3) "
done
for r in 'https://gitlab.com/other/proj/-/merge_requests/12' 'https://evil.example/acme/widget/-/merge_requests/12' \
  '!12a' 'https://gitlab.com/acme/widget/-/merge_requests/12x' 'https://github.com/acme/widget/pull/12' \
  'https://gitlab.com/acme/widgetx/-/merge_requests/12' 'https://gitlab.com/acme.widget/-/merge_requests/12'; do
  fresh; run pr view "$r"
  check "bad ref '$r': exit 64, glab not called" "64 0" "$rc $(calls)"
done
fresh git@gitlab.com:grp/sub/proj.git; run pr view 'https://gitlab.com/grp/sub/proj/-/merge_requests/7'
check "ref: MR URL of a nested-group project" "$(q mr view 7 -R gitlab.com/grp/sub/proj -F json)" "$(log)"

# pr checks
fresh
echo '{"head_pipeline":{"id":77}}' >"$F/out.mr_view"
jobs='['
i=900
for s in success:false failed:true failed:false canceled:false skipped:false manual:true manual:false created:false \
  pending:false running:false waiting_for_resource:false preparing:false scheduled:false; do
  i=$((i + 1))
  jobs="$jobs{\"id\":$i,\"name\":\"j$i\",\"status\":\"${s%%:*}\",\"allow_failure\":${s#*:},\"web_url\":\"https://gitlab.com/acme/widget/-/jobs/$i\"},"
done
echo "${jobs%,}]" >"$F/out.api_projects_acme_2Fwidget_pipelines_77_jobs_per_page_100"
run pr checks 5
check "pr checks: glab calls" "$(q mr view 5 "${R[@]}" -F json)
$(q api --hostname gitlab.com --paginate "$P/pipelines/77/jobs?per_page=100")
$(q api --hostname gitlab.com --paginate "$P/pipelines/77/bridges?per_page=100")" "$(log)"
check "pr checks: bucket per job status" "pass pass fail cancel skipping skipping pending pending pending pending pending pending pending" \
  "$(jq -r 'map(.bucket) | join(" ")' <<<"$out")"
check "pr checks: allowedFailure on failed + allow_failure, blocking on a blocking manual job" '[2] [7]' \
  "$(jq -c '[to_entries[] | select(.value.allowedFailure) | .key + 1]' <<<"$out") $(jq -c '[to_entries[] | select(.value.blocking) | .key + 1]' <<<"$out")"
check "pr checks: first check" '{"name":"j901","bucket":"pass","link":"https://gitlab.com/acme/widget/-/jobs/901","id":"901"}' "$(jq -c '.[0]' <<<"$out")"
fresh
echo '{"head_pipeline":{"id":77}}' >"$F/out.mr_view"
printf '%s\n' '[{"id":1,"name":"a","status":"success","allow_failure":false,"web_url":"u"}]' \
  '[{"id":2,"name":"b","status":"running","allow_failure":false,"web_url":"u"}]' >"$F/out.api_projects_acme_2Fwidget_pipelines_77_jobs_per_page_100"
run pr checks 5
check "pr checks: pages merged" "0 2" "$rc $(jq length <<<"$out")"
fresh; echo '{"head_pipeline":null}' >"$F/out.mr_view"; run pr checks 5
check "pr checks: no head pipeline is [], no api call" "0 [] 1" "$rc $out $(calls)"
J=api_projects_acme_2Fwidget_pipelines_77_jobs_per_page_100
fresh; echo '{"head_pipeline":{"id":77,"status":"manual"}}' >"$F/out.mr_view"
echo '[{"id":1,"name":"gate","status":"manual","allow_failure":false,"web_url":"u"},{"id":2,"name":"deploy","status":"created","allow_failure":false,"web_url":"u"}]' >"$F/out.$J"
run pr checks 5
check "pr checks: a pipeline held by a manual job marks its created jobs blocking" '[true,true]' "$(jq -c 'map(.blocking)' <<<"$out")"
check "pr checks: the held jobs say so (held), the manual one does not" '[null,true]' "$(jq -c 'map(.held)' <<<"$out")"
fresh; echo '{"head_pipeline":{"id":77,"status":"running"}}' >"$F/out.mr_view"
echo '[{"id":2,"name":"deploy","status":"created","allow_failure":false,"web_url":"u"}]' >"$F/out.$J"
run pr checks 5
check "pr checks: a created job in a running pipeline is not blocking" '[null]' "$(jq -c 'map(.blocking)' <<<"$out")"
fresh; echo '{"head_pipeline":{"id":77}}' >"$F/out.mr_view"
echo '[{"id":1,"name":"build","status":"success","allow_failure":false,"web_url":"u"}]' >"$F/out.$J"
echo '[{"id":950,"name":"child","status":"failed","allow_failure":false,"web_url":"b"}]' >"$F/out.api_projects_acme_2Fwidget_pipelines_77_bridges_per_page_100"
run pr checks 5
check "pr checks: trigger jobs (bridges) count" '[["build","pass"],["child","fail"]]' "$(jq -c 'map([.name, .bucket])' <<<"$out")"
jq -n -c '[range(100) | {id: ., name: ("b" * 2000), status: "success", allow_failure: false, web_url: "b"}]' \
  >"$F/out.api_projects_acme_2Fwidget_pipelines_77_bridges_per_page_100"
run pr checks 5
check "pr checks: a bridges page of real size (over one argument's 128 KB)" "0 101" "$rc $(jq length <<<"$out")"
check "pr checks: the bridges call" "$(q api --hostname gitlab.com --paginate "$P/pipelines/77/bridges?per_page=100")" "$(log | sed -n 3p)"
fresh; echo '{"sha":"h2abcdef99","head_pipeline":{"id":77,"sha":"h1","ref":"feat/x","web_url":"pu"}}' >"$F/out.mr_view"
run pr checks 5
check "pr checks: a head pipeline of an older sha is one pending check, no jobs read" \
  '0 [{"name":"pipeline for h2abcde","bucket":"pending","link":"pu","id":null}] 1' "$rc $out $(calls)"
fresh; echo '{"sha":"h2abcdef99","rebase_in_progress":true,"head_pipeline":{"id":77,"sha":"h2abcdef99","ref":"feat/x","web_url":"pu"}}' >"$F/out.mr_view"
run pr checks 5
check "pr checks: a rebase in progress is one pending check" '[["pipeline for h2abcde","pending"]]' "$(jq -c 'map([.name, .bucket])' <<<"$out")"
fresh; echo '{"sha":"h2abcdef99","rebase_in_progress":true,"head_pipeline":null}' >"$F/out.mr_view"
run pr checks 5
check "pr checks: a rebase in progress without a pipeline is one pending check" '["pending"]' "$(jq -c 'map(.bucket)' <<<"$out")"
# A merged-results pipeline runs on a merge commit: current only when that commit's parents hold the MR's head sha.
fresh; echo '{"iid":5,"sha":"h2","head_pipeline":{"id":77,"sha":"m9","ref":"refs/merge-requests/5/merge"}}' >"$F/out.mr_view"
echo '[{"id":1,"name":"build","status":"success","allow_failure":false,"web_url":"u"}]' >"$F/out.$J"
echo '{"id":"m9","parent_ids":["base1","h2"]}' >"$F/out.api_projects_acme_2Fwidget_repository_commits_m9"
run pr checks 5
check "pr checks: a merged-results pipeline of the current head sha is read as is" '["build"]' "$(jq -c 'map(.name)' <<<"$out")"
check "pr checks: the merge commit's parents are read once" \
  "$(q api --hostname gitlab.com "$P/repository/commits/m9")" "$(log | grep -F repository/commits)"
fresh; echo '{"iid":5,"sha":"h2abcdef","head_pipeline":{"id":77,"sha":"m9","ref":"refs/merge-requests/5/merge","web_url":"pu"}}' >"$F/out.mr_view"
echo '[{"id":1,"name":"build","status":"success","allow_failure":false,"web_url":"u"}]' >"$F/out.$J"
echo '{"id":"m9","parent_ids":["base1","h1old"]}' >"$F/out.api_projects_acme_2Fwidget_repository_commits_m9"
run pr checks 5
check "pr checks: a merged-results pipeline of an older head sha is one pending check, no jobs read" \
  '0 [{"name":"pipeline for h2abcde","bucket":"pending","link":"pu","id":null}] 0' "$rc $out $(log | grep -c '/jobs')"
fresh; echo '{"head_pipeline":{"id":77,"project_id":5}}' >"$F/out.mr_view"
echo '[{"id":1,"name":"build","status":"success","allow_failure":false,"web_url":"u"}]' >"$F/out.api_projects_5_pipelines_77_jobs_per_page_100"
run pr checks 5
check "pr checks: a fork MR's pipeline is read from its project" "0 [\"build\"] $(q api --hostname gitlab.com --paginate 'projects/5/pipelines/77/jobs?per_page=100')" \
  "$rc $(jq -c 'map(.name)' <<<"$out") $(log | sed -n 2p)"

# pr create
fresh
echo 'feat: z' >"$F/t"; echo line1 >"$F/b"; echo '{"squash_option":"default_on"}' >"$F/out.api_projects_acme_2Fwidget"
printf 'Creating merge request for feat/x into develop in acme/widget\n\nhttps://gitlab.com/acme/widget/-/merge_requests/41\n' >"$F/out.mr_create"
run pr create --base develop --head feat/x --title-file t --body-file b
check "pr create: glab calls, body on stdin" "$(q api --hostname gitlab.com "$P")
$(q mr create "${R[@]}" -H gitlab.com/acme/widget --source-branch feat/x --target-branch develop --title 'feat: z' --description-file - --yes --push=false --remove-source-branch=false --squash-before-merge=true)" "$(log)"
check "pr create: the body reached glab on stdin" line1 "$(cat "$F/stdin.mr_create")"
check "pr create: no body path in glab's argv" 0 "$(grep -c "$F/b\| b " <<<"$(log)")"
check "pr create: number from the printed URL" '{"number":41,"url":"https://gitlab.com/acme/widget/-/merge_requests/41"}' "$out"
for c in default_off: never: always:--squash-before-merge=true; do
  fresh
  echo 'feat: z' >"$F/t"; echo line1 >"$F/b"; echo "{\"squash_option\":\"${c%%:*}\"}" >"$F/out.api_projects_acme_2Fwidget"
  echo 'https://gitlab.com/acme/widget/-/merge_requests/41' >"$F/out.mr_create"
  run pr create --base develop --head feat/x --title-file t --body-file b
  check "pr create: squash_option ${c%%:*}" "${c#*:}" "$(log | sed -n 2p | grep -o -- '--squash-before-merge=[a-z]*')"
done
fresh
echo 'feat: z' >"$F/t"; echo line1 >"$F/b"; echo '{"squash_option":"default_on"}' >"$F/out.api_projects_acme_2Fwidget"
echo 'https://gitlab.com/acme/widget/-/merge_requests/41' >"$F/out.mr_create"
run pr create --base develop --head feat/x --title-file t --body-file b --no-squash
check "pr create --no-squash on default_on" "0 --squash-before-merge=false" "$rc $(log | sed -n 2p | grep -o -- '--squash-before-merge=[a-z]*')"
fresh
echo 'feat: z' >"$F/t"; printf 'body\n\nCo-authored-by: a <a@b>\n' >"$F/b"
run pr create --base develop --head feat/x --title-file t --body-file b
check "attribution in the pr create body: exit 2, glab not called" "2 0" "$rc $(calls)"
fresh
echo 'Generated with x' >"$F/t"
run pr edit 3 --title-file t
check "attribution in the pr edit title: exit 2, glab not called" "2 0" "$rc $(calls)"

# pr list, edit, me
fresh
echo '[{"iid":5,"title":"x","web_url":"u","state":"merged","source_branch":"feat/x","sha":"abc","id":99}]' >"$F/out.mr_list"
run pr list --state merged --head feat/x
check "pr list: glab args" "$(q mr list "${R[@]}" -F json --source-branch feat/x --merged)" "$(log)"
check "pr list: normalised" '[{"number":5,"title":"x","url":"u","state":"MERGED","head":"feat/x","headSha":"abc"}]' "$out"
fresh; echo '[]' >"$F/out.mr_list"; run pr list --state all --base d --limit 3
check "pr list --state all --base --limit" "$(q mr list "${R[@]}" -F json --target-branch d --all -P 3)" "$(log)"
fresh; # pages the size of real ones (over the 128 KB a single argument may hold)
jq -n -c '[range(100) | {iid: ., title: ("t" * 2000), web_url: "u", state: "opened", source_branch: "b", sha: "s"}]' >"$F/out.mr_list"
run pr list --limit 150
check "pr list --limit over 100: pages of 100, cut to the limit" \
  "0 150 $(q mr list "${R[@]}" -F json -P 100 -p 1)
$(q mr list "${R[@]}" -F json -P 100 -p 2)" "$rc $(jq length <<<"$out") $(log)"
fresh; echo '[{"iid":1,"state":"opened"}]' >"$F/out.mr_list"; run pr list --state all --limit 300
check "pr list --limit 300: a short page ends the paging" "0 1 1" "$rc $(jq length <<<"$out") $(calls)"
fresh; run pr view 'https://gitlab.com/ACME/Widget/-/merge_requests/12'
check "ref: the MR URL's project path matches whatever its case" "$(q mr view 12)" "$(log | cut -d' ' -f1-3) "
fresh; echo '[]' >"$F/out.mr_list"; run pr list --state closed
check "pr list --state closed" "$(q mr list "${R[@]}" -F json --closed)" "$(log)"
fresh; run pr edit 3 --base d
check "pr edit --base: glab args" "0 $(q mr update 3 "${R[@]}" --target-branch d)" "$rc $(log)"
fresh; echo 'feat: t' >"$F/t"; run pr edit 3 --title-file t
check "pr edit --title-file: glab args" "0 $(q mr update 3 "${R[@]}" --title 'feat: t')" "$rc $(log)"
fresh; echo '{"username":"ivan","id":1}' >"$F/out.api_user"; run me
check "me: username" "$(q api --hostname gitlab.com user)ivan" "$(log)$out"

# run rerun, log, list
fresh; run run rerun 901
check "run rerun: one job" "0 $(q ci retry 901 "${R[@]}")" "$rc $(log)"
fresh; echo '{"pipeline":{"id":77}}' >"$F/out.api_projects_acme_2Fwidget_jobs_901"; run run rerun 901 --failed
check "run rerun --failed: retries the job's pipeline" "0 $(q api --hostname gitlab.com "$P/jobs/901")
$(q api --hostname gitlab.com -X POST "$P/pipelines/77/retry")" "$rc $(log)"
fresh; seq 1 200 >"$F/out.api_projects_acme_2Fwidget_jobs_901_trace"; run run log 901
check "run log: last 150 lines of the job trace" "$(q api --hostname gitlab.com "$P/jobs/901/trace")150 51 200" \
  "$(log)$(wc -l <<<"$out" | tr -d ' ') $(head -n1 <<<"$out") $(tail -n1 <<<"$out")"
fresh
echo '[{"id":7,"status":"failed","web_url":"u","ref":"develop"},{"id":8,"status":"running","name":"","web_url":"u"},{"id":9,"status":"canceled","name":"nightly","web_url":"u"},{"id":10,"status":"success","name":null,"web_url":"u"}]' >"$F/out.ci_list"
run run list --branch develop --limit 3
check "run list: glab args" "$(q ci list "${R[@]}" --ref develop -P 3 -F json)" "$(log)"
check "run list: normalised" '[{"id":"7","name":"pipeline","status":"completed","conclusion":"failure","url":"u"},{"id":"8","name":"pipeline","status":"in_progress","conclusion":null,"url":"u"},{"id":"9","name":"nightly","status":"completed","conclusion":"cancelled","url":"u"},{"id":"10","name":"pipeline","status":"completed","conclusion":"success","url":"u"}]' "$out"

# comments, diff, checkout, project
fresh
printf '%s\n' '[{"body":"nit","position":{"new_path":"a.sh","new_line":3}},{"body":"general","position":null}]' '[{"body":"x"}]' \
  >"$F/out.api_projects_acme_2Fwidget_merge_requests_9_notes_per_page_100"
run pr comments 9
check "pr comments: glab args" "$(q api --hostname gitlab.com --paginate "$P/merge_requests/9/notes?per_page=100")" "$(log)"
check "pr comments: notes with a position" '[{"path":"a.sh","line":3,"body":"nit"}]' "$out"
fresh; echo '[{"new_path":"a.sh","old_path":"a.sh"}]' >"$F/out.api_projects_acme_2Fwidget_merge_requests_3_diffs_per_page_100"
run pr diff 3 --name-only
check "pr diff --name-only" "$(q api --hostname gitlab.com --paginate "$P/merge_requests/3/diffs?per_page=100")a.sh" "$(log)$out"
fresh; echo 'diff --git a/a b/a' >"$F/out.mr_diff"; run pr diff 3
check "pr diff: raw" "$(q mr diff 3 "${R[@]}" --raw)diff --git a/a b/a" "$(log)$out"
# pr checkout fetches with git, not glab (a snap glab cannot read ~/.ssh): an ssh stub serves $FAKE/bare.git.
printf '#!/bin/sh\nfor a; do c=$a; done\nexec sh -c "$(printf %%s "$c" | sed "s#'"'"'[^'"'"']*'"'"'#$FAKE/bare.git#")"\n' >"$tmp/fakessh"
chmod +x "$tmp/fakessh"
export GIT_SSH_COMMAND="$tmp/fakessh"
bare() { # bare: $F/bare.git with main and feat/x (one commit past main); $F gets main
  export FAKE=$F
  git init -q --bare -b main "$F/bare.git"
  git -C "$F" checkout -q -b main; git -C "$F" commit -q --allow-empty -m base
  git -C "$F" push -q origin main; git -C "$F" checkout -q -b feat/x; git -C "$F" commit -q --allow-empty -m feat
  git -C "$F" push -q origin feat/x; git -C "$F" checkout -q main; git -C "$F" branch -q -D feat/x
}
fresh; bare; echo '{"source_branch":"feat/x","source_project_id":1,"target_project_id":1}' >"$F/out.mr_view"
run pr checkout 3
check "pr checkout: the MR branch from origin, tracking it, no glab checkout" \
  "0 feat/x $(git -C "$F/bare.git" rev-parse feat/x) origin/feat/x $(q mr view 3 "${R[@]}" -F json)" \
  "$rc $(git -C "$F" branch --show-current) $(git -C "$F" rev-parse HEAD) $(git -C "$F" rev-parse --abbrev-ref '@{u}') $(log)"
check "pr checkout: says where it switched" "Switched to branch 'feat/x'" "$err"
git -C "$F" checkout -q main; git -C "$F" reset -q --hard HEAD; git -C "$F" branch -q -f feat/x main
run pr checkout 3
check "pr checkout: an existing local branch fast-forwards" "0 feat/x $(git -C "$F/bare.git" rev-parse feat/x)" \
  "$rc $(git -C "$F" branch --show-current) $(git -C "$F" rev-parse HEAD)"
fresh; bare; echo '{"source_branch":"feat/x","source_project_id":2,"target_project_id":1}' >"$F/out.mr_view"
git -C "$F/bare.git" update-ref refs/merge-requests/3/head "$(git -C "$F/bare.git" rev-parse feat/x)"
run pr checkout 3
check "pr checkout of a fork MR: its merge-requests head ref, on its own local name" "0 mr-3 $(git -C "$F/bare.git" rev-parse feat/x)" \
  "$rc $(git -C "$F" branch --show-current) $(git -C "$F" rev-parse HEAD)"
fresh; bare; echo '{"source_branch":"main","source_project_id":2,"target_project_id":1}' >"$F/out.mr_view"
git -C "$F/bare.git" update-ref refs/merge-requests/3/head "$(git -C "$F/bare.git" rev-parse feat/x)"
before=$(git -C "$F" rev-parse main); run pr checkout 3
check "pr checkout of a fork MR from its main: the local main does not move" "0 mr-3 $before" \
  "$rc $(git -C "$F" branch --show-current) $(git -C "$F" rev-parse main)"
fresh
echo '{"path_with_namespace":"acme/widget","merge_method":"ff","squash_option":"always","merge_commit_template":null,"squash_commit_template":"%{title}","id":3}' >"$F/out.api_projects_acme_2Fwidget"
run project
check "project: glab args, mapped settings" "$(q api --hostname gitlab.com "$P"){\"path\":\"acme/widget\",\"mergeMethod\":\"ff\",\"squashOption\":\"always\",\"mergeTemplate\":null,\"squashTemplate\":\"%{title}\"}" "$(log)$out"
fresh git@gitlab.com:grp/sub/proj.git; run project
check "project: nested groups are encoded" "$(q api --hostname gitlab.com projects/grp%2Fsub%2Fproj)" "$(log)"
fresh; echo '404 Not Found' >"$F/err.api_projects_acme_2Fwidget"; echo 1 >"$F/rc.api_projects_acme_2Fwidget"; run project
check "project: a failing glab call is exit 1 with its first line" "1 ak-forge: 404 Not Found" "$rc $err"
fresh; echo '500 Internal Server Error' >"$F/err.api_projects_acme_2Fwidget_merge_requests_9_notes_per_page_100"
echo 1 >"$F/rc.api_projects_acme_2Fwidget_merge_requests_9_notes_per_page_100"; run pr comments 9
check "a failing paginated call is exit 1 with its first line, no output" "1 ak-forge: 500 Internal Server Error " "$rc $err $out"
# pr merge: the project's merge method and squash option, the MR's squash flag, the commit scan; pr rebase
C=api_projects_acme_2Fwidget_merge_requests_12_commits_per_page_100
mr() { # mr <merge_method> <squash_option> <MR squash> [title]: a case with that project and MR
  fresh
  jq -n -c --arg t "${4:-fix: x}" --argjson s "$3" \
    '{iid: 12, title: $t, source_branch: "feat/x", target_branch: "develop", sha: "a1b2c3d", squash: $s}' >"$F/out.mr_view"
  echo "{\"merge_method\":\"$1\",\"squash_option\":\"$2\"}" >"$F/out.api_projects_acme_2Fwidget"
  printf '%s\n' '[{"short_id":"aaa1111","message":"feat: a\n\nRoot cause: z\n"}]' >"$F/out.$C"
  echo 'Root cause: y' >"$F/b"
}
merged() { log | grep '^mr merge'; }
scanned() { log | grep -c 'merge_requests/12/commits'; }
M=$'Merge branch \'feat/x\' into \'develop\'\n\nfix: x\n\nRoot cause: y\n\nSee merge request acme/widget!12'
S=$'fix: x (!12)\n\nRoot cause: y'
G=(mr merge 12 "${R[@]}" --auto-merge=false --yes --sha a1b2c3d)
mr merge default_off false; run pr merge 12 --sha a1b2c3d --body-file b
check "merge x default_off, MR squash false: merge commit message" "0 $(q "${G[@]}" --message "$M")" "$rc $(merged)"
check "merge x default_off: commits scanned before the merge" "4 5" "$(log | grep -n 'merge_requests/12/commits' | cut -d: -f1) $(log | grep -n '^mr merge' | cut -d: -f1)"
mr merge default_off true; run pr merge 12 --sha a1b2c3d --body-file b
check "merge x default_off, MR squash true: squash and merge messages, no scan" "0 $(q "${G[@]}" --squash --squash-message "$S" --message "$M") 0" "$rc $(merged) $(scanned)"
mr merge default_on false; run pr merge 12 --sha a1b2c3d --body-file b
check "merge x default_on, MR squash false (unticked): merge commit, commits scanned" "0 $(q "${G[@]}" --message "$M") 1" "$rc $(merged) $(scanned)"
mr merge default_on true; run pr merge 12 --sha a1b2c3d --body-file b
check "merge x default_on, MR squash true: squash, no scan" "0 $(q "${G[@]}" --squash --squash-message "$S" --message "$M") 0" "$rc $(merged) $(scanned)"
mr merge never true; run pr merge 12 --sha a1b2c3d --body-file b
check "merge x never, MR squash true: no squash, commits scanned" "0 $(q "${G[@]}" --message "$M") 1" "$rc $(merged) $(scanned)"
mr ff always false; run pr merge 12 --sha a1b2c3d --body-file b
check "ff x always: squash message only" "0 $(q "${G[@]}" --squash --squash-message "$S") 0" "$rc $(merged) $(scanned)"
mr ff default_off false; run pr merge 12 --sha a1b2c3d --body-file b
check "ff x default_off: neither message, commits scanned" "0 $(q "${G[@]}") 1" "$rc $(merged) $(scanned)"
mr rebase_merge never false; run pr merge 12 --sha a1b2c3d --body-file b
check "rebase_merge x never: merge message only, commits scanned" "0 $(q "${G[@]}" --message "$M") 1" "$rc $(merged) $(scanned)"
mr ff always false; echo 'feat: y' >"$F/s"; run pr merge 12 --sha a1b2c3d --body-file b --subject-file s
check "--subject-file on a squash: the squash message's first line" "0 $(q "${G[@]}" --squash --squash-message $'feat: y\n\nRoot cause: y')" "$rc $(merged)"
mr merge default_off false; bare; git -C "$F" push -q origin :feat/x; echo 'Removed branch' >"$F/err.mr_merge"; run pr merge 12 --sha a1b2c3d --body-file b --delete-branch
check "--delete-branch: -d last, glab's stderr forwarded, the gone branch reported" "0 $(q "${G[@]}" --message "$M" -d) Removed branch|deleted remote branch feat/x" "$rc $(merged) $(tr '\n' '|' <<<"$err" | sed 's/|$//')"
mr merge default_off false; bare; run pr merge 12 --sha a1b2c3d --body-file b --delete-branch
check "--delete-branch: a branch still on origin after 5 checks is reported kept, exit 0" \
  "0 kept remote branch feat/x: still on origin after the merge 4" "$rc $err $(wc -l <"$F/sleep.log" | tr -d ' ')"
mr merge default_off false; bare; touch "$F/drop"; run pr merge 12 --sha a1b2c3d --body-file b --delete-branch
check "--delete-branch: a branch removed before the 2nd check is reported deleted after one 2 s wait" "0 deleted remote branch feat/x 2" "$rc $err $(cat "$F/sleep.log")"
mr merge default_off false; run pr merge 12 --sha a1b2c3d --body-file b --delete-branch
check "--delete-branch: a failed remote check keeps exit 0" "0 1" "$rc $(grep -c '^kept remote branch feat/x: git ls-remote failed' <<<"$err")"
for l in 'Co-authored-by: a <a@b>' 'Generated with x'; do
  mr merge never false
  jq -n -c --arg l "$l" '[{short_id: "bbb2222", message: "x\n"}]' >"$F/out.$C"
  jq -n -c --arg l "$l" '[{short_id: "abc1234", message: ("x\n\n" + $l + "\n")}]' >>"$F/out.$C"
  run pr merge 12 --sha a1b2c3d --body-file b
  check "commit scan: '$l' in a commit on page 2 refuses, no mr merge" \
    "2 ak-forge: refused, commit abc1234 has an attribution line: $l; rewrite that commit (this project merges without squash, so every commit lands) 0" \
    "$rc $err $(merged | wc -l | tr -d ' ')"
done
mkdir -p "$tmp/oldb64" && printf '#!/bin/sh\necho "base64: invalid option -- d" >&2; exit 64\n' >"$tmp/oldb64/base64" && chmod +x "$tmp/oldb64/base64"
mr merge never false; jq -n -c '[{short_id: "abc1234", message: "x\n\nCo-authored-by: a <a@b>\n"}]' >"$F/out.$C"
PATH="$tmp/oldb64:$PATH" run pr merge 12 --sha a1b2c3d --body-file b
check "commit scan without base64 -d (older macOS has only -D): still refuses, no mr merge" "2 0" "$rc $(merged | wc -l | tr -d ' ')"
mr merge never false; printf '%s\n' '[{"short_id":"ccc3333","message":"x\n\nRegenerated with care\n"}]' >"$F/out.$C"; run pr merge 12 --sha a1b2c3d --body-file b
check "commit scan: 'Regenerated with care' merges" "0 1" "$rc $(merged | wc -l | tr -d ' ')"
mr merge never false; echo '500 boom' >"$F/err.$C"; echo 1 >"$F/rc.$C"; run pr merge 12 --sha a1b2c3d --body-file b
check "commit scan: a failing commits call is exit 1, no mr merge" "1 ak-forge: 500 boom 0" "$rc $err $(merged | wc -l | tr -d ' ')"
mr merge default_on false 'Generated with x'; run pr merge 12 --sha a1b2c3d --body-file b
check "attribution in the MR title: exit 2, no mr merge" "2 0" "$rc $(merged | wc -l | tr -d ' ')"
mr merge default_on false; echo '404 Not Found' >"$F/err.api_projects_acme_2Fwidget"; echo 1 >"$F/rc.api_projects_acme_2Fwidget"
run pr merge 12 --sha a1b2c3d --body-file b
check "project read fails: exit 1 with its line, no mr merge" "1 ak-forge: 404 Not Found 0" "$rc $err $(merged | wc -l | tr -d ' ')"
mr merge default_on false; echo 'Merge request is not mergeable' >"$F/err.mr_merge"; echo 1 >"$F/rc.mr_merge"; run pr merge 12 --sha a1b2c3d --body-file b
check "mr merge fails: exit 1 with glab's line" "1 ak-forge: Merge request is not mergeable" "$rc $err"
mr merge default_off false; jq '.source_branch = "develop"' "$F/out.mr_view" >"$F/v" && mv "$F/v" "$F/out.mr_view"
mkdir -p "$F/.agent-kit"; echo '{"protectedBranches":["develop"]}' >"$F/.agent-kit/config.json"
run pr merge 12 --sha a1b2c3d --body-file b --delete-branch
check "--delete-branch on a protected source branch: exit 2, no mr merge" \
  "2 ak-forge: refused, --delete-branch on protected branch develop; merge without it 0" "$rc $err $(merged | wc -l | tr -d ' ')"
mr merge default_off false; jq '.force_remove_source_branch = true' "$F/out.mr_view" >"$F/v" && mv "$F/v" "$F/out.mr_view"
run pr merge 12 --sha a1b2c3d --body-file b
check "merge without --delete-branch: an MR set to remove its branch is switched off first, no -d" \
  "0 $(q api --hostname gitlab.com -X PUT -f remove_source_branch=false "$P/merge_requests/12") $(q "${G[@]}" --message "$M")" \
  "$rc $(log | grep -- '-X PUT') $(merged)"
check "merge without --delete-branch: the switch-off precedes the merge" "1" \
  "$(log | grep -n -e '-X PUT' -e '^mr merge' | head -1 | grep -c PUT)"
mr merge default_off false; jq '.should_remove_source_branch = true' "$F/out.mr_view" >"$F/v" && mv "$F/v" "$F/out.mr_view"
run pr merge 12 --sha a1b2c3d --body-file b --delete-branch
check "merge --delete-branch: no switch-off, -d" "0 0 $(q "${G[@]}" --message "$M" -d)" "$rc $(log | grep -c -- '-X PUT') $(merged)"
mr merge default_off false; run pr merge 12 --sha a1b2c3d --body-file b
check "merge, MR not set to remove its branch: no switch-off" "0 0" "$rc $(log | grep -c -- '-X PUT')"
mr weird default_off false; run pr merge 12 --sha a1b2c3d --body-file b
check "an unknown merge method refuses, no mr merge" \
  '1 ak-forge: project merge method "weird" is unknown; not merging (GitLab would write its default message) 0' \
  "$rc $err $(merged | wc -l | tr -d ' ')"
mr merge default_off false; echo '{"merge_method":"merge","squash_option":"default_off","path_with_namespace":"grp/renamed"}' >"$F/out.api_projects_acme_2Fwidget"
run pr merge 12 --sha a1b2c3d --body-file b
check "merge message names the project by its GitLab path" "1" "$(merged | grep -c 'See merge request grp/renamed!12')"
mr merge default_off false; run pr merge 12 --sha a0b0c0d --body-file b
check "--sha other than the MR's head: exit 6, no mr merge" \
  "6 ak-forge: head moved: PR 12 is at a1b2c3d, not a0b0c0d; wait for its checks again 0" "$rc $err $(merged | wc -l | tr -d ' ')"
fresh; run pr rebase '!12'
check "pr rebase: glab args, no output" "0 $(q mr rebase 12 "${R[@]}")" "$rc $(log)$out"
fresh; echo conflict >"$F/err.mr_rebase"; echo 1 >"$F/rc.mr_rebase"; run pr rebase 12
check "pr rebase fails: exit 1 with glab's line" "1 ak-forge: conflict" "$rc $err"
# glab 1.133 prints errors in a box: a blank line, "ERROR", a blank line, then the message (indented, padded).
fresh; printf '          \n   ERROR  \n          \n  failed to get merge request 999: 404 Not Found.          \n\n' >"$F/err.mr_view"
echo 1 >"$F/rc.mr_view"; run pr view 999
check "glab's boxed error: the message line" "1 ak-forge: failed to get merge request 999: 404 Not Found." "$rc $err"
fresh; echo t >"$F/t"; echo b >"$F/b"; echo '{}' >"$F/out.api_projects_acme_2Fwidget"
printf 'Failed to create merge request. Created recovery file: /x/mr.json\nRun the command again.\n   ERROR  \n\n  none of the git remotes point to a known GitLab host.\n' >"$F/err.mr_create"
echo 1 >"$F/rc.mr_create"; run pr create --base d --head h --title-file t --body-file b
check "glab's boxed error after a notice: the box's message" "1 ak-forge: none of the git remotes point to a known GitLab host." "$rc $err"
check "gh never called" 0 "$(cat "$tmp"/case*/gh.log 2>/dev/null | wc -l | tr -d ' ')"

if [ "$fail" = 0 ]; then echo "forge-gitlab: all passed"; else echo "forge-gitlab: FAILED"; exit 1; fi
