#!/usr/bin/env bash
# Proves ak-state (ak-discipline): path and save resolve to the primary checkout from any worktree, a re-save
# keeps every section, a branch without a PR or without gh saves "PR: none", bad names exit 2, check names
# unfilled sections, diff lists what changed since the save, and status rows carry uncommitted, unpushed, merged,
# PR (with its #n or !n ref), fresh, state, protected (main by default), primary and current per row, a named save on its branch's row, with the
# counts, and read config.local.json over config.json.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$KIT/plugins/ak-discipline/bin/ak-state"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-work-state.XXXXXX")" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
  GIT_COMMITTER_EMAIL=t@t
fail=0
check() { # check <label> <jq filter that must be true> (on $out)
  if jq -e "$2" <<<"$out" >/dev/null 2>&1; then echo "PASS $1"
  else fail=1; printf 'FAIL %s: %s is not true of:\n%s\n' "$1" "$2" "$out"; fi
}
same() { # same <label> <want> (against $out)
  if [ "$out" = "$2" ]; then echo "PASS $1"
  else fail=1; printf 'FAIL %s: wanted %s, got:\n%s\n' "$1" "$2" "$out"; fi
}

# origin (bare) <- primary on develop; feat/a in a worktree (1 unpushed commit, 1 uncommitted file);
# feat/done merged into develop and pushed; feat/local never pushed, no worktree.
git init -q --bare -b develop "$tmp/origin.git"
P="$tmp/proj"
git init -q -b develop "$P"
git -C "$P" remote add origin "$tmp/origin.git"
mkdir -p "$P/.agent-kit"
echo '{"protectedBranches": ["develop"]}' >"$P/.agent-kit/config.json"
git -C "$P" commit -q --allow-empty -m base
git -C "$P" push -q -u origin develop
git -C "$P" checkout -q -b feat/done
git -C "$P" commit -q --allow-empty -m "done"
git -C "$P" push -q -u origin feat/done
git -C "$P" checkout -q develop
git -C "$P" merge -q --ff-only feat/done
git -C "$P" push -q origin develop
git -C "$P" checkout -q -b feat/local
git -C "$P" commit -q --allow-empty -m "local only"
git -C "$P" checkout -q develop
git -C "$P" worktree add -q -b feat/a "$tmp/wt-a" origin/develop
git -C "$tmp/wt-a" push -q -u origin feat/a
git -C "$tmp/wt-a" commit -q --allow-empty -m "a unpushed"
echo x >"$tmp/wt-a/new.txt"

# gh stub: feat/a has PR #7 open and an older closed #3; feat/done has #5 merged; any other --head has none.
# A --jq filter runs on the canned JSON, as gh does.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ "${1:-} ${2:-}" = "pr list" ] || exit 1
head="" f=.
while [ $# -gt 0 ]; do case "$1" in --head) head=$2; shift ;; --jq) f=$2; shift ;; esac; shift; done
if [ -z "$head" ]; then echo '[{"number":3,"state":"CLOSED","headRefName":"feat/a"},{"number":7,"state":"OPEN","headRefName":"feat/a"},{"number":5,"state":"MERGED","headRefName":"feat/done"}]'
elif [ "$head" = feat/a ]; then echo '[{"number":7,"state":"OPEN"}]'
else echo '[]'; fi | jq -r "$f"
EOF
chmod +x "$tmp/bin/gh"
export PATH="$KIT/plugins/ak-git/bin:$tmp/bin:$PATH" # ak-state reaches gh through ak-forge (ak-git)

out="$(cd "$tmp/wt-a" && "$BIN" path)"
same "path: branch name, slash to dash, in the primary checkout" "$P/.agent-kit/state/feat-a.md"
out="$(cd "$tmp/wt-a" && "$BIN" path other/x)"
same "path: named work" "$P/.agent-kit/state/other-x.md"
out="$(cd "$tmp/wt-a" && "$BIN" path ../x 2>&1)"; rc=$?
if [ "$rc" = 2 ] && grep -q "bad name" <<<"$out"; then echo "PASS path: '..' refused"
else fail=1; echo "FAIL path: '..' accepted ($rc): $out"; fi

out="$(cd "$tmp/wt-a" && "$BIN" save)"
same "save: creates the file, lists uncommitted files" "created $P/.agent-kit/state/feat-a.md
uncommitted: ?? new.txt"
f="$P/.agent-kit/state/feat-a.md"
if grep -qx -- "- Branch: feat/a" "$f" && grep -qx -- "- Worktree: $tmp/wt-a" "$f" && grep -qx -- "- PR: #7 OPEN" "$f" \
  && grep -q "^- Commit: [0-9a-f]* a unpushed$" "$f" && grep -qx "## Failed — do not retry" "$f"; then
  echo "PASS save: header facts and sections"
else fail=1; echo "FAIL save: header:"; cat "$f"; fi
sed -i.bak 's/^_One or two lines: the task.*/Wiring the hook; fixtures half done./; s/^- Commit: .*/- Commit: old/' "$f" && rm -f "$f.bak"
git -C "$tmp/wt-a" commit -q --allow-empty -m 'second \ commit'
out="$(cd "$tmp/wt-a" && "$BIN" save | head -n1)"
same "save again: updates in place" "updated $f"
if grep -q "^Wiring the hook" "$f" && grep -qx -- '- Commit: [0-9a-f]* second \\ commit' "$f" \
  && [ "$(grep -c '^- Commit: ' "$f")" = 1 ]; then echo "PASS save again: sections kept, header refreshed"
else fail=1; echo "FAIL save again:"; cat "$f"; fi

out="$(cd "$P" && "$BIN" status)"
check "status: development branch from config" '.development == "develop" and .base == "origin/develop" and .prs_known'
check "status: state file row" '.states == [{name: "feat-a", file: "'"$f"'", branch: "feat/a", saved: .states[0].saved,
  stopped: "Wiring the hook; fixtures half done."}]'
