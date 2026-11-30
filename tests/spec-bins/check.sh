#!/usr/bin/env bash
# Script tests for the ak-spec executables (ak-roadmap, ak-archive, ak-resolve-change-dir, ak-create-feature-branch,
# ak-unplanned-files, ak-check-tasks, ak-verify-inputs, ak-stale-verdicts, ak-change-progress, ak-phase0-drift,
# ak-task-sides) on a throwaway git copy of tests/spec-bins/project/ with a local bare origin. Run by
# `scripts/ci-local.sh spec-bins`.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$KIT/plugins/ak-spec/bin"
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-spec-bins.XXXXXX")" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
  GIT_COMMITTER_EMAIL=t@t
fail=0
# a fixed clock: ak-archive's `date +%F` answers this day (a run across midnight once read two days)
today=2030-06-15
mkdir -p "$tmp/clock"
printf '#!/bin/sh\n[ "$*" = +%%F ] && { echo %s; exit 0; }\nexec %s "$@"\n' "$today" "$(command -v date)" >"$tmp/clock/date"
chmod +x "$tmp/clock/date"
export PATH="$tmp/clock:$PATH"

# run <cmd...>: output (stdout+stderr) in $out, exit status in $rc, run inside $P
run() {
  out="$(cd "$P" && "$@" 2>&1)"
  rc=$?
}
has() { # has <label> <fixed string>
  if grep -qF -- "$2" <<<"$out"; then echo "PASS $1"
  else fail=1; printf 'FAIL %s: no %s in:\n%s\n' "$1" "$2" "$out"; fi
}
hasnt() {
  if grep -qF -- "$2" <<<"$out"; then fail=1; printf 'FAIL %s: unexpected %s in:\n%s\n' "$1" "$2" "$out"
  else echo "PASS $1"; fi
}
exits() { # exits <label> <want>
  if [ "$rc" = "$2" ]; then echo "PASS $1 (exit $rc)"
  else fail=1; printf 'FAIL %s: exit %s, wanted %s; output:\n%s\n' "$1" "$rc" "$2" "$out"; fi
}
ok() { # ok <label> <test args...>
  local l="$1"
  shift
  if (cd "$P" && test "$@"); then echo "PASS $l"; else fail=1; echo "FAIL $l: test $*"; fi
}
holds() { # holds <label> <command...>: the command succeeds
  local l="$1"
  shift
  if "$@"; then echo "PASS $l"; else fail=1; echo "FAIL $l"; fi
}
commit() { (cd "$P" && git add -A && git commit -qm "$1"); }

# project: fixture copy on main, pushed to a bare origin (origin/HEAD -> main)
newproj() {
  P="$tmp/$1"
  git init -q --bare -b main "$tmp/$1.git"
  git init -q -b main "$P"
  cp -r "$KIT/tests/spec-bins/project/." "$P/"
  (cd "$P" && git add -A && git commit -qm fixture && git remote add origin "$tmp/$1.git" && git push -q origin main &&
    git remote set-head origin main >/dev/null)
}

newproj p

# --- ak-roadmap status: open / built / shipped / archived per folder ---
run "$BIN/ak-roadmap" status
exits "status" 0
has "status: phase with its status" "phase1-mvp [active]"
has "status: no merged: commit counts open" "  EP-1 cart: open, 2 stories"
has "status: change listed under its epic" "    CR-1-cart-rounding: open, 1 story"
has "status: change without an epic" "  wishlist: open, 1 story"
has "status: says why everything is open" "note: 5 folder(s) record neither merged: <commit> nor pr: <n> in .change.yaml"
hasnt "status: no config, development falls back to origin/HEAD (main)" "branch main not found"
# rounding (x) is released to main; cart (y) is on develop only; a merged: commit not in develop
x=$(cd "$P" && git commit-tree -p main -m rounding "main^{tree}")
y=$(cd "$P" && git commit-tree -p "$x" -m cart "main^{tree}")
(cd "$P" && git merge -q --ff-only "$x" && git push -q origin main "$y:refs/heads/develop")
mkdir -p "$P/.agent-kit"
echo '{"branchStrategy": {"development": "develop", "production": "main"}}' >"$P/.agent-kit/config.json"
echo "merged: $x" >>"$P/docs/changes/CR-1-cart-rounding/.change.yaml"
echo "merged: \"$y\"  # squash commit" >>"$P/docs/phases/phase1-mvp/cart/.change.yaml"
echo "merged: 0123456" >>"$P/docs/changes/wishlist/.change.yaml"
run "$BIN/ak-roadmap" status
has "status: merged into development, not released, is built" "  EP-1 cart: built, 2 stories"
has "status: merge in production is shipped" "    CR-1-cart-rounding: shipped, 1 story"
has "status: open epic" "  EP-2 account: open, 2 stories"
has "status: merged: commit not in development stays open" "  wishlist: open (merged: 0123456 is not in develop), 1 story"
has "status: counts folders without a merge" "note: 2 folder(s) record neither merged:"
hasnt "status: both branches found" "not found"
# built vs shipped without a merged: line: pr: <n> finds the squash commit "<subject> (#n)" on develop, offline
z=$(cd "$P" && git commit-tree -p "$y" -m "feat: x (#12)" "main^{tree}")
(cd "$P" && git push -q origin "$z:refs/heads/develop")
printf 'branch: feat/account\npr: 12\n' >"$P/docs/phases/phase1-mvp/account/.change.yaml"
printf 'pr: "13"  # opened, not merged\n' >"$P/docs/phases/phase1-mvp/loose/.change.yaml"
run "$BIN/ak-roadmap" status
has "status: pr: <n> finds its squash commit on develop" "  EP-2 account: built, 2 stories"
has "status: pr: <n> with no squash commit stays open" "  phase1-mvp/loose: open (pr: 13 has no commit ending (#13) in develop; a merged: <sha> line resolves it)"
hasnt "status: a pr: line counts as recorded" "record neither merged:"
(cd "$P" && git merge -q --ff-only "$z" && git push -q origin main)
run "$BIN/ak-roadmap" status
has "status: pr: squash commit in production is shipped" "  EP-2 account: shipped, 2 stories"
has "status: merged: still wins and works" "  EP-1 cart: shipped, 2 stories"
echo '{"branchStrategy": {"development": "nosuch", "production": "release"}}' >"$P/.agent-kit/config.json"
run "$BIN/ak-roadmap" status
has "status: missing production branch is said" "note: production branch release not found (no origin/release or release); nothing counts shipped"
has "status: missing development branch is said" "note: development branch nosuch not found"
has "status: without either branch a merge counts open" "    CR-1-cart-rounding: open (merged: $x is not in nosuch), 1 story"
echo '{"branchStrategy": {"development": "develop", "production": "release"}}' >"$P/.agent-kit/config.json"
run "$BIN/ak-roadmap" status
has "status: without a production branch a merge counts built" "    CR-1-cart-rounding: built, 1 story"
(cd "$P" && git checkout -q -- . && rm -rf .agent-kit docs/phases/phase1-mvp/account/.change.yaml docs/phases/phase1-mvp/loose/.change.yaml)

# --- ak-roadmap check: one finding per rule ---
run "$BIN/ak-roadmap" check
exits "check with findings" 1
has "HR without epic" "orphan  HR-4  docs/phases/phase1-mvp/loose/requirements.md:3"
has "epic folder without EP id" "orphan  phase1-mvp/loose  docs/phases/phase1-mvp/loose/"
has "story without epic when phases are used" "orphan  wishlist:US-1  docs/changes/wishlist/1-requirements/user-stories.md:1  story without an epic"
has "task without [US-n]/[shared]" "orphan  EP-2:T001"
has "TC without an AC" "orphan  EP-2:TC-1"
has "AC without a TC is a GAP" "gap     EP-2:AC-1.1"
has "EC without a TC is a GAP" "gap     EP-2:EC-1"
has "duplicate HR id" "dup     HR-1  docs/phases/phase1-mvp/account/requirements.md:7"
has "TC cites an unknown AC" "unknown EP-2:TC-2  docs/phases/phase1-mvp/account/6-verification/test-cases.md:5  tests EP-2:AC-7.1"
has "EC names an unknown story" "unknown EP-2:EC-1"
has "task passes an unknown TC" "unknown EP-2:T003"
has "open task" "open    EP-2:T002"
has "story without a task is open" "open    wishlist:US-1"
hasnt "AC-0.x covered by a TC" "EP-1:AC-0.1"
hasnt "legacy [US2] tag reads as [US-2]" "EP-1:T003"
hasnt "TC reaches its story through its AC" "orphan  EP-1:TC"
run "$BIN/ak-roadmap" check --links
exits "check --links with structural findings" 1
has "--links: orphan" "orphan  HR-4"
has "--links: dup" "dup     HR-1"
has "--links: unknown" "unknown EP-2:TC-2"
hasnt "--links: a GAP is not structural" "gap     "
hasnt "--links: open work is not structural" "open    "
has "--links summary" "check --links: "
run "$BIN/ak-roadmap" check --links CR-1-cart-rounding
exits "check --links of a clean change" 0
has "--links clean" "check --links: no structural finding in docs/changes/CR-1-cart-rounding/"
run "$BIN/ak-roadmap" check CR-1-cart-rounding
exits "check of a clean change" 0
has "clean change reports nothing open" "check: nothing open in docs/changes/CR-1-cart-rounding/"
run "$BIN/ak-roadmap" check nosuch
exits "check of an unknown scope" 2