check "status: feat/a worktree row" '.worktrees[] | select(.branch == "feat/a") | .uncommitted == 1 and .unpushed == 2
  and .merged == false and .pr == {number: 7, state: "OPEN", ref: "#7"} and .state == "feat-a" and .missing == false'
check "status: primary row" '.worktrees[0] | .path == "'"$P"'" and .branch == "develop" and .unpushed == 0 and .pr == null'
check "status: merged branch row" '.branches[] | select(.branch == "feat/done") | .merged and .unpushed == 0
  and .pr == {number: 5, state: "MERGED", ref: "#5"} and .state == null'
check "status: never-pushed branch row" '.branches[] | select(.branch == "feat/local") | .unpushed == "no upstream"
  and .merged == false and .pr == null'
check "status: worktree branches not repeated" '[.branches[].branch] | index("feat/a") == null and index("develop") == null'
check "status: protected, primary and current flags" '(.worktrees[0] | .protected and .primary and .current)
  and (.worktrees[] | select(.branch == "feat/a") | .protected == false and .primary == false and .current == false)
  and (.branches[] | select(.branch == "feat/local") | .protected == false)'
check "status: counts from the rows" '.counts == {rows: 4, uncommitted: 2, unpushed: 2, merged: 2, saved: 1}'
# A branch with no commits of its own is not "merged" (ak-git-sync keeps it as fresh): fresh, not merged.
git -C "$P" branch feat/new origin/develop
out="$(cd "$P" && "$BIN" status)"
check "status: a fresh branch is fresh, not merged (as ak-git-sync keeps it)" \
  '(.branches[] | select(.branch == "feat/new") | .merged == false and .fresh == true)
  and (.branches[] | select(.branch == "feat/done") | .merged == true and .fresh == false)'
git -C "$P" branch -q -D feat/new
# On GitLab a PR row's ref is !n (an MR), from ak-forge which.
mkdir -p "$tmp/glstatus"
printf '#!/bin/sh
case "$1" in which) echo "gitlab gitlab.com acme/widget" ;; pr) echo '"'"'[{"number":9,"state":"OPEN","head":"feat/a"}]'"'"' ;; *) exit 1 ;; esac
' >"$tmp/glstatus/ak-forge"
chmod +x "$tmp/glstatus/ak-forge"
out="$(cd "$P" && PATH="$tmp/glstatus:$PATH" "$BIN" status)"
check "status: a GitLab MR row's ref is !n" '.worktrees[] | select(.branch == "feat/a") | .pr == {number: 9, state: "OPEN", ref: "!9"}'
echo '{"branchStrategy": {"development": "trunk"}}' >"$P/.agent-kit/config.local.json"
out="$(cd "$P" && "$BIN" status --offline)"
check "status: config.local.json wins over config.json" '.development == "trunk"'
echo '{"protectedBranches": ["main", "develop"]}' >"$P/.agent-kit/config.local.json"
git -C "$P" remote set-head origin develop
out="$(cd "$P" && "$BIN" status --offline)"
check "status: no branchStrategy, origin/HEAD (develop) before the first protectedBranches name" '.development == "develop"'
git -C "$P" remote set-head origin -d
rm "$P/.agent-kit/config.local.json"

# check: a fresh template is all hints; filled, it prints nothing. diff: commits and files since the save.
out="$(cd "$tmp/wt-a" && "$BIN" save tmpl >/dev/null && "$BIN" check tmpl)"; rc=$?
if [ "$rc" = 1 ] && grep -qx "empty file" <<<"$out" && grep -qx "hint: Failed — do not retry" <<<"$out"; then
  echo "PASS check: fresh template is an empty file"