# duplicate story id inside a change; an epic listing a change that does not exist
printf '\n## US-1: Again (P3)\n' >>"$P/docs/changes/wishlist/1-requirements/user-stories.md"
sed -i.bak 's/^changes: \[CR-1-cart-rounding\]/changes: [CR-1-cart-rounding, CR-9-gone]/' "$P/docs/phases/phase1-mvp/cart/requirements.md"
run "$BIN/ak-roadmap" check
has "duplicate story id in a change" "dup     wishlist:US-1"
has "epic lists an unknown change" "unknown EP-1  docs/phases/phase1-mvp/cart/requirements.md:3  lists CR-9-gone"
(cd "$P" && git checkout -q -- . && rm -f docs/phases/phase1-mvp/cart/requirements.md.bak)

# --- ak-roadmap find / trace ---
run "$BIN/ak-roadmap" find EP-1
has "find epic" "EP-1	docs/phases/phase1-mvp/cart/"
run "$BIN/ak-roadmap" find phase1-mvp/cart
has "find <phase>/<epic>" "EP-1	docs/phases/phase1-mvp/cart/"
run "$BIN/ak-roadmap" find CR-1
has "find CR-n" "CR-1-cart-rounding	docs/changes/CR-1-cart-rounding/"
run "$BIN/ak-roadmap" find HR-2
has "find a dropped HR (template form: text struck, id not)" "HR-2	docs/phases/phase1-mvp/cart/requirements.md:8"
run "$BIN/ak-roadmap" trace HR-2
has "trace a dropped HR up to its epic" "  EP-1  docs/phases/phase1-mvp/cart/"
run "$BIN/ak-roadmap" find US-1
holds "find bare id lists every match" [ "$(grep -c ':US-1	' <<<"$out")" = 4 ]
run "$BIN/ak-roadmap" find EP-99
exits "find unknown id" 1
run "$BIN/ak-roadmap" trace EP-1:TC-2
has "trace up: AC" "  EP-1:AC-2.1  docs/phases/phase1-mvp/cart/1-requirements/user-stories.md:12"
has "trace up: story" "  EP-1:US-2  "
has "trace up: epic" "  EP-1  docs/phases/phase1-mvp/cart/"
has "trace up: phase" "  phase1-mvp  docs/phases/phase1-mvp/"
has "trace down: task" "  EP-1:T003  "

# --- ak-roadmap next-id: local and remote branches, worktrees ---
run "$BIN/ak-roadmap" next-id HR
has "next-id HR from the working tree" "HR-5"
run "$BIN/ak-roadmap" next-id CR
has "next-id CR from folder names" "CR-2"
(cd "$P" && git checkout -q -b other && mkdir -p docs/phases/phase2 && echo '- **HR-9**: later' >docs/phases/phase2/phase.md &&
  git add -A && git commit -qm hr9 && git checkout -q main)
run "$BIN/ak-roadmap" next-id HR
has "next-id HR sees another local branch" "HR-10"
(cd "$P" && git worktree add -q -b wt "$tmp/p-wt" main && mkdir -p "$tmp/p-wt/docs/phases/phase3" &&
  echo '- **HR-12**: uncommitted' >"$tmp/p-wt/docs/phases/phase3/phase.md")
run "$BIN/ak-roadmap" next-id HR
has "next-id HR sees uncommitted work in a worktree" "HR-13"
(cd "$P" && git checkout -q -b feat/CR-5-x && git push -q origin feat/CR-5-x && git checkout -q main && git branch -q -D feat/CR-5-x &&
  git checkout -q -b remote-only && sed -i.bak 's/id: EP-2/id: EP-7/' docs/phases/phase1-mvp/account/requirements.md &&
  rm docs/phases/phase1-mvp/account/requirements.md.bak && git commit -qam ep7 && git push -q origin remote-only &&
  git checkout -q main && git branch -q -D remote-only)
run "$BIN/ak-roadmap" next-id EP
has "next-id EP sees a remote-only branch" "EP-8"
run "$BIN/ak-roadmap" next-id CR
has "next-id CR sees a branch name" "CR-6"
run "$BIN/ak-roadmap" next-id US
exits "next-id of a change-scoped kind" 2
(cd "$P" && git worktree remove --force "$tmp/p-wt")

# --- ak-resolve-change-dir ---
(cd "$P" && git checkout -q -b feat/cart)
run "$BIN/ak-resolve-change-dir"
has "resolves an epic folder from its .change.yaml branch" "\"CHANGE_DIR\":\"$P/docs/phases/phase1-mvp/cart\""
(cd "$P" && git checkout -q main && git worktree add -q -b feat/x .claude/worktrees/baux-x main)
# the worktree inherits the fixture's change folders (wishlist, CR-1, the cart epic): merged work, not its own
mkdir -p "$P/.claude/worktrees/baux-x/docs/changes/x" "$P/.claude/worktrees/baux-x/docs/changes/archive/old"
printf 'branch: feat/x\n' >"$P/.claude/worktrees/baux-x/docs/changes/x/.change.yaml"
run "$BIN/ak-resolve-change-dir"
exits "fallback skips folders without .change.yaml and folders of other branches" 0
has "fallback resolves the worktree's own change folder" "\"CHANGE_DIR\":\"$P/.claude/worktrees/baux-x/docs/changes/x\""
has "resolver: no config, the development branch is origin/HEAD" "\"DEV_BRANCH\":\"main\""
has "resolver: the worktrees root" "\"WORKTREES_ROOT\":\"$P/.claude/worktrees\""
rm -rf "$P/.claude"
git -C "$P" worktree prune

# --- ak-archive: gates, moves, dates ---
run "$BIN/ak-archive" change wishlist
exits "archive refused while open" 1
has "refusal: one header per item" "blocked  change  wishlist  docs/changes/wishlist/"
has "refusal: a link problem, kind id path message" "  orphan    wishlist:US-1  docs/changes/wishlist/1-requirements/user-stories.md:1  story without an epic"
has "refusal: never merged" "  unmerged  wishlist  docs/changes/wishlist/.change.yaml  not merged: no merged: <commit> or pr: <n> in .change.yaml"
ok "nothing moved on refusal" -d docs/changes/wishlist -a ! -e docs/archive
# one argument (/spec.archive): a folder path (relative to the cwd or absolute, trailing / optional) or an id
for a in docs/changes/wishlist "$P/docs/changes/wishlist/" wishlist; do
  run "$BIN/ak-archive" "$a"
  has "path or id '${a#"$P"/}' resolves to change wishlist (same gate)" "blocked  change  wishlist"
done
# plan (/spec.archive with no argument): every item bottom-up, ready or blocked with its findings
run "$BIN/ak-archive" plan
exits "plan with anything blocked" 1
has "plan: a change" "blocked  change  CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/"
has "plan: an epic waits for its blocked change" "  child     CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/  change blocked (above)"
has "plan: a phase waits for its blocked epics" "  child     phase1-mvp/cart  docs/phases/phase1-mvp/cart/  epic blocked (above)"
has "plan: an epic's open work" "  open      EP-2:T002  docs/phases/phase1-mvp/account/5-implementation/tasks.md:2  task not done"
has "plan: summary" "plan: 0 ready, 6 blocked, 0 skipped (source: code)"
holds "plan: changes, then epics, then phases" [ "$(grep -oE '^(ready|blocked) +[a-z]+' <<<"$out" | awk '{ print $2 }' | uniq | paste -sd' ' -)" = "change epic phase" ]
(cd "$P" && git rm -rq docs/phases/phase1-mvp/account docs/phases/phase1-mvp/loose docs/changes/wishlist && git commit -qm "drop open work")
run "$BIN/ak-archive" epic phase1-mvp/cart
exits "epic refused while a change it lists is live" 1
has "names the live change" "  child     CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/  change not archived yet"
has "epic work (its own .change.yaml) is refused while unmerged" "  unmerged  phase1-mvp/cart  docs/phases/phase1-mvp/cart/.change.yaml  not merged"
ok "epic not moved" -d docs/phases/phase1-mvp/cart
for a in EP-1 docs/phases/phase1-mvp/cart/ phase1-mvp/cart; do
  run "$BIN/ak-archive" "$a"
  has "path or id '$a' resolves to epic phase1-mvp/cart" "blocked  epic  phase1-mvp/cart  docs/phases/phase1-mvp/cart/"
done
run bash -c "cd docs/phases && '$BIN/ak-archive' phase1-mvp/cart"
has "a path is relative to the cwd" "blocked  epic  phase1-mvp/cart"
run "$BIN/ak-archive" docs/phases/phase1-mvp
has "a phase path resolves to the phase" "blocked  phase  phase1-mvp  docs/phases/phase1-mvp/"
run "$BIN/ak-archive" docs/phases/phase1-mvp/cart/1-requirements
exits "a folder inside a change is refused" 1
has "names what it takes" "not a change, epic or phase folder"
run "$BIN/ak-archive" nosuch
exits "an unknown id is refused" 1
has "says nothing matched" "no nosuch under docs/"
# delivery gate: every task ticked is not enough; the change must be merged (built or shipped; no release needed)
run "$BIN/ak-archive" change CR-1-cart-rounding
exits "an all-ticked change that was never merged is refused" 1
has "names it unmerged" "  unmerged  CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/.change.yaml  not merged: no merged: <commit> or pr: <n> in .change.yaml"
ok "unmerged change not moved" -d docs/changes/CR-1-cart-rounding -a ! -e docs/archive
b=$(cd "$P" && git commit-tree -p HEAD -m "feat: rounding (#7)" "HEAD^{tree}")
(cd "$P" && git merge -q --ff-only "$b" && git push -q origin "$b:refs/heads/develop")
printf 'merged: %s\npr: 7\n' "$b" >>"$P/docs/changes/CR-1-cart-rounding/.change.yaml"
printf 'merged: %s\n' "$b" >>"$P/docs/phases/phase1-mvp/cart/.change.yaml"
commit "record the merge"
mkdir -p "$P/.agent-kit"
echo '{"branchStrategy": {"development": "develop", "production": "main"}}' >"$P/.agent-kit/config.json"
run "$BIN/ak-roadmap" status --tsv
has "the change is built: in develop, not in main" "$(printf 'change\tCR-1-cart-rounding\tbuilt\t7')"
run "$BIN/ak-archive" plan EP-1
exits "plan of an epic whose change is built, not shipped" 0
has "plan: a built change is ready (no release needed)" "ready    change  CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/"
(cd "$P" && git push -q origin main)
rm -rf "$P/.agent-kit"
run "$BIN/ak-archive" plan EP-1
exits "plan of an epic whose change shipped" 0
has "plan: the shipped change is ready" "ready    change  CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/"
has "plan: its epic is ready after it" "ready    epic  phase1-mvp/cart  docs/phases/phase1-mvp/cart/"
has "plan: an epic scope lists no phase" "plan: 2 ready, 0 blocked"
run "$BIN/ak-archive" "$P/docs/changes/CR-1-cart-rounding"
exits "change archived" 0
ok "change moved under docs/archive/changes/" -f docs/archive/changes/CR-1-cart-rounding/.change.yaml -a ! -e docs/changes/CR-1-cart-rounding
ok "archive .ignore written" -f docs/archive/.ignore
holds "archive date in .change.yaml" grep -qx "archived: $today" "$P/docs/archive/changes/CR-1-cart-rounding/.change.yaml"
holds "archive is fully staged" [ -z "$(cd "$P" && git status --porcelain | grep -v '^[RAM] ')" ]
commit "archive CR-1"
(cd "$P" && git push -q origin main)
for a in CR-1 docs/archive/changes/CR-1-cart-rounding; do
  run "$BIN/ak-archive" "$a"
  has "'$a' is already archived" "already archived: docs/archive/changes/CR-1-cart-rounding/"
done

mkdir -p "$P/docs/changes/dupe" "$P/docs/archive/changes/dupe"
printf 'branch: feat/dupe\nmerged: %s\n' "$b" | tee "$P/docs/changes/dupe/.change.yaml" >"$P/docs/archive/changes/dupe/.change.yaml"
commit "dupe"
run "$BIN/ak-archive" change dupe
exits "archive refused when the destination exists" 1
has "names the destination" "docs/archive/changes/dupe already exists"
ok "source kept" -f docs/changes/dupe/.change.yaml
echo "status: changed" >>"$P/docs/changes/dupe/.change.yaml"
run "$BIN/ak-archive" change dupe
has "archive refused with uncommitted changes" "uncommitted changes"
(cd "$P" && git checkout -q -- . && git rm -rq docs/changes/dupe docs/archive/changes/dupe && git commit -qm "undupe")
# a folder name with a space stays one name: refused by name, never read as the change "my"
mkdir -p "$P/docs/changes/my change" && printf 'branch: feat/x\n' >"$P/docs/changes/my change/.change.yaml" && commit "spaced"
for a in "docs/changes/my change" "plan docs/changes/my change"; do
  if [ "${a%% *}" = plan ]; then run "$BIN/ak-archive" plan "${a#plan }"; else run "$BIN/ak-archive" "$a"; fi
  hasnt "'$a': a name with a space is not split" "docs/changes/my is not a folder"
done
run "$BIN/ak-archive" "docs/changes/my change"
has "a name with a space is refused by name" "bad name 'my change'"
(cd "$P" && git rm -rq "docs/changes/my change" && git commit -qm "unspaced")
# an empty phase.md still gets its archived: date (front matter added)
mkdir -p "$P/docs/phases/p-empty" && : >"$P/docs/phases/p-empty/phase.md" && commit "empty phase"
run "$BIN/ak-archive" phase p-empty
exits "an empty phase is archived" 0
holds "archive date added to an empty phase.md" grep -qx "archived: $today" "$P/docs/archive/phases/p-empty/phase.md"
(cd "$P" && git rm -rqf docs/archive/phases/p-empty && git commit -qm "unempty")

run "$BIN/ak-archive" phase phase1-mvp
exits "phase refused while an epic is live" 1
has "names the live epic" "  child     phase1-mvp/cart  docs/phases/phase1-mvp/cart/  epic not archived yet"
run "$BIN/ak-archive" epic phase1-mvp/cart
exits "epic archived after its changes" 0
ok "epic moved under its phase name" -f docs/archive/phases/phase1-mvp/cart/requirements.md -a ! -e docs/phases/phase1-mvp/cart
holds "archive date in the epic front matter" [ "$(awk 'NR > 1 && /^---$/ { exit } /^archived: / { print }' \
  "$P/docs/archive/phases/phase1-mvp/cart/requirements.md")" = "archived: $today" ]
commit "archive EP-1"

printf -- '- [ ] Launch\n' >>"$P/docs/phases/phase1-mvp/phase.md"
commit "exit criterion"
run "$BIN/ak-archive" phase phase1-mvp
exits "phase refused with an unticked exit criterion" 1
has "open exit criterion" "exit criterion not ticked"
sed -i.bak 's/^- \[ \] Launch/- [x] Launch/' "$P/docs/phases/phase1-mvp/phase.md" && rm "$P/docs/phases/phase1-mvp/phase.md.bak"
commit "tick"
run "$BIN/ak-archive" phase phase1-mvp
exits "phase archived after its epics" 0
ok "phase.md moved next to the archived epic" -f docs/archive/phases/phase1-mvp/phase.md -a -d docs/archive/phases/phase1-mvp/cart -a ! -e docs/phases/phase1-mvp
holds "archive date in phase.md" grep -q "^archived: $today" "$P/docs/archive/phases/phase1-mvp/phase.md"
commit "archive phase1-mvp"
run "$BIN/ak-roadmap" status
has "status: archived phase" "phase1-mvp [archived]"
has "status: archived epic" "  EP-1 cart: archived, 2 stories"
has "status: archived change under its epic" "    CR-1-cart-rounding: archived, 1 story"
run "$BIN/ak-roadmap" find EP-1
has "find reports the archived path" "EP-1	docs/archive/phases/phase1-mvp/cart/"

# --- ak-archive show ---
run "$BIN/ak-archive" show EP-1
has "show folder: file list" "  1-requirements/user-stories.md"
has "show folder: main document" "- **HR-1**: A shopper adds a product and sees the total."
run "$BIN/ak-archive" show EP-1 1-requirements/user-stories.md
has "show one file" "## US-1: Add a product (P1)"
run "$BIN/ak-archive" show EP-1 ../../../../.git/config
exits "show refuses a path outside the folder" 1
run "$BIN/ak-archive" show HR-2
has "show a dropped HR with its reason and trigger" "- **HR-2**: ~~A shopper removes a product.~~ — dropped 2026-11-20: no pilot shop asked for it · back when: a pilot shop asks"
run "$BIN/ak-archive" show EP-1:US-2
has "show a story block" "- **AC-2.1**: Given a cart item"
hasnt "story block stops at its end" "US-1"
mkdir -p "$P/docs/changes/live"
printf 'branch: feat/live\n' >"$P/docs/changes/live/.change.yaml"
run "$BIN/ak-archive" show live
has "show refuses live work" "live is not archived; it lives at docs/changes/live/"
run "$BIN/ak-resolve-change-dir" "$P/docs/archive/changes/CR-1-cart-rounding"
exits "resolver refuses an archived folder" 1

# --- ak-create-feature-branch ---
run "$BIN/ak-create-feature-branch" --short-name archive x
has "reserved name refused" "reserved name"
run "$BIN/ak-create-feature-branch" --short-name CR-1-cart-rounding x
has "archived slug counts as taken" "docs/archive/changes/CR-1-cart-rounding exists"
run "$BIN/ak-create-feature-branch" --plan phase2
exits "plan mode" 0
has "plan branch" "\"BRANCH\":\"plan/phase2\""
ok "plan worktree without a change folder" -d .claude/worktrees/plan-phase2 -a ! -e .claude/worktrees/plan-phase2/docs/changes/phase2
run "$BIN/ak-create-feature-branch" --short-name cr-2-tax "tax"
has "CR prefix keeps its case" "\"BRANCH\":\"feat/CR-2-tax\""

# --- ak-create-feature-branch --epic: epic work gets its branch, worktree and .change.yaml ---
newproj q
run "$BIN/ak-create-feature-branch" --epic docs/phases/phase1-mvp/account/
exits "epic mode" 0
has "epic branch named after the epic" "\"BRANCH\":\"feat/account\""
has "epic change folder is the epic folder in the worktree" "baux-account/docs/phases/phase1-mvp/account\""
holds "epic .change.yaml names the branch, entry status planning" grep -qx 'status: planning' \
  "$P/.claude/worktrees/baux-account/docs/phases/phase1-mvp/account/.change.yaml"