else fail=1; printf 'FAIL check fresh (%s):\n%s\n' "$rc" "$out"; fi
sed -i.bak 's/^_.*_$/filled/' "$P/.agent-kit/state/tmpl.md" && rm -f "$P/.agent-kit/state/tmpl.md.bak"
out="$(cd "$tmp/wt-a" && "$BIN" check tmpl)"; rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "PASS check: filled file prints nothing, exit 0"
else fail=1; printf 'FAIL check filled (%s):\n%s\n' "$rc" "$out"; fi
git -C "$tmp/wt-a" commit -q --allow-empty -m "after the save"
out="$(cd "$tmp/wt-a" && "$BIN" diff tmpl)"
if grep -qx "worktree: present $tmp/wt-a" <<<"$out" && grep -qx "branch: feat/a -> feat/a" <<<"$out" \
  && grep -q "^  [0-9a-f]* after the save$" <<<"$out" && grep -qx "  ?? new.txt" <<<"$out"; then
  echo "PASS diff: new commit and uncommitted file listed"
else fail=1; printf 'FAIL diff:\n%s\n' "$out"; fi
rm "$P/.agent-kit/state/tmpl.md"
# The PR line when the lookup cannot run, on feat/a (the gh stub has #7): no gh (ak-forge exits 3) is none; gh without
# ak-forge (ak-git not installed) or ak-forge printing no JSON is unknown.
mkdir -p "$tmp/nogh" "$tmp/badforge"
for c in bash node git jq awk sed head tail grep cat mv rm mkdir mktemp date dirname readlink timeout; do
  ln -s "$(command -v "$c")" "$tmp/nogh/$c"
done
printf '#!/bin/sh\necho garbage\n' >"$tmp/badforge/ak-forge"
chmod +x "$tmp/badforge/ak-forge"
for c in "none|$KIT/plugins/ak-git/bin|gh not installed" "unknown|$tmp/bin|gh without ak-forge" \
  "unknown|$tmp/badforge|ak-forge output not JSON"; do
  IFS='|' read -r want dir label <<<"$c"
  (cd "$tmp/wt-a" && PATH="$dir:$tmp/nogh" "$BIN" save nopr >/dev/null)
  if grep -qx -- "- PR: $want" "$P/.agent-kit/state/nopr.md"; then echo "PASS save: $label saves PR: $want"
  else fail=1; echo "FAIL save, $label:"; cat "$P/.agent-kit/state/nopr.md"; fi
  rm -f "$P/.agent-kit/state/nopr.md"
done
# On a GitLab project the PR line names an MR the GitLab way: !n.
mkdir -p "$tmp/glforge"
# which --offline cannot see a self-hosted GitLab (the glab probe finds it), so the prefix comes from which itself.
printf '#!/bin/sh\ncase "$1 ${2:-}" in "which --offline") echo "github gl.example.com acme/widget" ;; which*) echo "gitlab gl.example.com acme/widget" ;; pr*) echo '"'"'[{"number":9,"state":"OPEN"}]'"'"' ;; esac\n' >"$tmp/glforge/ak-forge"
chmod +x "$tmp/glforge/ak-forge"
(cd "$tmp/wt-a" && PATH="$tmp/glforge:$tmp/nogh" "$BIN" save nopr >/dev/null)
if grep -qx -- "- PR: !9 OPEN" "$P/.agent-kit/state/nopr.md"; then echo "PASS save: a GitLab MR saves PR: !9 OPEN"
else fail=1; echo "FAIL save, GitLab MR:"; cat "$P/.agent-kit/state/nopr.md"; fi
rm -f "$P/.agent-kit/state/nopr.md"
# An unreachable forge host: which (with the glab probe) hangs past run_t's timeout; the save finishes on the offline read.
mkdir -p "$tmp/hangforge"
cat >"$tmp/hangforge/ak-forge" <<EOF
#!/bin/sh
case "\$1 \${2:-}" in
  "which --offline") echo "gitlab gitlab.com acme/widget" ;;
  which*) $(command -v sleep) 25; echo "github x -" ;;
  pr*) echo '[{"number":9,"state":"OPEN"}]' ;;
esac
EOF
chmod +x "$tmp/hangforge/ak-forge"
# run_t's 20 s becomes 1 s here: the timeout path is the same, the case no longer waits 20 s
printf '#!/bin/sh\nshift\nexec %s 1 "$@"\n' "$(command -v timeout)" >"$tmp/hangforge/timeout"
chmod +x "$tmp/hangforge/timeout"
t0=$SECONDS
(cd "$tmp/wt-a" && PATH="$tmp/hangforge:$tmp/nogh" "$BIN" save nopr >/dev/null)
if [ $((SECONDS - t0)) -lt 25 ] && grep -qx -- "- PR: !9 OPEN" "$P/.agent-kit/state/nopr.md"; then
  echo "PASS save: a hanging forge probe times out, the prefix comes from the offline read"