holds "epic .change.yaml branch line" grep -qx 'branch: feat/account' \
  "$P/.claude/worktrees/baux-account/docs/phases/phase1-mvp/account/.change.yaml"
run "$BIN/ak-resolve-change-dir" "$P/docs/phases/phase1-mvp/account"
has "epic path in the primary checkout resolves to its worktree" "\"CHANGE_DIR\":\"$P/.claude/worktrees/baux-account/docs/phases/phase1-mvp/account\""
has "and to its branch" "\"CHANGE_BRANCH\":\"feat/account\""
run "$BIN/ak-create-feature-branch" --epic phase1-mvp/cart
exits "epic with a .change.yaml refused" 1
has "says its work started" "already has a .change.yaml"
run "$BIN/ak-create-feature-branch" --epic phase1-mvp/nosuch
exits "unknown epic refused" 1
has "names the missing requirements.md" "no epic docs/phases/phase1-mvp/nosuch/requirements.md"
run "$BIN/ak-create-feature-branch" --epic ../x
exits "malformed epic refused" 1

# --- no docs at all: nothing to check (constitution II); changes only: no epic rules ---
P="$tmp/empty"
git init -q -b main "$P"
run "$BIN/ak-roadmap" check
exits "no docs folders" 0
has "says nothing to check" "nothing to check"
mkdir -p "$P/docs/changes/w/1-requirements"
printf 'branch: feat/w\n' >"$P/docs/changes/w/.change.yaml"
printf '## US-1: x\n' >"$P/docs/changes/w/1-requirements/user-stories.md"
run "$BIN/ak-roadmap" check
hasnt "no docs/phases: no story-without-epic rule" "story without an epic"
has "no docs/phases: other rules still run" "story has no task"
exits "open work fails the full check" 1
run "$BIN/ak-roadmap" check --links
exits "open work alone passes check --links" 0

# --- ak-unplanned-files: changed files no task names ---
P="$tmp/unplanned"
git init -q -b main "$P"
mkdir -p "$P/docs/changes/c/5-implementation" "$P/src/api" "$P/web"
cat >"$P/docs/changes/c/5-implementation/tasks.md" <<'MD'
- [ ] T001 [US-1] Total (covers AC-1.1; passes TC-1)
  - Modify `src/cart.js`
  - Create `src/api/total.js`
  - VALIDATE: `node --test`
- [x] T002 [US-1] Old helper (covers EC-1)
  - Delete src/old.js
- [ ] T003 [shared] Page
  - Modify `web/page.html`
MD
printf 'a\n' >"$P/src/cart.js"
printf 'a\n' >"$P/src/old.js"
printf 'a\n' >"$P/web/page.html"
commit base
base=$(git -C "$P" rev-parse HEAD)
printf 'b\n' >>"$P/src/cart.js"
printf 'x\n' >"$P/src/api/total.js"
rm "$P/src/old.js"
printf 'b\n' >>"$P/web/page.html"
printf 'tick\n' >>"$P/docs/changes/c/5-implementation/tasks.md"
commit planned
TASKS="$P/docs/changes/c/5-implementation/tasks.md"
run "$BIN/ak-unplanned-files" "$TASKS" "$base" HEAD
exits "every changed file planned (change folder ignored)" 0
printf 'x\n' >"$P/src/extra.js"
printf 'b\n' >>"$P/web/page.html"
commit unplanned
printf 'x\n' >"$P/src/api/untracked.js"
run "$BIN/ak-unplanned-files" "$TASKS" "$base" HEAD
exits "a file no task names fails" 1
has "lists it" "src/extra.js"
hasnt "committed diff only: untracked file not listed" "untracked.js"
run "$BIN/ak-unplanned-files" "$TASKS" "$base"
has "working tree: untracked file listed" "src/api/untracked.js"
run "$BIN/ak-unplanned-files" --task T001,T002 "$TASKS" "$base" HEAD
has "--task: another task's file is unplanned" "web/page.html"
hasnt "--task: its own files stay planned" "src/cart.js"
run "$BIN/ak-unplanned-files" --scope 'src/**' "$TASKS" "$base"
exits "--scope src/** covers src and its subfolders" 0
run "$BIN/ak-unplanned-files" --scope 'src/*' "$TASKS" "$base"
has "--scope src/* does not span folders" "src/api/untracked.js"
hasnt "--scope src/* covers src/extra.js" "src/extra.js"
run "$BIN/ak-unplanned-files" -C "$tmp" "$TASKS" "$base"
exits "not a git worktree is exit 2" 2
run "$BIN/ak-unplanned-files" "$TASKS"
exits "missing base is a usage error" 2

# --- ak-check-tasks: plan and change-folder gate ---
P="$tmp/tasks"
C="$P/docs/changes/c"
git init -q -b main "$P"
mkdir -p "$C/1-requirements" "$C/5-implementation" "$C/6-verification" "$P/.agent-kit"
printf 'branch: feat/c\n' >"$C/.change.yaml"
cat >"$C/1-requirements/user-stories.md" <<'MD'
## US-1: Cart total (P1)

- **AC-1.1**: Given a cart, When it has items, Then it shows the total
- **AC-1.2**: Given an empty cart, When it is shown, Then it reads 0
MD
cat >"$C/1-requirements/edge-cases.md" <<'MD'
# Edge cases

## Data State

- **EC-1**: an item without a price — **Stories**: US-1

## Permission & Role

- none: every role sees the same total

## Misuse & Repeat

## i18n

- none: <reason>
MD
cat >"$C/6-verification/test-cases.md" <<'MD'
### TC-1: Total
- **Acceptance Criteria Covered**: AC-1.1, AC-1.2, EC-1
MD
cat >"$C/5-implementation/tasks.md" <<'MD'
# Tasks: Cart

## Progress

<!-- One line per step: `- <step> · <result> · <sha>`. [sha] T0NN -->

- baseline gate run · passed · 0123abc

## Phase 1: Setup

- [ ] T001 [P] [shared] Total helper (covers AC-1.1; passes TC-1)
  - Modify `src/cart.js`
  - VALIDATE: `node --test`
- [ ] T002 [US-1] Add the main menu entry, merged with the nav (covers AC-1.2)
  - Create `src/menu.js`
- [ ] T003 [US-1] Verify TC-1: the total shows

## Phase 2: Story

- [ ] T004 [P] [US-1] Price check (covers EC-1)
  - Modify `src/cart.js`
MD
echo '{"protectedBranches": ["main"], "guardrails": {"protectedConfigs": ["eslint.config.*", ".github/workflows/*.yml"]}}' \
  >"$P/.agent-kit/config.json"
run "$BIN/ak-check-tasks" "$C/1-requirements/.."
hasnt "a [P] file shared across phases is not a finding" "shared  "
hasnt "a Verify task needs no file line" "T003"
hasnt "a protected branch name inside other words is no push" "protect "
hasnt "the Progress comment is skipped" "fill    [sha]"
has "an empty edge-case group" "empty   Misuse & Repeat  docs/changes/c/1-requirements/edge-cases.md:11"
has "- none: without a reason" "empty   i18n  docs/changes/c/1-requirements/edge-cases.md:15  \"- none:\" without its reason"
hasnt "- none: <reason> accepted" "Permission & Role"
exits "findings exit 1" 1
cat >"$C/1-requirements/edge-cases.md" <<'MD'
## Data State

- **EC-1**: an item without a price — **Stories**: US-1
MD
run "$BIN/ak-check-tasks" "$C"
exits "a clean change folder" 0
has "says so" "check-tasks: no finding in docs/changes/c/"
cat >>"$C/1-requirements/user-stories.md" <<'MD'
- **AC-1.3**: Given a coupon, When it applies, Then the total drops
- **AC-1.3**: Given a coupon twice, When it applies, Then it counts once
- ~~**AC-1.4**: Given a gift card, When it applies, Then the total drops~~ — dropped 2026-11-26: x
MD
cat >>"$C/5-implementation/tasks.md" <<'MD'
- [ ] T005 [P] [US-1] Second price check
  - Modify `src/cart.js`
- [ ] T006 [shared] Lint rule (covers AC-9.9)
  - Modify `eslint.config.js`
- [ ] T007 [US-1] Wire the cart
- [ ] T008 [US-1] Stub the total for now
  - Create `src/total.js`
- [ ] T009 [shared] Release
  - Modify `plugins/x/.claude-plugin/plugin.json`
  - VALIDATE: `HOOK_CAREFUL=off git commit --no-verify -m x`
- [ ] T010 [shared] Commit the fix on `main`
  - Modify `src/fix.js`
- [ ] T011 [US-1] [description with file path] after T0NN
  - Modify `[path]`
  - VALIDATE: TBD
- [ ] T012 [US-1] Task list page (covers AC-1.1)
  - Create src/todo/list.vue
  - Modify `tests/stubs/cart.js`
- [ ] T013 [shared] Quick fix
  - Modify `src/q.js`
  - VALIDATE: `git commit -n -m x`
- [ ] T014 [shared] Hooks path
  - Modify `src/h.js`
  - VALIDATE: `git -c core.hooksPath=/dev/null commit -m x`
- [ ] T015 [shared] Bump the lodash version to 4.17.21
  - Modify `package.json`
MD
run "$BIN/ak-check-tasks" "$C"
exits "must fail: a bad plan" 1
has "AC without a TC (ak-roadmap GAP)" "gap     c:AC-1.3"
has "id defined twice" "dup     c:AC-1.3"
has "id cited by a task but never defined" "unknown c:T006  docs/changes/c/5-implementation/tasks.md:24  covers c:AC-9.9: no such id"
has "[P] tasks of one phase share a file" "shared  T005  docs/changes/c/5-implementation/tasks.md:23  [P] task shares src/cart.js with [P] task T004"
has "protected config by basename glob" "protect T006  docs/changes/c/5-implementation/tasks.md:25  eslint.config.js is a protected config (eslint.config.*)"
has "a task with no file line" "nofile  T007  docs/changes/c/5-implementation/tasks.md:26"
has "for now / stub" "vague   T008  docs/changes/c/5-implementation/tasks.md:27"
has "plugin.json edit" "version T009  docs/changes/c/5-implementation/tasks.md:30  edits plugins/x/.claude-plugin/plugin.json"
has "hook bypass words" "bypass  T009  docs/changes/c/5-implementation/tasks.md:31"
has "a protected branch" "protect T010  docs/changes/c/5-implementation/tasks.md:32  commits, pushes or merges on the protected branch main"
has "template placeholder" "fill    [description with file path]  docs/changes/c/5-implementation/tasks.md:34"
has "TBD" "fill    TBD  docs/changes/c/5-implementation/tasks.md:36"
has "template id" "fill    T0NN  docs/changes/c/5-implementation/tasks.md:34  template id left"
hasnt "open work is not a finding here" "open    "
has "an AC no task covers" "uncovered c:AC-1.3  docs/changes/c/1-requirements/user-stories.md:5  no task covers it"
hasnt "a dropped AC needs no task" "c:AC-1.4"
hasnt "a todo or stubs path is not vague" "vague   T012"
has "commit -n skips the hooks" "bypass  T013  docs/changes/c/5-implementation/tasks.md:42"
has "core.hooksPath turns the hooks off" "bypass  T014  docs/changes/c/5-implementation/tasks.md:45"
hasnt "a dependency bump is no plugin version edit" "T015"
has "summary line" "check-tasks: 19 finding(s) in docs/changes/c/:"
rm -rf "$P/.agent-kit"
run "$BIN/ak-check-tasks" "$C"
hasnt "no config: no protected rules (constitution II)" "protect "
has "no config: the other rules still run" "nofile  T007"
# protectedBranches globs: * matches / too; a glob needs its slash; an exact name beside a glob still works
G="$P/x/glob"
mkdir -p "$G/5-implementation" "$P/.agent-kit"
cat >"$G/5-implementation/tasks.md" <<'MD'
# Tasks

## Phase 1

- [ ] T001 Ship the fix
  - Modify `src/a.js`
  - VALIDATE: push to `release/1.2/rc`
- [ ] T002 Notes
  - Modify `src/b.js`
  - VALIDATE: push to release-notes
- [ ] T003 Mainline
  - Modify `src/c.js`
  - VALIDATE: commit on main
MD
echo '{"protectedBranches": ["release/*", "main"]}' >"$P/.agent-kit/config.json"
run "$BIN/ak-check-tasks" "$G"
has "a push onto a glob-matched branch" "protect T001  x/glob/5-implementation/tasks.md:7  commits, pushes or merges on a protected branch (release/*)"
hasnt "release/* needs the slash" "protect T002"
has "an exact entry beside a glob" "protect T003  x/glob/5-implementation/tasks.md:13  commits, pushes or merges on the protected branch main"
rm -rf "$P/.agent-kit" "$G"
run "$BIN/ak-check-tasks" "$tmp/nosuch"
exits "a missing folder is a usage error" 2
# [P] scope is the ## phase, across its ### subsections; config.local.json merges over config.json as ak_config does
S="$P/x/s4"
mkdir -p "$S/5-implementation" "$P/.agent-kit"
cat >"$S/5-implementation/tasks.md" <<'MD'
# Tasks

## Phase 3: User Story 1

### A

- [ ] T010 [P] [US-1] Cart total
  - Modify `src/cart.js`

### B

- [ ] T011 [P] [US-1] Cart tax
  - Modify `src/cart.js`
  - Modify `yarn.lock`
MD
echo '{"guardrails": {"protectedConfigs": ["*.lock"]}}' >"$P/.agent-kit/config.json"
run "$BIN/ak-check-tasks" "$S"
exits "[P] tasks in two ### subsections of one phase" 1
has "they share a file" "shared  T011  x/s4/5-implementation/tasks.md:13  [P] task shares src/cart.js with [P] task T010"
has "a committed protectedConfigs glob" "protect T011"
echo '{"guardrails": {"protectedConfigs": []}}' >"$P/.agent-kit/config.local.json"
run "$BIN/ak-check-tasks" "$S"
hasnt "config.local.json's empty protectedConfigs wins, as ak-guard reads it" "protect "
rm -rf "$P/.agent-kit"
# an epic's root requirements.md is scanned for template text
E="$P/x/ep"
mkdir -p "$E"
printf '# Epic\n\nProblem: TBD\nDepends on: [EP-n, … | none]\n' >"$E/requirements.md"
run "$BIN/ak-check-tasks" "$E"
exits "an epic requirements.md with template text" 1
has "its TBD" "fill    TBD  x/ep/requirements.md:3"
has "its template id" "fill    EP-n  x/ep/requirements.md:4"

# --- ak-archive apply (/spec.archive <phase | epic>): every ready item bottom-up; a blocked one keeps its ancestors ---
newproj deep
b=$(cd "$P" && git commit-tree -p HEAD -m "feat: rounding (#7)" "HEAD^{tree}")
(cd "$P" && git merge -q --ff-only "$b")
printf 'merged: %s\n' "$b" | tee -a "$P/docs/changes/CR-1-cart-rounding/.change.yaml" >>"$P/docs/phases/phase1-mvp/cart/.change.yaml"
commit "record the merge"
(cd "$P" && git push -q origin main)
(cd "$P" && git rm -rq docs/phases/phase1-mvp/account && git commit -qm "drop the account epic")
run "$BIN/ak-archive" plan phase1-mvp
exits "plan of a phase with a blocked epic" 1
has "plan: the shipped change of a clean epic is ready" "ready    change  CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/"
has "plan: the clean epic is ready" "ready    epic  phase1-mvp/cart  docs/phases/phase1-mvp/cart/"
has "plan: the open epic is blocked" "blocked  epic  phase1-mvp/loose  docs/phases/phase1-mvp/loose/"
has "plan: the phase waits for the blocked epic" "  child     phase1-mvp/loose  docs/phases/phase1-mvp/loose/  epic blocked (above)"
hasnt "plan: a ready epic does not block the phase" "  child     phase1-mvp/cart"
hasnt "plan: a phase scope takes no unlisted change" "wishlist"
run "$BIN/ak-archive" apply phase1-mvp
exits "apply with a blocked epic" 1
has "apply: the change moved first" "moved docs/changes/CR-1-cart-rounding -> docs/archive/changes/CR-1-cart-rounding"
has "apply: then its epic" "moved docs/phases/phase1-mvp/cart -> docs/archive/phases/phase1-mvp/cart"
ok "apply: the phase above a blocked epic stays" -f docs/phases/phase1-mvp/phase.md -a -d docs/phases/phase1-mvp/loose
holds "apply: staged, not committed" [ -z "$(cd "$P" && git status --porcelain | grep -v '^[RAM] ')" ]
(cd "$P" && git reset -q --hard)
(cd "$P" && git rm -rq docs/phases/phase1-mvp/loose && git commit -qm "drop the loose epic")
run "$BIN/ak-archive" apply phase1-mvp
exits "apply: everything ready, one run" 0
has "apply: the phase moves after its epic, in the same run" "moved docs/phases/phase1-mvp/phase.md -> docs/archive/phases/phase1-mvp/phase.md"
ok "apply: the whole phase is archived" -f docs/archive/phases/phase1-mvp/phase.md -a -f docs/archive/phases/phase1-mvp/cart/requirements.md -a -f docs/archive/changes/CR-1-cart-rounding/.change.yaml -a ! -e docs/phases/phase1-mvp
holds "apply: staged, not committed" [ -z "$(cd "$P" && git status --porcelain | grep -v '^[RAM] ')" ]
run "$BIN/ak-archive" apply
exits "apply needs a scope" 1

# --- closed items: a struck line with "dropped" or "moved to" is closed, not open work or a GAP ---
newproj struck
(cd "$P" && git rm -rq docs && git commit -qm "empty docs")
S="$P/docs/changes/strike"
mkdir -p "$S/1-requirements" "$S/5-implementation" "$S/6-verification"
printf 'branch: feat/strike\n' >"$S/.change.yaml"
cat >"$S/1-requirements/user-stories.md" <<'MD'
## US-1: See the total (P1)

- **AC-1.1**: Given two items, When the cart opens, Then the total is their sum
- **AC-1.2**: ~~Given a coupon, When it applies, Then the total drops~~ — moved to CR-3-coupons 2026-11-26

## US-2: ~~Remove a product~~ (P2) — dropped 2026-11-26: no pilot shop asked · back when: a shop asks