else fail=1; echo "FAIL save, hanging probe ($((SECONDS - t0)) s):"; cat "$P/.agent-kit/state/nopr.md"; fi
rm -f "$P/.agent-kit/state/nopr.md"
out="$(cd "$P" && "$BIN" status --offline)"
check "status --offline: PR state unknown, gh not called" '.prs_known == false and (.worktrees[0].pr == "unknown")'
rm -rf "$tmp/wt-a"
out="$(cd "$P" && "$BIN" status --offline)"
check "status: deleted worktree folder is marked missing" '.worktrees[] | select(.branch == "feat/a") | .missing and .uncommitted == null'

git -C "$P" worktree add -q -b feat/nopr "$tmp/wt-nopr" origin/develop
(cd "$tmp/wt-nopr" && "$BIN" save >/dev/null)
if grep -qx -- "- PR: none" "$P/.agent-kit/state/feat-nopr.md"; then echo "PASS save: a branch without a PR saves PR: none"
else fail=1; echo "FAIL save without a PR:"; cat "$P/.agent-kit/state/feat-nopr.md"; fi

# A named save (/ak-save <name>) joins its branch's row by the Branch header; main is protected by default.
git -C "$P" worktree add -q -b feat/login "$tmp/wt-login" origin/develop
git -C "$P" branch main develop
(cd "$tmp/wt-login" && "$BIN" save fix-login >/dev/null)
out="$(cd "$P" && "$BIN" status --offline)"
check "status: a named save fills its branch's row" '(.worktrees[] | select(.branch == "feat/login") | .state == "fix-login")
  and .unjoined == [] and .counts.rows == ((.worktrees + .branches) | length)'
check "status: main is protected when production is not set" '.branches[] | select(.branch == "main") | .protected'
# protectedBranches globs: * matches / too, a glob needs its slash, the development fallback skips a glob;
# no config keeps main protected only
git -C "$P" branch hotfix/1/a develop && git -C "$P" branch hotfix-notes develop
echo '{"protectedBranches": ["hotfix/*", "develop"]}' >"$P/.agent-kit/config.json"
out="$(cd "$P" && "$BIN" status --offline)"
check "status: a protectedBranches glob marks its branches protected" '(.branches[] | select(.branch == "hotfix/1/a") | .protected)
  and (.branches[] | select(.branch == "hotfix-notes") | .protected == false) and .development == "develop"'
mv "$P/.agent-kit/config.json" "$tmp/config.json"
out="$(cd "$P" && "$BIN" status --offline)"
check "status: no config, main protected and a hotfix branch not" '(.branches[] | select(.branch == "main") | .protected)
  and (.branches[] | select(.branch == "hotfix/1/a") | .protected == false)'
mv "$tmp/config.json" "$P/.agent-kit/config.json"

out="$(cd "$tmp" && "$BIN" status 2>&1)"; rc=$?
if [ "$rc" = 2 ] && grep -q "not inside a git repository" <<<"$out"; then echo "PASS outside git: exit 2"
else fail=1; echo "FAIL outside git ($rc): $out"; fi

# the context-limit hook warns once per session and agent (the hook fixtures cannot assert an empty output).
H="$KIT/plugins/ak-discipline/hooks/main.mjs"
mkdir -p "$tmp/h/.agent-kit" "$tmp/h/tmp"
echo '{"context": {"warnTokens": 600000, "stopTokens": 700000}}' >"$tmp/h/.agent-kit/config.json"
echo '{"type":"assistant","message":{"usage":{"input_tokens":650000}}}' >"$tmp/h/s.jsonl"
warn_once() { # warn_once <agent_id>: the hook's stdout for a PostToolUse in session s
  jq -nc --arg d "$tmp/h" --arg a "$1" '{hook_event_name: "PostToolUse", session_id: "s", cwd: $d,
    transcript_path: "\($d)/s.jsonl", tool_name: "Bash", tool_input: {command: "ls"}} + (if $a == "" then {} else {agent_id: $a} end)' \
    | TMPDIR="$tmp/h/tmp" node "$H" PostToolUse context-limit
}
mkdir -p "$tmp/h/s/subagents"
cp "$tmp/h/s.jsonl" "$tmp/h/s/subagents/agent-x1.jsonl"
first=$(warn_once ""); second=$(warn_once ""); sub=$(warn_once x1)
if grep -q "ak-state save" <<<"$first" && [ -z "$second" ] && grep -q "ak-state save" <<<"$sub"; then
  echo "PASS context-limit: warns once per session, separately per subagent"
else fail=1; printf 'FAIL context-limit warn once: first=%s second=%s sub=%s\n' "$first" "$second" "$sub"; fi

if [ "$fail" = 0 ]; then echo "work-state: all passed"; else echo "work-state: FAILED"; exit 1; fi