- **AC-2.1**: Given a cart item, When it is removed, Then the cart is empty
MD
cat >"$S/1-requirements/edge-cases.md" <<'MD'
## Data State

- **EC-1**: ~~An empty cart totals 0~~ — dropped 2026-11-26: covered by AC-1.1 · back when: never — **Stories**: US-1
- **EC-2**: A cart of 100 items still totals — **Stories**: US-1
MD
cat >"$S/5-implementation/tasks.md" <<'MD'
- [x] T001 [US-1] Sum the prices (passes TC-1)
- [ ] T002 [US-1] ~~Show the coupon line~~ — moved to CR-3-coupons 2026-11-26
- [ ] ~~T003 [US-1] Polish the header~~ dropped: not needed
- [ ] T004 [US-1] Handle 100 items
MD
printf '### TC-1: Sums\n- **Acceptance Criteria Covered**: AC-1.1\n' >"$S/6-verification/test-cases.md"
commit "struck items"
run "$BIN/ak-roadmap" check docs/changes/strike
hasnt "a task moved to a CR is closed" "strike:T002"
hasnt "a task struck with its id inside is closed" "strike:T003"
hasnt "a dropped story is closed" "strike:US-2"
hasnt "an AC of a dropped story is closed" "strike:AC-2.1"
hasnt "a struck AC moved to a CR is closed" "strike:AC-1.2"
hasnt "a dropped EC is closed" "strike:EC-1"
has "an open task stays open" "open    strike:T004"
has "an EC not struck is still a GAP" "gap     strike:EC-2"
printf '\n## Traceability\n\n| — | US-1 | EC-2 | untestable: no store holds 100 items |\n' >>"$S/6-verification/test-cases.md"
run "$BIN/ak-roadmap" check docs/changes/strike
hasnt "an untestable: EC is no GAP (spec.verify grades it by code)" "gap     strike:EC-2"
(cd "$P" && sed -i.bak '/T004/d; /EC-2/d' "$S/5-implementation/tasks.md" "$S/1-requirements/edge-cases.md" && rm "$S"/*/*.bak)
run "$BIN/ak-roadmap" check docs/changes/strike
exits "a folder whose open items are all struck is clean" 0
run "$BIN/ak-roadmap" check --links docs/changes/strike
exits "struck items keep their links" 0
run "$BIN/ak-archive" plan strike
hasnt "plan: struck items do not block" "open "
has "plan: delivery still blocks" "  unmerged  strike"
mkdir -p "$P/docs/phases/p2"
printf -- '---\nstatus: active\n---\n# Phase\n\n## Exit criteria\n\n- [ ] ~~Launch in Spain~~ — dropped 2026-11-26: no partner · back when: a partner signs\n- [ ] Launch at home\n' >"$P/docs/phases/p2/phase.md"
run "$BIN/ak-roadmap" check p2
hasnt "a dropped exit criterion is closed" "p2:exit-8"
has "an exit criterion not struck stays open" "p2:exit-9"

# --- ak-roadmap status, GitLab MRs: pr: !n (the namespace lives in the value), offline ---
newproj gl
mkdir -p "$P/.agent-kit"
echo '{"branchStrategy": {"development": "develop", "production": "main"}}' >"$P/.agent-kit/config.json"
a=$(cd "$P" && git commit-tree -p main -m "feat: old github work (#5)" "main^{tree}")
b=$(cd "$P" && git commit-tree -p "$a" -m "feat: gh (#11)" "main^{tree}")
s=$(cd "$P" && git commit-tree -p "$b" -m "feat: account (!14)" "main^{tree}")
f=$(cd "$P" && git commit-tree -p "$s" -m "wip" "main^{tree}")
m=$(cd "$P" && printf "Merge branch 'feat/cart' into 'develop'\n\nfeat: cart\n\nSee merge request grp/sub/proj!15\n" | git commit-tree -p "$s" -p "$f" "main^{tree}")
(cd "$P" && git push -q origin "$m:refs/heads/develop")
printf 'pr: !14\n' >"$P/docs/phases/phase1-mvp/account/.change.yaml"
printf 'pr: "!15"  # the MR\n' >>"$P/docs/phases/phase1-mvp/cart/.change.yaml"
printf 'pr: #11\n' >>"$P/docs/changes/CR-1-cart-rounding/.change.yaml"
printf 'pr: 14\n' >"$P/docs/phases/phase1-mvp/loose/.change.yaml"
printf 'pr: !5\n' >>"$P/docs/changes/wishlist/.change.yaml"
commit "record the MRs"
run "$BIN/ak-roadmap" status
has "status: pr: !n resolves through a GitLab squash subject ending (!n)" "  EP-2 account: built, 2 stories"
has "status: pr: \"!n\" resolves through a merge commit body 'See merge request <path>!n'" "  EP-1 cart: built, 2 stories"
has "status: pr: #n resolves through a GitHub (#n) subject" "    CR-1-cart-rounding: built, 1 story"
has "status: a bare pr: n is a GitHub PR, never an MR's (!n)" "  phase1-mvp/loose: open (pr: 14 has no commit ending (#14) in develop; a merged: <sha> line resolves it)"
has "status: an open MR !5 is not merged by an old GitHub (#5); the fallback names merged: <sha>" "  wishlist: open (pr: !5 has no commit ending (!5) or saying See merge request <path>!5 in develop; a merged: <sha> line resolves it), 1 story"
run "$BIN/ak-roadmap" status --tsv
has "status --tsv: the pr: value as written" "$(printf 'change\twishlist\topen (pr: !5 has no commit ending (!5) or saying See merge request <path>!5 in develop; a merged: <sha> line resolves it)\t!5')"
run "$BIN/ak-archive" change wishlist
has "archive: pr: !n names the MR" "  unmerged  wishlist  docs/changes/wishlist/.change.yaml  not merged (MR !5): (pr: !5 has no commit"
sed -i.bak 's/^pr: !5$/pr: 16/' "$P/docs/changes/wishlist/.change.yaml" && rm "$P/docs/changes/wishlist/.change.yaml.bak"
commit "a GitHub PR"
run "$BIN/ak-archive" change wishlist
has "archive: pr: n names the PR" "not merged (PR #16): (pr: 16 has no commit ending (#16) in develop"

# --- phase 0 written from code (source: code): a record, not a plan ---
newproj z
Z="$P/docs/phases/phase0-current-system"
mkdir -p "$Z/search/1-requirements"
printf -- '---\nstatus: closed\nsource: code\nread-at: 0123456789abcdef0123456789abcdef01234567\n---\n# Phase: current system\n' >"$Z/phase.md"
printf -- '---\nid: EP-7\nchanges: []\n---\n# Epic: Search\n\n- **HR-7**: A visitor searches jobs by keyword.\n' >"$Z/search/requirements.md"
cat >"$Z/search/1-requirements/user-stories.md" <<'MD'
## US-1: Search jobs (P1)

- **AC-1.1**: Given two open jobs, When a visitor searches "chef", Then only the chef job is listed
MD
printf '## Data State\n\n- **EC-1**: An empty keyword lists every open job — **Stories**: US-1\n' >"$Z/search/1-requirements/edge-cases.md"
commit "phase 0"
run "$BIN/ak-roadmap" check phase0-current-system
exits "check: a code phase has no open work or GAP" 0
hasnt "code phase: a story without a task is not open" "open    EP-7:US-1"
hasnt "code phase: an AC without a test case is not a GAP" "gap     EP-7:AC-1.1"
run "$BIN/ak-roadmap" check phase1-mvp
has "a planned phase still reports its GAPs" "gap     EP-2:AC-1.1"
run "$BIN/ak-check-tasks" "$Z/search"
exits "check-tasks: a code-phase epic is clean" 0
run "$BIN/ak-roadmap" status
has "status: a code-phase epic is documented at its read-at sha" "  EP-7 search: documented @ 0123456789ab, 1 story"
has "status: the planned phase is unchanged" "  EP-1 cart: open, 2 stories"
has "status: a code-phase epic is not counted unmerged" "note: 5 folder(s) record neither merged:"
run "$BIN/ak-archive" epic phase0-current-system/search
exits "archive refuses an epic of a code phase" 1
has "says why" "source: code"
run "$BIN/ak-archive" phase phase0-current-system
exits "archive refuses a code phase" 1
ok "nothing moved" -f docs/phases/phase0-current-system/phase.md -a ! -e docs/archive/phases/phase0-current-system
run "$BIN/ak-archive" plan
has "plan: a code phase is skipped, never blocked" "skip     phase  phase0-current-system  docs/phases/phase0-current-system/  source: code"
hasnt "plan: nor its epics" "phase0-current-system/search"
printf '\n- **EC-2**: A keyword of one letter is refused — **Stories**: US-9\n' >>"$Z/search/1-requirements/edge-cases.md"
run "$BIN/ak-roadmap" check --links phase0-current-system
has "code phase: links are still checked" "unknown EP-7:EC-2"

# --- ak-create-feature-branch: starts from the development branch; a branch taken on origin; a quoted description ---
newproj dev
d=$(cd "$P" && git commit-tree -p main -m "on develop" "main^{tree}")
(cd "$P" && git push -q origin "$d:refs/heads/develop" "main:refs/heads/feat/taken")
mkdir -p "$P/.agent-kit"
echo '{"branchStrategy": {"development": "develop"}}' >"$P/.agent-kit/config.json"
run "$BIN/ak-create-feature-branch" --short-name devbase "$(printf 'Add a "Save" button\nmerged: 0123456789')"
exits "branch from the development branch" 0
holds "feat/<slug> starts at origin/develop, not at origin/HEAD (main)" [ "$(git -C "$P" rev-parse feat/devbase)" = "$d" ]
Y="$P/.claude/worktrees/baux-devbase/docs/changes/devbase/.change.yaml"
holds "a newline in the description adds no merged: line" [ "$(grep -c '^merged:' "$Y")" = 0 ]
holds "quotes in the description are escaped" grep -qxF 'description: "Add a \"Save\" button merged: 0123456789"' "$Y"
run "$BIN/ak-resolve-change-dir" "$P/.claude/worktrees/baux-devbase/docs/changes/devbase"
has "resolver: DEV_BRANCH from branchStrategy.development" '"DEV_BRANCH":"develop"'
echo '{"protectedBranches": ["release/*", "develop", "main"]}' >"$P/.agent-kit/config.json"
run "$BIN/ak-resolve-change-dir" "$P/.claude/worktrees/baux-devbase/docs/changes/devbase"
has "resolver: no branchStrategy, origin/HEAD (main) before the first protectedBranches name" '"DEV_BRANCH":"main"'
git -C "$P" remote set-head origin -d
run "$BIN/ak-resolve-change-dir" "$P/.claude/worktrees/baux-devbase/docs/changes/devbase"
has "resolver: no origin/HEAD, DEV_BRANCH skips a protectedBranches glob for the first name" '"DEV_BRANCH":"develop"'
git -C "$P" remote set-head origin main
echo '{"branchStrategy": {"development": "develop"}}' >"$P/.agent-kit/config.json"
run "$BIN/ak-create-feature-branch" --short-name taken x
exits "a branch only on origin is taken" 1
has "says so" "is taken"

# --- ak-create-feature-branch: ignored local config is linked into the new worktree, never overwritten ---
newproj lnk
printf '.claude/settings.local.json\n.agent-kit/config.local.json\n' >"$P/.gitignore"
commit ignore && git -C "$P" push -q origin main
mkdir -p "$P/.claude" "$P/.agent-kit"
echo '{}' >"$P/.claude/settings.local.json"
echo '{}' >"$P/.agent-kit/config.local.json"
run "$BIN/ak-create-feature-branch" --short-name lnk x
exits "create with local config" 0
W="$P/.claude/worktrees/baux-lnk"
holds "settings.local.json linked to the primary's" [ "$(readlink "$W/.claude/settings.local.json")" = "$P/.claude/settings.local.json" ]
holds "config.local.json linked to the primary's" [ "$(readlink "$W/.agent-kit/config.local.json")" = "$P/.agent-kit/config.local.json" ]
printf '.claude/settings.local.json\n' >"$P/.gitignore"
git -C "$P" commit -qam unignore && git -C "$P" push -q origin main
run "$BIN/ak-create-feature-branch" --plan lnk2
exits "plan worktree with local config" 0
W="$P/.claude/worktrees/plan-lnk2"
holds "plan worktree links its ignored settings" [ -L "$W/.claude/settings.local.json" ]
ok "a file the worktree does not ignore is not linked" ! -e "$W/.agent-kit/config.local.json" -a ! -L "$W/.agent-kit/config.local.json"
rm "$W/.claude/settings.local.json"
echo mine >"$W/.claude/settings.local.json"
node --input-type=module -e 'const m = await import(process.argv[1]); m.linkLocalConfig(process.argv[2], process.argv[3])' \
  "$(cd "$BIN/../src/bin" && pwd)/_spec-common.ts" "$P" "$W"
holds "an existing file is not touched" grep -qx mine "$W/.claude/settings.local.json"
holds "nor replaced by a link" [ ! -L "$W/.claude/settings.local.json" ]

# --- ak-archive: a CRLF phase 0; a phase with an ignored file and a folder that is no epic ---
newproj arc
Z="$P/docs/phases/phase0-x"
mkdir -p "$Z/area" "$P/docs/phases/p9/assets"
printf -- '---\r\nstatus: closed\r\nsource: code\r\nread-at: 0123456\r\n---\r\n# Phase\r\n' >"$Z/phase.md"
printf -- '---\r\nid: EP-9\r\nchanges: []\r\n---\r\n# Epic\r\n' >"$Z/area/requirements.md"
printf -- '---\r\nstatus: active\r\n---\r\n# Phase p9\r\n\r\n## Exit criteria\r\n\r\n- [x] Done\r\n' >"$P/docs/phases/p9/phase.md"
echo logo >"$P/docs/phases/p9/assets/logo.txt"
echo .DS_Store >"$P/.gitignore"
commit "crlf phase 0, p9"
touch "$P/docs/phases/p9/.DS_Store"
run "$BIN/ak-archive" epic phase0-x/area
exits "CRLF: an epic of a source: code phase is refused" 1
has "CRLF: says why" "source: code"
run "$BIN/ak-archive" plan p9
hasnt "plan: a folder without requirements.md is no epic" "epic  p9/assets"
has "plan: the phase is ready" "ready    phase  p9"
run "$BIN/ak-archive" phase p9
exits "a phase with an ignored file and a non-epic folder archives" 0
has "names the ignored file it left" "left in docs/phases/p9 (ignored, not tracked): docs/phases/p9/.DS_Store"
ok "phase.md and assets/ moved" -f docs/archive/phases/p9/phase.md -a -f docs/archive/phases/p9/assets/logo.txt
holds "CRLF front matter: one archived: line, inside it" [ "$(tr -d '\r' <"$P/docs/archive/phases/p9/phase.md" |
  awk 'NR > 1 && /^---$/ { exit } /^archived:/ { n++ } END { print n + 0 }')" = 1 ]
holds "CRLF: the new line ends in CR too" grep -q "^archived: $today"$'\r'"\$" "$P/docs/archive/phases/p9/phase.md"

# --- ak-unplanned-files: the task parser of ak-check-tasks; non-ASCII paths; revisions are commits ---
P="$tmp/unplanned2"
git init -q -b main "$P"
mkdir -p "$P/docs/changes/c/5-implementation" "$P/src"
cat >"$P/docs/changes/c/5-implementation/tasks.md" <<'MD'
- [ ] T001 [US-1] Accent (covers AC-1.1)
  - Create `src/café.ts`
* [ ] T020 [shared] Star bullet
  - Create `src/a.ts`
- [ ] ~~T021~~ [US-1] Old idea — dropped 2026-11-26: x
  - Create `src/b.ts`
MD
commit base
base=$(git -C "$P" rev-parse HEAD)
printf 'x\n' | tee "$P/src/café.ts" "$P/src/a.ts" >"$P/src/b.ts"
commit files
TASKS="$P/docs/changes/c/5-implementation/tasks.md"
run "$BIN/ak-unplanned-files" "$TASKS" "$base" HEAD
exits "every file planned, a non-ASCII one too" 0
run "$BIN/ak-unplanned-files" --task T001 "$TASKS" "$base" HEAD
hasnt "a non-ASCII path matches its task line" "caf"
has "a * [ ] task line starts its own task" "src/a.ts"
has "a struck task's file is not credited to the task above it" "src/b.ts"
run "$BIN/ak-unplanned-files" --task T020 "$TASKS" "$base" HEAD
hasnt "a * [ ] task keeps its files" "src/a.ts"
run "$BIN/ak-unplanned-files" "$TASKS" --output=x HEAD
exits "a base that is an option is refused" 2
ok "and writes nothing" ! -e x
run "$BIN/ak-unplanned-files" "$TASKS" nosuch HEAD
exits "a base that is no commit is refused" 2

# --- ak-task-sides: each task's side from its file lines and the scope globs ---
cat >"$tmp/sides.md" <<'MD'
- [ ] T001 [shared] Api
  - Create `server/api/x.ts`
- [ ] T002 [US-1] Page
  - Modify `app/pages/x.vue`
- [ ] T003 [US-1] Both
  - Modify `server/api/y.ts`
  - Modify `shared/y.ts`
- [ ] T004 [US-1] Docs
  - Modify `README.md`
- [ ] T005 [US-1] Verify TC-1: it works
- [ ] ~~T006~~ [US-1] Old — dropped 2026-11-26: x
  - Modify `server/old.ts`
MD
run "$BIN/ak-task-sides" --side 'backend=server/**' --side 'frontend=app/**,shared/*.ts' "$tmp/sides.md"
exits "task sides" 0
has "a backend task" "T001 backend"
has "a frontend task" "T002 frontend"
has "a task on both sides" "T003 both"
has "a task on no side" "T004 none"
has "a Verify task with no file line" "T005 verify"
has "a dropped task" "T006 closed"
has "the count leaves out verify and closed tasks" "count: 4 implementation tasks"
run "$BIN/ak-task-sides" --side backend "$tmp/sides.md"
exits "a side without globs is a usage error" 2

# --- ak-verify-inputs, ak-stale-verdicts, ak-change-progress: inputs, verdicts at HEAD, the resume point ---
newproj v
V="$P/docs/changes/wishlist"
base0=$(git -C "$P" rev-parse HEAD)
run "$BIN/ak-change-progress" "$V"
has "progress: planning is inferred from the files" '"status":"specified","status_source":"inferred"'
has "progress: no Progress line resumes at Phase 4 step 2" '"resume":{"phase":4,"step":"2"}'
has "progress: says so" "Resuming at Phase 4 (step 2): no Progress line"
mkdir -p "$V/5-implementation" "$V/6-verification" "$P/src"
printf -- '- [ ] T001 [US-1] List (covers AC-1.1)\n  - Create `src/list.js`\n' >"$V/5-implementation/tasks.md"
commit tasks
printf 'x\n' | tee "$P/src/list.js" >"$P/src/extra.js"
commit code
c2=$(git -C "$P" rev-parse HEAD)
touch "$tmp/old.log" "$tmp/new.log"
cat >"$V/6-verification/verification.md" <<MD
# Verification

## Gate runs

- baseline gate run · passed · Checked: $base0 · log: $tmp/old.log
- verify and merge · passed · Checked: $c2 · log: \`$tmp/new.log\`
- simplify · passed · Checked: $c2 · log: $tmp/gone.log

## Exit

- Architect (fresh): APPROVE · Checked: $c2
- Security: no open finding · Checked: $c2
MD
commit verification
run "$BIN/ak-verify-inputs" "$V" "$tmp/vin"
exits "verify inputs" 0
has "no baseline: the merge-base with the development branch" "\"base\":\"$base0\",\"base_source\":\"merge-base\",\"freeze_checked\":false"
has "the newest gate run whose log exists" "\"log\":\"$tmp/new.log\",\"log_sha\":\"$c2\",\"log_counts_at_head\":true,\"dirty\":false"
holds "diff.patch: code outside the folder only" grep -q 'src/list.js' "$tmp/vin/diff.patch"
holds "diff.patch: not the change folder" [ -z "$(grep 'docs/changes' "$tmp/vin/diff.patch")" ]
holds "no baseline: no freeze.patch" [ ! -e "$tmp/vin/freeze.patch" ]
holds "unplanned.txt lists the file no task names" grep -qx 'src/extra.js' "$tmp/vin/unplanned.txt"
run "$BIN/ak-stale-verdicts" "$V"
exits "every verdict counts at HEAD after a change-folder-only commit" 0
has "the newest gate run is current" "current docs/changes/wishlist/6-verification/verification.md:7 $c2"
sed -i.bak 's/^status: .*/status: in-progress/' "$V/.change.yaml" && rm "$V/.change.yaml.bak"
printf 'baseline: "%s"  # start\n' "$base0" >>"$V/.change.yaml"
commit baseline
run "$BIN/ak-verify-inputs" "$V" "$tmp/vin"
has "a baseline is the base and the freeze is checked" "\"base\":\"$base0\",\"base_source\":\"baseline\",\"freeze_checked\":true"
holds "freeze.patch written" [ -f "$tmp/vin/freeze.patch" ]
printf 'y\n' >"$P/src/more.js"
commit more
run "$BIN/ak-verify-inputs" "$V" "$tmp/vin"
has "a code commit since the log: it does not count" '"log_counts_at_head":false'
run "$BIN/ak-stale-verdicts" "$V"
exits "a code commit makes the verdicts stale" 1
has "stale line" "stale docs/changes/wishlist/6-verification/verification.md:12 $c2"
printf -- '- Acceptance: PASS · Checked: [sha]\n' >>"$V/6-verification/verification.md"
run "$BIN/ak-stale-verdicts" "$V"
has "a verdict without a sha is unknown" "unknown docs/changes/wishlist/6-verification/verification.md:13 -"
run "$BIN/ak-verify-inputs" "$P/docs/changes/CR-1-cart-rounding/5-implementation" "$tmp/vin"
exits "no user-stories.md: nothing to verify" 2
# ak-change-progress: one case per Progress step
h=$(git -C "$P" rev-parse HEAD)
progress() { printf '# Tasks\n\n## Progress\n\n<!-- `- <step> · <result> · <sha>` -->\n\n' >"$V/5-implementation/tasks.md"; printf -- '- %s\n' "$@" >>"$V/5-implementation/tasks.md"; }
run "$BIN/ak-change-progress" "$V"
has "progress: status from .change.yaml" '"status":"in-progress","status_source":"yaml"'
has "progress: the baseline, quotes and comment stripped" "\"baseline\":\"$base0\",\"tasks_without_baseline\":false"
progress "baseline gate run · passed · $h"
run "$BIN/ak-change-progress" "$V"
has "progress: after the baseline gate run, Phase 4 step 3" '"resume":{"phase":4,"step":"3","built":[]}'
progress "baseline gate run · passed · $h" "build backend-developer · T001 · $h"
run "$BIN/ak-change-progress" "$V"
has "progress: a built seat is listed" '"resume":{"phase":4,"step":"3","built":["backend-developer"]}'
progress "baseline gate run · passed · $h" "build backend-developer · T001 · $h" "verify and merge · T001 · $h"
run "$BIN/ak-change-progress" "$V"
has "progress: after verify and merge, Phase 6" '"resume":{"phase":6,"step":"1"}'
progress "baseline gate run · passed · $h" "verify and merge · T001 · $h" "simplify · passed · $h"
run "$BIN/ak-change-progress" "$V"
has "progress: after simplify, Phase 7" '"resume":{"phase":7,"step":"1"}'
progress "baseline gate run · passed · $h" "verify and merge · T001 · $h" "simplify · passed · $h" "review · APPROVE · $h"
run "$BIN/ak-change-progress" "$V"
has "progress: after review, Phase 8" '"resume":{"phase":8,"step":"1"}'
has "progress: says the last done step" "Resuming at Phase 8 (step 1): review $h"
progress "baseline gate run · passed · $h" "build backend-developer · T001 · deadbee" "verify and merge · T001 · $h"
run "$BIN/ak-change-progress" "$V"
has "progress: a missing sha stops the scan" '"resume":{"phase":4,"step":"3","built":[]}'
has "progress: names the line" "the line whose SHA is missing: - build backend-developer · T001 · deadbee"
sed -i.bak '/^baseline:/d' "$V/.change.yaml" && rm "$V/.change.yaml.bak"
run "$BIN/ak-change-progress" "$V"
has "progress: tasks.md without a baseline" '"tasks_without_baseline":true'
# a CRLF .change.yaml (Windows autocrlf checkout)
printf 'baseline: %s\r\nbranch: feat/x\r\n' "$base0" >"$V/.change.yaml"
run "$BIN/ak-verify-inputs" "$V" "$tmp/vin"
exits "verify inputs: a CRLF .change.yaml" 0
has "the CRLF baseline is the base" '"base_source":"baseline"'
run "$BIN/ak-resolve-change-dir" "$V"
has "resolver: the CRLF branch without its CR" '"CHANGE_BRANCH":"feat/x",'
run "$BIN/ak-phase0-drift"
exits "drift: no phase 0" 2

# --- ak-phase0-drift: which phase 0 epics cite files changed since read-at ---
newproj drift
Z="$P/docs/phases/phase0-current-system"
mkdir -p "$Z/search" "$Z/cart" "$Z/orders" "$P/src"
printf 'a\n' | tee "$P/src/search.js" "$P/src/cart.js" "$P/src/a.ts" >"$P/src/b.ts"
commit code
at=$(git -C "$P" rev-parse HEAD)
printf -- '---\r\nstatus: closed\r\nsource: code\r\nread-at: %s\r\n---\r\n# Phase 0\r\n' "$at" >"$Z/phase.md"
printf -- '---\nid: EP-7\n---\n# Epic: Search\n\n- **HR-7**: A visitor searches.\n' >"$Z/search/requirements.md"
printf '## Findings\n\n### AC-1.1: x\n\n- **Location**: `src/search.js:1`, `src/lib.js:2-4`\n- **Evidence**: `a`\n' >"$Z/search/evidence.md"
printf -- '---\nid: EP-8\n---\n# Epic: Cart\n\n- **HR-8**: A shopper totals.\n' >"$Z/cart/requirements.md"
printf -- '- **Location**: `src/cart.js:1`\n' >"$Z/cart/evidence.md"
printf -- '---\nid: EP-9\n---\n# Epic: Orders\n\n- **HR-10**: A shopper orders.\n' >"$Z/orders/requirements.md"
printf -- '- **Location**: `src/a.ts:3` (handler), `src/b.ts:4`\n' >"$Z/orders/evidence.md"
commit "phase 0"
printf 'b\n' | tee -a "$P/src/search.js" >>"$P/src/a.ts"
printf -- '- **HR-9**: A visitor filters.\n' >>"$Z/search/requirements.md"
commit "a change request edits search"
run "$BIN/ak-phase0-drift"
exits "drift" 0
has "an epic none of whose cited files changed holds" "$(printf 'holds\tdocs/phases/phase0-current-system/cart')"
has "a touched epic: its changed files and the ids edited since" "$(printf 'touched\tdocs/phases/phase0-current-system/search\tfiles: src/search.js\tedited: HR-9')"
has "a Location with trailing text still names its file" "$(printf 'touched\tdocs/phases/phase0-current-system/orders\tfiles: src/a.ts\t')"
sed -i.bak "s/^read-at: .*/read-at: 0123456/" "$Z/phase.md" && rm "$Z/phase.md.bak"
run "$BIN/ak-phase0-drift"
exits "drift: read-at not in this clone" 2

[ "$fail" = 0 ] && echo "spec-bins: all checks passed"
exit "$fail"
