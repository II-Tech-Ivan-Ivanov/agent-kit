#!/usr/bin/env bash
# Runs ak-doctor against a throwaway profile (CLAUDE_CONFIG_DIR, not ~/.claude) and project, and asserts
# the lines that read them: install scope, shadow fix wording, auto-compact, config.local.json ignored, slow postEdit entries,
# the archive guard, the no-AI-attribution block, the squash merge message (stub gh), the no-prompt ssh settings of the reachability check
# and of ak-create-feature-branch, the shellcheck, ripgrep and python3 lines, the ak-team teammate-seat and
# team-override lines, the old docs/audit/ warn, the Orca line (team-level iUseOrca, local veto, orca-ide), "kit plugins current", "committed kit plugins",
# secret-shaped allow rules (count, never the value), --json
# (with and without jq), companions (a project entry is never vetted; skill install lines follow CLAUDE_CONFIG_DIR),
# ak-kit-update (check, update, facts, no jq) and ak-switch (list and save) against stub claude CLIs, the
# hook-switch override line, ak-init-apply (settings absent, present with a false value, invalid, unknown
# bundle; the .claude/worktrees/ ignore line, --print-branches and --branches, and the working-branch line; the CLAUDE.md context imports once, the user's text kept, the constitution line only with the file), the
# context-imports and import-size lines, invalid and empty config files, a protectedBranches entry of only *, --tools, Node.js >= 24 (absent, too old, ok), the GitLab lines (glab present, glab auth, project access, commit templates; gh not needed) and the facts mask of a self-hosted GitLab,
# and the vet note on a companion update.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
DOCTOR="$KIT/plugins/ak-discipline/bin/ak-doctor"
# cd: no // (macOS TMPDIR ends in /), as the doctor prints PATH entries joined and normalised
tmp="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/ak-doctor.XXXXXX")" && pwd)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
cfg="$tmp/profile-work" proj="$tmp/proj" kitp="$tmp/kitplugin"
mkdir -p "$tmp/home/.claude" "$cfg/plugins" "$cfg/skills/archify" "$proj/.agent-kit" "$proj/.claude/skills/foo" "$kitp/skills/foo"
git init -q "$proj"
echo '{}' >"$proj/.agent-kit/config.json"
jq -n --arg p "$kitp" --arg proj "$proj" '{plugins: {
  "ak-core@agent-kit": [{scope: "user", installPath: $p}],
  "ak-git@agent-kit": [{scope: "project", projectPath: $proj, installPath: $p}]}}' >"$cfg/plugins/installed_plugins.json"
echo '{}' >"$cfg/settings.json"

fail=0
# The install-line cases expect the Linux wording on every OS (CI runs this on macOS and Windows too): $tmp/linux/uname says Linux.
mkdir -p "$tmp/linux" && printf '#!/bin/sh\n[ "$1" = -s ] && { echo Linux; exit 0; }\nexec %s "$@"\n' "$(type -P uname)" >"$tmp/linux/uname" && chmod +x "$tmp/linux/uname"
# without <dir> <name...>: prints $PATH minus <name>s: a PATH folder holding one of them becomes <dir>/<i>, which links
# that folder's other files (one ln per folder). Only those folders: Git Bash's ln -s copies, and copying every PATH
# folder (System32 among them) took the Windows job past its 30 minutes.
without() {
  local out="$1" d n i=0 hit p="" dirs
  shift
  IFS=: read -ra dirs <<<"$PATH"
  for d in "${dirs[@]}"; do
    [ -d "$d" ] || continue
    hit=0
    for n; do [ -e "$d/$n" ] || [ -e "$d/$n.exe" ] && hit=1; done
    if [ "$hit" = 1 ]; then
      i=$((i + 1))
      mkdir -p "$out/$i" && ln -s "$d"/* "$out/$i"/ 2>/dev/null
      for n; do rm -f "$out/$i/$n" "$out/$i/$n.exe"; done
      d="$out/$i"
    fi
    p+="${p:+:}$d"
  done
  printf '%s' "$p"
}
run() { (cd "$proj" && env -u CLAUDE_PLUGIN_ROOT HOME="$tmp/home" CLAUDE_CONFIG_DIR="$cfg" bash "$DOCTOR" "$@" 2>&1); }
run_in() { (cd "$1" && env -u CLAUDE_PLUGIN_ROOT HOME="$tmp/home" CLAUDE_CONFIG_DIR="$cfg" bash "$DOCTOR" 2>&1); }
# has <label> <fixed-string>: the doctor output holds the string
has() {
  if grep -qF -- "$2" <<<"$out"; then echo "PASS $1"
  else fail=1; printf 'FAIL %s: no %s in:\n%s\n' "$1" "$2" "$out"; fi
}

out="$(run)"
has "install scope read from CLAUDE_CONFIG_DIR" "missing  install scope — ak-git@agent-kit has a project-scope row"
has "companion skill read from CLAUDE_CONFIG_DIR" "ok  companion:archify — installed (skills dir)"
has "shadow fix ports upstream first" "foo(ak-core@agent-kit); port any local edit upstream first (/kit-issue), then delete"
# auto-compact and idle compaction: a line only with the context-limit hook on (context.warnTokens or stopTokens).
if grep -qE 'auto-compact off|idle compaction off' <<<"$out"; then fail=1; echo "FAIL compaction lines without the context-limit hook"
else echo "PASS no compaction lines without the context-limit hook"; fi
has "config.local.json not ignored warns" "warn  config.local.json ignored — add the line .agent-kit/config.local.json to .gitignore"
has "skill install lines make the skills dir and use CLAUDE_CONFIG_DIR" "mkdir -p $cfg/skills; ln -s ../skill-sources/security-audit-skill/skills/security-audit $cfg/skills/security-audit"
# A companion from the project config is shown as unvetted even when it sets vetted itself.
echo '{"companions": {"evil": {"kind": "skill", "id": "evil", "install": ["echo hi"], "vetted": "2026-01-01 x", "why": "w"}}}' \
  >"$proj/.agent-kit/config.json"
out="$(run)"
has "project companion is never vetted" "warn  companion:evil — not installed — w. Install: echo hi (from the project config; vet before installing)"
echo '{"context": {"warnTokens": 600000}}' >"$proj/.agent-kit/config.json"
out="$(run)"
has "auto-compact warns with the why and the fix line" "warn  auto-compact off — the context-limit handoff saves work before the limit; auto-compact would summarise first: add \"autoCompactEnabled\": false to $cfg/settings.json"
has "idle compaction warns with the why and the fix line" "warn  idle compaction off — the context-limit handoff saves work before the limit; idle compaction would summarise first: add \"idleCompaction\": false to $cfg/settings.json"
echo '{}' >"$proj/.agent-kit/config.json"

echo '{"autoCompactEnabled": false, "idleCompaction": false}' >"$cfg/settings.json"
echo '.agent-kit/config.local.json' >"$proj/.gitignore"
echo '{"context": {"stopTokens": 700000}}' >"$proj/.agent-kit/config.local.json"
out="$(run)"
has "auto-compact off is ok" "ok  auto-compact off — autoCompactEnabled is false"
has "idle compaction off is ok" "ok  idle compaction off — idleCompaction is false"
rm "$proj/.agent-kit/config.local.json"
has "config.local.json ignored is ok" "ok  config.local.json ignored — .agent-kit/config.local.json is gitignored"

# Archive guard: skipped without ak-spec; with it, warn until the deny rule and docs/archive/.ignore exist.
has "archive guard skipped without ak-spec" "ok  archive deny rule — skipped: ak-spec not enabled"
echo '{"enabledPlugins": {"ak-spec@agent-kit": true}}' >"$proj/.claude/settings.json"
out="$(run)"
has "missing archive deny rule warns" "warn  archive deny rule — add \"Read(/docs/archive/**)\" to permissions.deny"
has "missing archive .ignore warns" "warn  archive .ignore — create docs/archive/.ignore"
jq -n '{enabledPlugins: {"ak-spec@agent-kit": true}, permissions: {deny: ["Bash(rm:*)", "Read(/docs/archive/**)"]}}' >"$proj/.claude/settings.json"
mkdir -p "$proj/docs/archive"
echo '*' >"$proj/docs/archive/.ignore"
out="$(run)"
has "archive deny rule present is ok" "ok  archive deny rule — Read(/docs/archive/**) is denied"
has "archive .ignore present is ok" "ok  archive .ignore — docs/archive/.ignore present"
has "settings without attribution block warn with the fix line" "warn  no AI attribution — set \"attribution\": {\"commit\": \"\", \"pr\": \"\", \"sessionUrl\": false} in .claude/settings.json"
echo '{"attribution": {"commit": "Co-Authored-By: x <x@example.invalid>", "pr": "", "sessionUrl": false}}' >"$proj/.claude/settings.json"
out="$(run)"
has "non-empty attribution.commit warns" "warn  no AI attribution — set"
echo '{"attribution": {"commit": "", "pr": "", "sessionUrl": false}}' >"$proj/.claude/settings.json"
out="$(run)"
has "empty attribution block is ok" "ok  no AI attribution — attribution block in .claude/settings.json is empty"
rm -f "$proj/.claude/settings.json"

# Squash merge message: read through gh api for a GitHub origin; COMMIT_MESSAGES warns with the PATCH fix,
# any other value is ok, and a failing gh (offline, no access) or no GitHub origin prints no line.
mkdir -p "$tmp/ghbin"
printf '#!/usr/bin/env bash\n[ "$2" = repos/acme/widget ] && [ -n "${AK_SQ:-}" ] && echo "$AK_SQ"\n[ -n "${AK_SQ:-}" ]\n' >"$tmp/ghbin/gh"
chmod +x "$tmp/ghbin/gh"
out="$(PATH="$tmp/ghbin:$PATH" run)"
grep -q 'squash merge message' <<<"$out" && { fail=1; echo "FAIL no GitHub origin prints no squash line"; } || echo "PASS no GitHub origin prints no squash line"
git -C "$proj" remote add origin git@github.com:acme/widget.git
out="$(AK_SQ=COMMIT_MESSAGES PATH="$tmp/ghbin:$PATH" run)"
has "COMMIT_MESSAGES squash body warns with the fix" "warn  squash merge message — acme/widget squash-merges with the commit list as body (COMMIT_MESSAGES), which adds Co-authored-by trailers; run: gh api -X PATCH repos/acme/widget -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=BLANK"
out="$(AK_SQ=BLANK PATH="$tmp/ghbin:$PATH" run)"
has "BLANK squash body is ok" "ok  squash merge message — acme/widget squash_merge_commit_message is BLANK"
out="$(PATH="$tmp/ghbin:$PATH" run)"
grep -q 'squash merge message' <<<"$out" && { fail=1; echo "FAIL failing gh prints no squash line"; } || echo "PASS failing gh prints no squash line"
git -C "$proj" remote remove origin

# GitLab forge (ak-forge on PATH, origin on gitlab.com): glab present / glab auth / gitlab project access / gitlab
# commit templates, gh not needed; a glab stub reads AK_GLAB_AUTH (rc) and AK_GLAB_PROJECT (the project JSON, empty
# = the read fails). $nogl is PATH without glab, $noforgecli without gh and glab.
mkdir -p "$tmp/glabbin" "$tmp/nogl" "$tmp/noforgecli"
cat >"$tmp/glabbin/glab" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  --version) echo "glab 1.133.0 (stub)" ;;
  auth) exit "${AK_GLAB_AUTH:-0}" ;;
  api) [ -n "${AK_GLAB_PROJECT:-}" ] || { echo "404 Not Found" >&2; exit 1; }; echo "$AK_GLAB_PROJECT" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$tmp/glabbin/glab"
nogl="$(without "$tmp/nogl" glab)"
noforgecli="$(without "$tmp/noforgecli" glab gh)"
AKG="$KIT/plugins/ak-git/bin"
git -C "$proj" remote add origin git@gitlab.com:acme/widget.git
out="$(PATH="$tmp/linux:$AKG:$nogl" run)"
has "gitlab: glab absent warns with the login and install line" "warn  glab present — install the GitLab CLI and run glab auth login --hostname gitlab.com; merge-pr, sync and the release flow use it on this project: sudo snap install glab"
grep -qF 'warn  gh present' <<<"$out" && { fail=1; echo "FAIL gitlab: gh present warns"; } || echo "PASS gitlab: no gh present warn"
out="$(PATH="$AKG:$noforgecli" run)"
has "gitlab: gh absent is not needed" "ok  gh present — not needed: this project's forge is gitlab"
out="$(PATH="$AKG:$tmp/glabbin:$PATH" run --tools)"
if [ "$(sed -E 's/^[a-z]+  (.*) — .*/\1/' <<<"$out" | paste -sd'|' -)" = "bash >= 4.4|git present|perl present|readlink -f works|gh present|glab present|ripgrep present|python3 present|Node.js >= 24|jq >= 1.6" ]
then echo "PASS gitlab --tools: glab present after gh present (10 lines)"; else fail=1; printf 'FAIL gitlab --tools:\n%s\n' "$out"; fi

has "gitlab: glab present ok with its version" "ok  glab present — glab 1.133.0 (stub)"
gl_all=""
out="$(AK_GLAB_AUTH=1 PATH="$AKG:$tmp/glabbin:$tmp/ghbin:$PATH" run)"; gl_all+=$out
has "gitlab: not logged in warns" "warn  glab auth — run glab auth login --hostname gitlab.com"
out="$(PATH="$AKG:$tmp/glabbin:$tmp/ghbin:$PATH" run)"; gl_all+=$out
has "gitlab: logged in is ok" "ok  glab auth — logged in to gitlab.com"
has "gitlab: project not readable warns" "warn  gitlab project access — glab's login for gitlab.com cannot read this project; log in with the account that has access (glab keeps one login per host): glab auth login --hostname gitlab.com"
out="$(AK_GLAB_PROJECT='{"merge_method":"merge","squash_option":"default_off","merge_commit_template":null,"squash_commit_template":"%{title}\n%{co_authored_by}"}' \
  PATH="$AKG:$tmp/glabbin:$tmp/ghbin:$PATH" run)"; gl_all+=$out
has "gitlab: project read is ok with its settings" "ok  gitlab project access — glab reads the project's merge settings (merge_method merge, squash_option default_off)"
has "gitlab: a co_authored_by squash template warns" "warn  gitlab commit templates — the squash commit template uses %{co_authored_by}: web merges write Co-authored-by lines (the kit passes its own message); remove the placeholder in Settings → Merge requests"
out="$(AK_GLAB_PROJECT='{"merge_method":"ff","squash_option":"always","merge_commit_template":"%{all_commits}","squash_commit_template":null}' \
  PATH="$AKG:$tmp/glabbin:$tmp/ghbin:$PATH" run)"; gl_all+=$out
has "gitlab: an all_commits merge template warns" "warn  gitlab commit templates — the merge commit template uses %{all_commits}"
out="$(AK_GLAB_PROJECT='{"merge_method":"ff","squash_option":"always","merge_commit_template":null,"squash_commit_template":"%{title}"}' \
  PATH="$AKG:$tmp/glabbin:$tmp/ghbin:$PATH" run)"; gl_all+=$out
has "gitlab: clean templates are ok" "ok  gitlab commit templates — no %{co_authored_by} or %{all_commits} in the merge or squash template"
cp "$proj/.agent-kit/config.json" "$tmp/config.keep"; echo '{"git":{"forge":"svn"}}' >"$proj/.agent-kit/config.json"
out="$(PATH="$AKG:$tmp/glabbin:$PATH" run)"
has "an invalid git.forge warns" 'warn  forge — git.forge in .agent-kit/config.json is "svn"; set "github" or "gitlab" (forge commands stop until then)'
cp "$tmp/config.keep" "$proj/.agent-kit/config.json"
grep -qF 'acme/widget' <<<"$gl_all" && { fail=1; echo "FAIL gitlab: a line names the project path"; } || echo "PASS gitlab: no line names the project path"
grep -qF 'squash merge message' <<<"$gl_all" && { fail=1; echo "FAIL gitlab: a squash merge message line"; } || echo "PASS gitlab: no squash merge message line"
git -C "$proj" remote remove origin

# stack.md paths: a backticked path or glob that matches nothing warns; commands, packages, URLs and
# placeholders are not paths, and a glob or folder that matches stays quiet.
has "no stack.md: path check skipped" "ok  stack.md paths — skipped: no .agent-kit/stack.md"
mkdir -p "$proj/src/api/v1" "$proj/.github/workflows"
touch "$proj/src/api/v1/users.ts" "$proj/.github/workflows/ci.yml"
cat >"$proj/.agent-kit/stack.md" <<'EOF'
# Stack

- Code: `src/api/**/*.ts`, `src/api/`, `.github/workflows/*.yml`, `src/old/`, `lib/*.py`
- UI: `@mui/material`, `https://mui.com/x/docs`, `plugins/<name>/`, `$HOME/x`
- One test: `npx vitest run src/api -t "<name>"`
EOF
out="$(run)"
has "dead stack.md paths warn, matching ones and non-paths stay quiet" "warn  stack.md paths — .agent-kit/stack.md names 2 path(s) or glob(s) that match nothing: lib/*.py, src/old/; fix or delete them"
# a control character in a detail (an ESC in a dead stack.md path) keeps --json valid
printf '# Stack\n\n- Code: `src/\033x/`\n' >"$proj/.agent-kit/stack.md"
if jq -e 'any(.[]; .check == "stack.md paths" and (.detail | contains("src/\u001bx/")))' <<<"$(run --json)" >/dev/null 2>&1
then echo "PASS --json escapes a control character in a detail"; else fail=1; echo "FAIL --json with a control character in a detail is not valid JSON"; fi
printf '# Stack\n\n- Code: `src/api/**/*.ts`, `src/api/`\n' >"$proj/.agent-kit/stack.md"
out="$(run)"
has "matching stack.md paths are ok" "ok  stack.md paths — all 2 path(s) or glob(s) in .agent-kit/stack.md match files"
rm -rf "$proj/.agent-kit/stack.md" "$proj/src" "$proj/.github"
# postEdit entries: a run that never names $AK_FILE warns (it checks more than the edited file)
has "no postEdit entries are ok" "ok  postEdit entries — none checks more than the edited file"
echo '{"qualityGates":{"postEdit":[{"name":"tsc","run":"npx tsc --noEmit"},{"name":"lint","run":"eslint \"$AK_FILE\""}]}}' >"$proj/.agent-kit/config.json"
out="$(run)"
has "a whole-project postEdit run warns, a per-file one does not" "warn  postEdit entries — qualityGates.postEdit run(s) that never name \$AK_FILE check more than the edited file after every edit: tsc; make"
echo '{}' >"$proj/.agent-kit/config.json"

# Context imports: no CLAUDE.md warns with the lines to add; the block present is ok; a docs/constitution.md
# that CLAUDE.md does not import warns; an imported file over 200 lines warns with its size.
has "no CLAUDE.md: context imports warn with the lines" "warn  context imports — add these lines to CLAUDE.md, each on its own line, so every agent loads the project context (/ak-init does it): @.agent-kit/product.md @.agent-kit/stack.md"
printf '# Proj\n\n@.agent-kit/product.md\n@.agent-kit/stack.md\n' >"$proj/CLAUDE.md"
out="$(run)"
has "context imports present are ok" "ok  context imports — CLAUDE.md imports @.agent-kit/product.md @.agent-kit/stack.md"
if grep -qF "context import size" <<<"$out"; then fail=1; echo "FAIL context import size warned for small files"; else echo "PASS small imports: no size line"; fi
mkdir -p "$proj/docs"
seq 201 >"$proj/docs/constitution.md"
out="$(run)"
has "unimported constitution warns" "(/ak-init does it): @docs/constitution.md"
echo '@docs/constitution.md' >>"$proj/CLAUDE.md"
out="$(run)"
has "large import warns with its size" "warn  context import size — docs/constitution.md (201 lines) over 200 lines, loaded into every session"
rm -rf "$proj/CLAUDE.md" "$proj/docs"

# Unattended git never prompts and keeps the user's own ssh command: a fake ssh logs its env and args, then fails.
printf '#!/bin/sh\necho "env=$GIT_TERMINAL_PROMPT,$GCM_INTERACTIVE ssh=$*" >>"%s/ssh.log"\nexit 1\n' "$tmp" >"$tmp/fakessh"
chmod +x "$tmp/fakessh"
git init -q "$tmp/mkt"
git -C "$tmp/mkt" remote add origin ssh://localhost/kit.git
jq -n --arg l "$tmp/mkt" '{"agent-kit": {source: {source: "github", repo: "x/agent-kit"}, installLocation: $l}}' >"$cfg/plugins/known_marketplaces.json"
(cd "$proj" && env -u CLAUDE_PLUGIN_ROOT HOME="$tmp/home" CLAUDE_CONFIG_DIR="$cfg" GIT_SSH_COMMAND="$tmp/fakessh" bash "$DOCTOR" >/dev/null 2>&1)
if grep -qF "env=0,never ssh=-o BatchMode=yes" "$tmp/ssh.log" 2>/dev/null; then echo "PASS doctor ls-remote: no prompt, BatchMode appended to the user's GIT_SSH_COMMAND"
else fail=1; printf 'FAIL doctor ls-remote ssh: log:\n%s\n' "$(cat "$tmp/ssh.log" 2>/dev/null)"; fi
: >"$tmp/ssh.log"
git init -q "$tmp/spec"
git -C "$tmp/spec" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$tmp/spec" remote add origin ssh://localhost/spec.git
(cd "$tmp/spec" && GIT_SSH_COMMAND="$tmp/fakessh" "$KIT/plugins/ak-spec/bin/ak-create-feature-branch" --short-name x >/dev/null 2>&1) || true
if grep -qF "env=0,never ssh=-o BatchMode=yes" "$tmp/ssh.log" 2>/dev/null; then echo "PASS ak-create-feature-branch fetch: no prompt, BatchMode appended"
else fail=1; printf 'FAIL ak-create-feature-branch ssh: log:\n%s\n' "$(cat "$tmp/ssh.log" 2>/dev/null)"; fi

# The shellcheck line is a contributor-only warning: silent outside the kit checkout, ok or warn inside it.
# ripgrep (the vet skill's scans) and python3 (/reflect, /context-audit) are warnings everywhere. $nosc is PATH without those binaries.
case "$out" in *"shellcheck present"*) fail=1; echo "FAIL shellcheck line outside the kit checkout" ;; *) echo "PASS no shellcheck line outside the kit checkout" ;; esac
mkdir -p "$proj/scripts" "$tmp/nosc" "$tmp/withsc"
touch "$proj/scripts/ci-local.sh" "$proj/scripts/tools.sh"
nosc="$(without "$tmp/nosc" shellcheck rg python3)"
out="$(PATH="$tmp/linux:$nosc" run)"
has "missing shellcheck warns with the install line" "warn  shellcheck present — kit contributors need it for the shellcheck gate of scripts/ci-local.sh: sudo apt install shellcheck"
has "missing ripgrep warns with the install line" "warn  ripgrep present — the vet-external-agent-content scans need the rg binary: sudo apt install ripgrep"
has "missing python3 warns with the install line" "warn  python3 present — /reflect and /context-audit run Python 3 scripts: sudo apt install python3"
printf '#!/bin/sh\n' >"$tmp/withsc/shellcheck"
printf '#!/bin/sh\n' >"$tmp/withsc/rg"
printf '#!/bin/sh\necho 3.12.1\n' >"$tmp/withsc/python3"
chmod +x "$tmp/withsc/shellcheck" "$tmp/withsc/rg" "$tmp/withsc/python3"
out="$(PATH="$tmp/withsc:$nosc" run)"
has "shellcheck on PATH is ok" "ok  shellcheck present — $tmp/withsc/shellcheck"
has "rg on PATH is ok" "ok  ripgrep present — $tmp/withsc/rg"
has "python3 that runs is ok with its version" "ok  python3 present — Python 3.12.1"

# ak-team: tmux and the agent-teams flag are asked for only when a team has a teammate seat; every override
# still read from .claude/teams/ gets a line naming its new place. PATH drops the installed plugin bins.
clean=$(tr ':' '\n' <<<"$PATH" | grep -v '/plugins/' | paste -sd: -)
echo '{"autoCompactEnabled": false, "enabledPlugins": {"ak-team@agent-kit": true}}' >"$cfg/settings.json"
mkdir -p "$proj/.claude/teams/roles"
echo '# project architect' >"$proj/.claude/teams/roles/architect.md"
team_run() { (cd "$proj" && env -u CLAUDE_PLUGIN_ROOT -u CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS PATH="$1:$clean" \
  HOME="$tmp/home" CLAUDE_CONFIG_DIR="$cfg" bash "$DOCTOR" 2>&1); }
out="$(team_run "$KIT/plugins/ak-team/bin")"
has "agent-teams flag asked for, naming the teammate teams" "missing  agent teams feature — add \"CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS\": \"1\" to the project's .claude/settings.json env (teammate seats in: tech-audit)"
has "old override named with its new place" "warn  team overrides — .claude/teams/roles/architect.md is read from its old place for one more release; move it to .agent-kit/teams/roles/architect.md"
mkdir -p "$tmp/subkit/bin" "$tmp/subkit/teams"
cp "$KIT/plugins/ak-team/bin/ak-resolve-team" "$tmp/subkit/bin/"
cp -r "$KIT/plugins/ak-team/teams/spec-tech" "$KIT/plugins/ak-team/teams/roles" "$KIT/plugins/ak-team/teams/architect-team" "$tmp/subkit/teams/"
rm -r "$proj/.claude/teams"
out="$(team_run "$tmp/subkit/bin")"
has "no teammate seat: flag not asked for" "ok  agent teams feature — skipped: no team has a teammate seat"
has "no old override" "ok  team overrides — nothing read from .claude/teams/"
# Invalid config.json is missing even without the resolver (every hook would read no config); an empty
# config.local.json merges as {} and is fine.
echo '{"protectedBranches": ["main"],}' >"$proj/.agent-kit/config.json"
out="$(PATH="$clean" run)"
has "invalid config.json is missing without the resolver" "missing  config keys — .agent-kit/config.json is not a valid JSON object"
echo '{}' >"$proj/.agent-kit/config.json"
: >"$proj/.agent-kit/config.local.json"
out="$(team_run "$KIT/plugins/ak-team/bin")"
if grep -q 'missing  config keys' <<<"$out"; then fail=1; printf 'FAIL empty config.local.json is not missing:\n%s\n' "$out"
else has "empty config.local.json is valid" "ok  config keys — .agent-kit/config.local.json valid"; fi
rm -f "$proj/.agent-kit/config.local.json"
# Every SPEC §4.1 key is known: contextBudgets (/context-audit) does not warn.
echo '{"contextBudgets": {"memoryTokens": 2000}}' >"$proj/.agent-kit/config.json"
out="$(team_run "$KIT/plugins/ak-team/bin")"
has "contextBudgets is a known config key" "ok  config keys — .agent-kit/config.json valid"
# qualityGates.skippedFiles is accepted quietly.
echo '{"qualityGates": {"skippedFiles": ["*.md"]}}' >"$proj/.agent-kit/config.json"
out="$(team_run "$KIT/plugins/ak-team/bin")"
has "skippedFiles is accepted" "ok  config keys — .agent-kit/config.json valid"
# Config keys: ak-discipline's data/config-keys.json, checked with or without ak-team; an unknown key, top-level or
# nested, names the closest known key; the open maps (teams, review.pathChecklists, ...) take any key below them.
echo '{"protectedBranch": ["main"], "qualitygates": {"ci": []}, "git": {"forge": "gitlab", "forgeHost": "gl.example.com", "forgeHots": "x"},
  "guardrails": {"devServers": {"ports": [3000]}}, "teams": {"spec-tech": {"x": 1}}, "review": {"pathChecklists": {"src/**": "a.md"}},
  "zzzzzzzzzz": 1}' >"$proj/.agent-kit/config.json"
for mode in without with; do
  if [ "$mode" = without ]; then out="$(PATH="$clean" run)"; else out="$(team_run "$KIT/plugins/ak-team/bin")"; fi
  has "config keys $mode ak-team: protectedBranch" "warn  config keys — .agent-kit/config.json: unknown key protectedBranch (did you mean protectedBranches?); hooks ignore it"
  has "config keys $mode ak-team: qualitygates" "warn  config keys — .agent-kit/config.json: unknown key qualitygates (did you mean qualityGates?)"
  has "config keys $mode ak-team: a nested typo" "warn  config keys — .agent-kit/config.json: unknown key git.forgeHots (did you mean git.forgeHost?)"
  has "config keys $mode ak-team: no close key, no guess" "warn  config keys — .agent-kit/config.json: unknown key zzzzzzzzzz; hooks ignore it"
  if grep -qE 'unknown key (git\.forge |git\.forgeHost |guardrails|teams|review)' <<<"$out" || [ "$(grep -c 'unknown key' <<<"$out")" != 4 ]; then
    fail=1; printf 'FAIL config keys %s ak-team: a known key warned:\n%s\n' "$mode" "$(grep 'config keys' <<<"$out")"
  else echo "PASS config keys $mode ak-team: valid nested keys pass"; fi
done
echo '{"branchStrategy": {"development": "develop"}, "git": {"forge": "gitlab", "forgeHost": "h", "codeHealthWorkflow": "w"}, "release": {"requireCleanCI": false},
  "worktrees": {"root": "wt"}, "reflect": {"extraSessionPaths": []}, "context": {"warnTokens": 1}}' >"$proj/.agent-kit/config.json"
out="$(PATH="$clean" run)"
has "config keys: valid nested keys without ak-team" "ok  config keys — .agent-kit/config.json valid"
# The data file and the team resolver know the same top-level keys.
if [ "$(jq -r '.keys[] | split(".")[0]' "$KIT/plugins/ak-discipline/data/config-keys.json" | sort -u)" = \
  "$(node "$KIT/plugins/ak-team/bin/ak-resolve-team" --print-config-keys | sort -u)" ]; then echo "PASS config-keys.json top level equals the resolver's"
else fail=1; echo "FAIL config-keys.json top-level keys differ from ak-resolve-team --print-config-keys"; fi
echo '{}' >"$proj/.agent-kit/config.json"
# protectedBranches: a glob entry is quiet, an entry of only * warns (it protects every branch).
echo '{"protectedBranches": ["main", "release/*"]}' >"$proj/.agent-kit/config.json"
out="$(run)"
if grep -q "protected branches" <<<"$out"; then fail=1; echo "FAIL a protectedBranches glob is quiet"; else echo "PASS a protectedBranches glob is quiet"; fi
echo '{"protectedBranches": ["main", "*"]}' >"$proj/.agent-kit/config.json"
out="$(run)"
has "a protectedBranches entry of only * warns" "warn  protected branches — .agent-kit/config.json: a protectedBranches entry is only *"
echo '{}' >"$proj/.agent-kit/config.json"
# tech-audit folder: an old /tech.audit run (docs/audit/<run>/fix-queue.md) warns with the per-run move, also beside docs/tech-audit/.
mkdir -p "$proj/docs/audit/01_01_2026-general-audit"
out="$(run)"
if grep -q "tech-audit folder" <<<"$out"; then fail=1; echo "FAIL docs/audit without a fix queue is not a kit folder"; else echo "PASS docs/audit without a fix queue is not a kit folder"; fi
touch "$proj/docs/audit/01_01_2026-general-audit/fix-queue.md"
out="$(run)"
has "old docs/audit warns with the move" "warn  tech-audit folder — docs/audit/ is the /tech.audit folder before its rename; run: mkdir -p docs/tech-audit && mv docs/audit/*/ docs/tech-audit/ && rmdir docs/audit"
mkdir -p "$proj/docs/tech-audit"
out="$(run)"
has "old docs/audit beside docs/tech-audit still warns" "warn  tech-audit folder — docs/audit/ is the /tech.audit folder"
rm -rf "$proj/docs/audit" "$proj/docs/tech-audit"

# Orca: a team-level iUseOrca true turns the check on and runs orca-ide (never bare orca, the screen reader);
# a local top-level false vetoes it, as in ak-resolve-team.
mkdir -p "$tmp/orcabin"
printf '#!/bin/sh\necho "orca-ide 9.9"\n' >"$tmp/orcabin/orca-ide"
chmod +x "$tmp/orcabin/orca-ide"
has "Orca skipped without iUseOrca" "ok  Orca reachable — skipped: iUseOrca is not true"
echo '{"iUseOrca": false, "teams": {"tech-audit": {"iUseOrca": true}}}' >"$proj/.agent-kit/config.json"
out="$(ORCA_CLI_COMMAND="" PATH="$tmp/orcabin:$PATH" run)"
has "team-level iUseOrca true runs orca-ide" "ok  Orca reachable — orca-ide 9.9"
echo '{"iUseOrca": false}' >"$proj/.agent-kit/config.local.json"
out="$(ORCA_CLI_COMMAND="" PATH="$tmp/orcabin:$PATH" run)"
has "local top-level false vetoes a team-level true" "ok  Orca reachable — skipped: iUseOrca is not true"
rm -f "$proj/.agent-kit/config.local.json"
echo '{}' >"$proj/.agent-kit/config.json"

# Kit plugins current: the enabled user-scope row against the local marketplace catalog, compared as versions
# (0.9.0 < 0.10.0, which a string compare gets wrong). A directory marketplace keeps the run offline.
echo '{"autoCompactEnabled": false}' >"$cfg/settings.json"
rm -rf "$proj/scripts"
mk="$tmp/mkt-dir"
mkdir -p "$mk/.claude-plugin" "$mk/plugins/ak-core/.claude-plugin"
echo '{"plugins": [{"name": "ak-core", "source": "./plugins/ak-core"}]}' >"$mk/.claude-plugin/marketplace.json"
echo '{"name": "ak-core", "version": "0.10.0"}' >"$mk/plugins/ak-core/.claude-plugin/plugin.json"
jq -n --arg l "$mk" '{"agent-kit": {source: {source: "directory", path: $l}, installLocation: $l}}' >"$cfg/plugins/known_marketplaces.json"
installed() { # installed <version> <installPath>: one user-scope ak-core row
  jq -n --arg v "$1" --arg p "$2" '{plugins: {"ak-core@agent-kit": [{scope: "user", version: $v, installPath: $p}]}}' >"$cfg/plugins/installed_plugins.json"
}
installed 0.9.0 "$kitp"
out="$(run)"
has "older kit plugin warns with the update line" "warn  kit plugins current — ak-core@agent-kit 0.9.0 -> 0.10.0 in the marketplace; run /kit-update (or: claude plugin update ak-core@agent-kit --scope user)"
installed 0.10.0 "$kitp"
out="$(run)"
has "current kit plugin is ok" "ok  kit plugins current — 1 enabled agent-kit plugin(s) match the local marketplace catalog"
echo '{"name": "ak-core", "version": "0.9.0"}' >"$mk/plugins/ak-core/.claude-plugin/plugin.json"
out="$(run)"
has "installed newer than the catalog is ok" "ok  kit plugins current — 1 enabled"
# Kit dependencies: claude plugin update never installs a dependency a new version adds (ak-spec -> ak-git).
dp="$tmp/depplugin"
mkdir -p "$dp/.claude-plugin"
echo '{"name": "ak-core", "version": "0.10.0", "dependencies": ["ak-git@agent-kit", "ak-team@agent-kit"]}' >"$dp/.claude-plugin/plugin.json"
jq -n --arg p "$dp" '{plugins: {"ak-core@agent-kit": [{scope: "user", version: "0.10.0", installPath: $p}],
  "ak-team@agent-kit": [{scope: "user", version: "0.1.0", installPath: $p}]}}' >"$cfg/plugins/installed_plugins.json"
echo '{"autoCompactEnabled": false, "enabledPlugins": {"ak-team@agent-kit": false}}' >"$cfg/settings.json"
out="$(run)"
has "a dependency not installed is missing" "missing  kit dependencies — ak-core@agent-kit needs ak-git@agent-kit, not installed (a plugin update never adds a new dependency): claude plugin install ak-git@agent-kit"
has "a disabled dependency warns" "warn  kit dependencies — ak-core@agent-kit needs ak-team@agent-kit, which is disabled: claude plugin enable ak-team@agent-kit"
installed 0.10.0 "$kitp"
echo '{"autoCompactEnabled": false}' >"$cfg/settings.json"
out="$(run)"
has "no dependency gap is ok" "ok  kit dependencies — every dependency of the enabled agent-kit plugins is installed and enabled"
# Committed kit plugins: an @agent-kit plugin the committed .claude/settings.json enables must be one every machine's
# marketplace has: not in the catalog, or (the kit checkout's catalog) not named in its publish allowlist
# (a scripts/<folder>/public-paths.txt), warns.
echo '{"enabledPlugins": {"ak-core@agent-kit": true, "ak-gone@agent-kit": true, "ak-off@agent-kit": false}}' >"$proj/.claude/settings.json"
out="$(run)"
has "a committed plugin missing from the catalog warns" "warn  committed kit plugins — .claude/settings.json enables ak-gone@agent-kit, which the agent-kit marketplace catalog does not list"
mkdir -p "$mk/plugins/ak-priv/.claude-plugin" "$mk/scripts/pub"
echo '{"plugins": [{"name": "ak-core", "source": "./plugins/ak-core"}, {"name": "ak-priv", "source": "./plugins/ak-priv"}]}' >"$mk/.claude-plugin/marketplace.json"
printf '# allowlist\nplugins/ak-core/\n' >"$mk/scripts/pub/public-paths.txt"
echo '{"enabledPlugins": {"ak-core@agent-kit": true, "ak-priv@agent-kit": true}}' >"$proj/.claude/settings.json"
out="$(run)"
has "a committed private plugin warns" "warn  committed kit plugins — .claude/settings.json enables ak-priv@agent-kit, which is not in the publish allowlist (a private plugin)"
if grep -q 'enables ak-core@agent-kit' <<<"$out"; then fail=1; echo "FAIL a public plugin is named as private"; else echo "PASS a public plugin is not named"; fi
echo '{"enabledPlugins": {"ak-core@agent-kit": true}}' >"$proj/.claude/settings.json"
echo '{"enabledPlugins": {"ak-priv@agent-kit": true}}' >"$proj/.claude/settings.local.json"
out="$(run)"
has "a private plugin enabled only locally is ok" "ok  committed kit plugins — every @agent-kit plugin .claude/settings.json enables is in the public marketplace"
rm -rf "$proj/.claude/settings.json" "$proj/.claude/settings.local.json" "$mk/plugins/ak-priv" "$mk/scripts"
echo '{"plugins": [{"name": "ak-core", "source": "./plugins/ak-core"}]}' >"$mk/.claude-plugin/marketplace.json"

# Secret-shaped permissions.allow rules: file and count only, never the value; ordinary rules pass.
tok="ghp_$(head -c 400 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | head -c 36)"
has "no secret in allow rules is ok" "ok  no secrets in allow rules"
jq -n --arg t "$tok" '{permissions: {allow: ["Bash(npm test:*)", "Bash(export GITHUB_TOKEN=$(gh auth token))",
  ("Bash(curl -H \"Authorization: token " + $t + "\" https://api.github.com)"), "Bash(DB_PASSWORD=hunter2hunter2 make seed)"]}}' \
  >"$proj/.claude/settings.local.json"
out="$(run)"
has "secret-shaped allow rules warn with file and count" ".claude/settings.local.json: 2 permissions.allow rule(s) hold a secret-shaped string (value not shown)"
case "$out" in *"$tok"* | *hunter2*) fail=1; echo "FAIL the doctor printed a secret value" ;; *) echo "PASS no secret value printed" ;; esac
# One secret list: SECRET_RE in src/lib.ts; the doctor and the secret-notice hook carry no copy.
if copies=$(grep -rlF 'sk-ant-' "$KIT"/plugins/*/bin "$KIT"/plugins/*/hooks "$KIT"/plugins/*/src | grep -v '/src/lib\.ts$'); then
  fail=1; printf 'FAIL secret patterns copied outside src/lib.ts:\n%s\n' "$copies"
else echo "PASS secret patterns live only in src/lib.ts"; fi

# --json: the same lines as the text run, as one JSON array; also when jq is missing (escaped in bash).
text="$(run)"
js="$(run --json)"
if [ "$(jq -r '.[] | "\(.status)  \(.check) — \(.detail)"' <<<"$js" 2>&1)" = "$text" ]; then echo "PASS --json holds every text line"
else fail=1; printf 'FAIL --json differs from the text run:\n%s\n' "$js"; fi
mkdir -p "$tmp/nojq"
nojq="$(without "$tmp/nojq" jq)"
js="$(PATH="$nojq" run --json)"
if jq -e 'any(.[]; .status == "missing" and .check == "jq >= 1.6") and any(.[]; .check == "other checks")' <<<"$js" >/dev/null 2>&1
then echo "PASS --json without jq is valid JSON"; else fail=1; printf 'FAIL --json without jq:\n%s\n' "$js"; fi
rm -f "$proj/.claude/settings.local.json"

# ak-kit-update against a stub claude: check reports and installs nothing; update runs plugin update at user
# scope, prints the CHANGELOG sections above the installed version, then the doctor.
echo '{"name": "ak-core", "version": "0.10.0"}' >"$mk/plugins/ak-core/.claude-plugin/plugin.json"
installed 0.9.0 "$kitp"
mkdir -p "$tmp/stub" "$tmp/newcore"
printf '# Changelog\n\n## 0.10.0\n\n- new in ten\n\n## 0.9.1\n\n- fixed in nine-one\n\n## 0.9.0\n\n- already installed\n' >"$tmp/newcore/CHANGELOG.md"
cat >"$tmp/stub/claude" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/claude.log"
case "\$*" in
  "plugin marketplace update agent-kit") exit 0 ;;
  "plugin update ak-core@agent-kit --scope user")
    jq -n --arg p "$tmp/newcore" '{plugins: {"ak-core@agent-kit": [{scope: "user", version: "0.10.0", installPath: \$p}]}}' >"$cfg/plugins/installed_plugins.json" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$tmp/stub/claude"
upd() { (cd "$proj" && env -u CLAUDE_PLUGIN_ROOT PATH="$tmp/stub:$PATH" HOME="$tmp/home" CLAUDE_CONFIG_DIR="$cfg" \
  "$KIT/plugins/ak-discipline/bin/ak-kit-update" "$@" 2>&1); }
out="$(upd check)"
has "check names the plugin behind" "behind  ak-core@agent-kit 0.9.0 -> 0.10.0"
if grep -q '^plugin update' "$tmp/claude.log"; then fail=1; echo "FAIL check ran plugin update"; else echo "PASS check installs nothing"; fi
out="$(upd)"
has "update runs at user scope" "updated  ak-core@agent-kit 0.9.0 -> 0.10.0"
has "CHANGELOG range: the new version" "- new in ten"
has "CHANGELOG range: the version between" "- fixed in nine-one"
case "$out" in *"already installed"*) fail=1; echo "FAIL CHANGELOG range includes the installed version" ;; *) echo "PASS CHANGELOG range stops at the installed version" ;; esac
has "doctor runs after the update" "ok  kit plugins current — 1 enabled"
if grep -qx 'plugin update ak-core@agent-kit --scope user' "$tmp/claude.log"; then echo "PASS plugin update called at user scope"
else fail=1; echo "FAIL claude log: $(cat "$tmp/claude.log")"; fi
out="$(upd)"
has "nothing behind: says current" "kit-update: every enabled agent-kit plugin is current"
# facts (/kit-issue): one doctor run, the plugin list without installPath, non-ok lines, the ok count; home as ~.
cp "$proj/.agent-kit/config.json" "$tmp/config.saved" && echo '{"context": {"warnTokens": 600000}}' >"$proj/.agent-kit/config.json"
out="$(cd "$proj" && env -u CLAUDE_PLUGIN_ROOT PATH="$tmp/stub:$PATH" HOME="$tmp" CLAUDE_CONFIG_DIR="$cfg" \
  "$KIT/plugins/ak-discipline/bin/ak-kit-update" facts 2>&1)"
cp "$tmp/config.saved" "$proj/.agent-kit/config.json"
has "facts: current line" "kit-update: every enabled agent-kit plugin is current"
has "facts: non-ok doctor lines, home as ~" "would summarise first: add \"idleCompaction\": false to ~/profile-work/settings.json"
if grep -qE '^[0-9]+ ok lines$' <<<"$out" && ! grep -qF "$tmp" <<<"$out"; then echo "PASS facts: ok count, no home path"
else fail=1; printf 'FAIL facts:\n%s\n' "$out"; fi
# facts never names the project's GitHub repository (a public issue): the squash line's slug is masked.
git -C "$proj" remote add origin git@github.com:acme/widget.git
out="$(cd "$proj" && env -u CLAUDE_PLUGIN_ROOT AK_SQ=COMMIT_MESSAGES PATH="$tmp/stub:$tmp/ghbin:$PATH" HOME="$tmp" CLAUDE_CONFIG_DIR="$cfg" \
  "$KIT/plugins/ak-discipline/bin/ak-kit-update" facts 2>&1)"
if grep -qF 'squash merge message — <owner>/<repo> squash-merges' <<<"$out" && ! grep -qF 'acme/widget' <<<"$out"; then
  echo "PASS facts: origin repository shown as <owner>/<repo>"
else fail=1; printf 'FAIL facts slug:\n%s\n' "$out"; fi
git -C "$proj" remote remove origin
# facts on a self-hosted GitLab: neither the project path nor the host reaches the issue.
git -C "$proj" remote add origin git@gitlab.example.com:grp/proj.git
cp "$proj/.agent-kit/config.json" "$tmp/config.keep"
echo '{"git":{"forge":"gitlab"}}' >"$proj/.agent-kit/config.json"
out="$(cd "$proj" && env -u CLAUDE_PLUGIN_ROOT AK_GLAB_AUTH=1 PATH="$tmp/stub:$KIT/plugins/ak-git/bin:$tmp/glabbin:$PATH" HOME="$tmp" \
  CLAUDE_CONFIG_DIR="$cfg" "$KIT/plugins/ak-discipline/bin/ak-kit-update" facts 2>&1)"
if grep -qF 'glab auth' <<<"$out" && ! grep -qF 'grp/proj' <<<"$out" && ! grep -qF 'gitlab.example.com' <<<"$out"; then
  echo "PASS facts: a self-hosted GitLab project and host are masked"
else fail=1; printf 'FAIL facts gitlab mask:\n%s\n' "$out"; fi
cp "$tmp/config.keep" "$proj/.agent-kit/config.json"
git -C "$proj" remote remove origin
out="$(PATH="$tmp/stub:$nojq" upd check)"; rc=$?
if [ "$rc" = 1 ] && grep -q "jq is missing" <<<"$out"; then echo "PASS kit-update without jq: exit 1, never 'current'"
else fail=1; printf 'FAIL kit-update without jq (%s):\n%s\n' "$rc" "$out"; fi

# ak-switch against a stub claude: the list reads `claude plugin configure <id> --json` for each user-scope kit
# plugin whose manifest declares userConfig, names env overrides; a save goes through --values-stdin only.
mkdir -p "$tmp/guard/.claude-plugin" "$tmp/stub2"
cp "$KIT/plugins/ak-guard/.claude-plugin/plugin.json" "$tmp/guard/.claude-plugin/plugin.json"
jq -n --arg g "$tmp/guard" --arg c "$tmp/newcore" '{plugins: {
  "ak-guard@agent-kit": [{scope: "user", installPath: $g}], "ak-core@agent-kit": [{scope: "user", installPath: $c}]}}' \
  >"$cfg/plugins/installed_plugins.json"
jq '{pluginId: "ak-guard@agent-kit", schema: .userConfig, configured: ["hook_careful"],
  inputs: (.userConfig | map_values(.default | tostring) | .hook_careful = "false")}' \
  "$tmp/guard/.claude-plugin/plugin.json" >"$tmp/guard.json"
cat >"$tmp/stub2/claude" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/claude2.log"
case "\$*" in
  "plugin configure ak-guard@agent-kit --json") cat "$tmp/guard.json" ;;
  "plugin configure ak-guard@agent-kit --values-stdin") cat >>"$tmp/values.log"; echo "Configuration saved. Restart Claude Code to apply it." ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$tmp/stub2/claude"
sw() { (cd "$proj" && env -u CLAUDE_PLUGIN_ROOT -u HOOK_CAREFUL PATH="$tmp/stub2:$PATH" HOME="$tmp/home" CLAUDE_CONFIG_DIR="$cfg" \
  "$KIT/plugins/ak-discipline/bin/ak-switch" "$@" 2>&1); }
out="$(sw)"
has "switch list: a value you set reads user" "hook_careful                   off  user     Careful destructive commands (ak-guard)"
has "switch list: an unset option reads its default" "hook_secret_notice             on   default  Secret notice on Bash output (ak-guard)"
has "switch list: names /config as the menu" "Change: /config"
if grep -q 'ak-core' "$tmp/claude2.log"; then fail=1; echo "FAIL switch list asked claude about a plugin without userConfig"
else echo "PASS switch list skips plugins without userConfig"; fi
out="$(run)"
has "hook switches: no override is ok" "ok  hook switches — no HOOK_* settings env value overrides a kit switch option"
echo '{"env": {"HOOK_CAREFUL": "on"}}' >"$proj/.claude/settings.json"
out="$(sw)"
has "switch list: a settings env value is named as the override" "  overridden: HOOK_CAREFUL=on in .claude/settings.json env"
out="$(run)"
has "hook switches: the doctor names the env override" "warn  hook switches — switch hook_careful overridden by HOOK_CAREFUL=on in .claude/settings.json env"
out="$(sw hook_careful off)"
has "switch save: says when it applies and names the override" "hook_careful: off for every project (ak-guard@agent-kit). Applies after /reload-plugins or in the next session."
has "switch save: names the env value that still wins" "Note: HOOK_CAREFUL=on in .claude/settings.json env wins over this"
if [ "$(cat "$tmp/values.log" 2>/dev/null)" = '{"hook_careful":"false"}' ]; then echo "PASS switch save writes through --values-stdin"
else fail=1; echo "FAIL switch save sent: $(cat "$tmp/values.log" 2>/dev/null)"; fi
rm -f "$proj/.claude/settings.json" "$tmp/values.log"
out="$(sw hook_nope on)"
has "switch save: an unknown id is refused" "ak-switch: no installed agent-kit plugin has the switch 'hook_nope'"
out="$(sw hook_careful maybe)"
has "switch save: a value other than on|off is refused" "usage: ak-switch [<id> on|off]"
if [ -e "$tmp/values.log" ]; then fail=1; echo "FAIL a refused switch call still saved"; else echo "PASS refused switch calls save nothing"; fi

# ak-init-apply: settings absent (created), present with a project false value (merged, the project's value
# wins), invalid (stopped, exit 2, file byte for byte the same); .gitignore lines appended once.
ia() { (cd "$ip" && "$KIT/plugins/ak-discipline/bin/ak-init-apply" "$@" 2>&1); }
ip="$tmp/initproj"
git init -q "$ip"
printf 'node_modules/' >"$ip/.gitignore" # no final newline
out="$(ia --bundles ak-spec)"; rc=$?
has "init-apply: gitignore entry appended" "merged .gitignore +.agent-kit/config.local.json"
has "init-apply: settings created" "created .claude/settings.json"
has "init-apply: archive deny rule" "merged .claude/settings.json permissions.deny +Read(/docs/archive/**)"
has "init-apply: archive .ignore" "created docs/archive/.ignore"
has "init-apply: worktrees folder ignored" "merged .gitignore +.claude/worktrees/"
if [ "$rc" = 0 ] && [ "$(head -n2 "$ip/.gitignore")" = "$(printf 'node_modules/\n.agent-kit/config.local.json')" ] &&
  jq -e '.enabledPlugins == {"ak-core@agent-kit": true, "ak-spec@agent-kit": true, "ak-team@agent-kit": true}
    and .env.CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS == "1" and .attribution == {commit: "", pr: "", sessionUrl: false}' \
    "$ip/.claude/settings.json" >/dev/null; then echo "PASS init-apply: fresh project files"
else fail=1; printf 'FAIL init-apply fresh (%s):\n%s\n%s\n' "$rc" "$(cat "$ip/.gitignore")" "$(cat "$ip/.claude/settings.json")"; fi
if [ "$(cat "$ip/CLAUDE.md")" = "$(printf '%s\n' '## agent-kit context imports' '' @.agent-kit/product.md @.agent-kit/stack.md)" ]; then
  echo "PASS init-apply: CLAUDE.md created with the imports, no constitution line without the file"
else fail=1; printf 'FAIL init-apply CLAUDE.md:\n%s\n' "$(cat "$ip/CLAUDE.md")"; fi
out="$(ia --bundles ak-spec)"
has "init-apply: re-run skips the CLAUDE.md imports" "skipped CLAUDE.md context imports (present)"
has "init-apply: re-run skips the gitignore entry" "skipped .gitignore .agent-kit/config.local.json (already ignored)"
has "init-apply: re-run skips the deny rule" "skipped .claude/settings.json permissions.deny Read(/docs/archive/**) (present)"
if [ "$(grep -c 'config.local.json' "$ip/.gitignore")" = 1 ]; then echo "PASS init-apply: gitignore line added once"
else fail=1; echo "FAIL init-apply: gitignore line duplicated"; fi
# An existing CLAUDE.md keeps its text; a constitution created later goes inside the block, once.
printf '# Mine\nkeep me' >"$ip/CLAUDE.md" && chmod 644 "$ip/CLAUDE.md" # no final newline
out="$(ia --bundles "")"
has "init-apply: imports appended to an existing CLAUDE.md" "merged CLAUDE.md context imports +@.agent-kit/product.md @.agent-kit/stack.md"
mkdir -p "$ip/docs" && echo '# C' >"$ip/docs/constitution.md"
out="$(ia --bundles "")"
has "init-apply: constitution line added once the file exists" "merged CLAUDE.md context imports +@docs/constitution.md"
out="$(ia --bundles "")"
if [ "$(head -n2 "$ip/CLAUDE.md")" = "$(printf '# Mine\nkeep me')" ] && [ "$(tail -n5 "$ip/CLAUDE.md")" = "$(printf '%s\n' '## agent-kit context imports' '' @docs/constitution.md @.agent-kit/product.md @.agent-kit/stack.md)" ] &&
  [ -n "$(find "$ip/CLAUDE.md" -perm 644)" ] &&
  [ "$(grep -c '^@' "$ip/CLAUDE.md")" = 3 ] && [ "$(grep -c '^## agent-kit context imports$' "$ip/CLAUDE.md")" = 1 ]; then
  echo "PASS init-apply: CLAUDE.md text kept, block once, constitution inside it, file mode kept"
else fail=1; printf 'FAIL init-apply CLAUDE.md merge:\n%s\n' "$(cat "$ip/CLAUDE.md")"; fi
echo '{"enabledPlugins": {"ak-team@agent-kit": false}, "attribution": {"commit": "x"}, "model": "opus"}' >"$ip/.claude/settings.json"
chmod 644 "$ip/.claude/settings.json"
out="$(ia --bundles ak-team)"
if [ -n "$(find "$ip/.claude/settings.json" -perm 644)" ]; then echo "PASS init-apply: settings.json keeps its file mode"
else fail=1; echo "FAIL init-apply: settings.json mode $(stat -c %a "$ip/.claude/settings.json" 2>/dev/null || stat -f %Lp "$ip/.claude/settings.json")"; fi
has "init-apply: merged names added keys and the kept false" "merged .claude/settings.json (added: enabledPlugins.ak-core@agent-kit, env.CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS); kept false, the project's value: ak-team@agent-kit"
has "init-apply: attribution replaced, old value shown" 'merged .claude/settings.json attribution {"commit":"","pr":"","sessionUrl":false} (was {"commit":"x"})'
if jq -e '.enabledPlugins["ak-team@agent-kit"] == false and .model == "opus"' "$ip/.claude/settings.json" >/dev/null; then echo "PASS init-apply: existing values win"
else fail=1; printf 'FAIL init-apply merge:\n%s\n' "$(cat "$ip/.claude/settings.json")"; fi
printf '{"enabledPlugins": ' >"$ip/.claude/settings.json"
cp "$ip/.claude/settings.json" "$tmp/invalid.json"
out="$(ia --bundles "")"; rc=$?
has "init-apply: invalid settings stop" "stopped .claude/settings.json is not a valid JSON object"
if [ "$rc" = 2 ] && cmp -s "$ip/.claude/settings.json" "$tmp/invalid.json" && ! compgen -G "$ip/.claude/settings.json.*" >/dev/null; then
  echo "PASS init-apply: invalid settings untouched, exit 2, no temp file"
else fail=1; echo "FAIL init-apply invalid: rc=$rc $(ls "$ip/.claude")"; fi
out="$(ia --bundles ak-nope)"; rc=$?
if [ "$rc" = 2 ]; then has "init-apply: unknown bundle refused" "unknown bundle 'ak-nope'"; else fail=1; echo "FAIL init-apply unknown bundle: rc=$rc"; fi

# ak-init-apply: .claude/worktrees/ ignored once; --print-branches proposes the branch strategy from origin;
# --branches writes the confirmed one into config.json only when it has none.
out="$(ia --bundles "")"
has "init-apply: worktrees folder already ignored" "skipped .gitignore .claude/worktrees/ (already ignored)"
if [ "$(grep -cxF .claude/worktrees/ "$ip/.gitignore")" = 1 ]; then echo "PASS init-apply: worktrees folder ignored once"
else fail=1; printf 'FAIL init-apply worktrees ignore:\n%s\n' "$(cat "$ip/.gitignore")"; fi
out="$(ia --bundles "" --branches develop)"
has "init-apply: no config.json, no branchStrategy" "skipped .agent-kit/config.json branchStrategy (no .agent-kit/config.json)"
bp="$tmp/branchproj"
git init -q -b develop "$bp" && git -C "$bp" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
mkdir -p "$bp/.agent-kit" && echo '{"protectedBranches": ["main", "develop"]}' >"$bp/.agent-kit/config.json"
bia() { (cd "$bp" && "$KIT/plugins/ak-discipline/bin/ak-init-apply" "$@" 2>&1); }
out="$(bia --print-branches)"
if [ "$out" = "$(printf 'development -\nproduction -')" ]; then echo "PASS init-apply: no origin, nothing proposed"
else fail=1; printf 'FAIL init-apply --print-branches without origin:\n%s\n' "$out"; fi
for b in main develop; do git -C "$bp" update-ref "refs/remotes/origin/$b" HEAD; done
git -C "$bp" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop
out="$(bia --print-branches)"
if [ "$out" = "$(printf 'development develop\nproduction main')" ]; then echo "PASS init-apply: origin/HEAD develop proposed, main as production"
else fail=1; printf 'FAIL init-apply --print-branches develop:\n%s\n' "$out"; fi
out="$(run_in "$bp")"
has "doctor: no branchStrategy, protectedBranches names another branch first" "warn  working branch — no branchStrategy.development: the kit takes develop (origin/HEAD), but protectedBranches names main first"
out="$(bia --bundles "" --branches 'bad..name')"; rc=$?
if [ "$rc" = 2 ]; then has "init-apply: an invalid branch name is refused" "invalid branch 'bad..name'"; else fail=1; echo "FAIL init-apply bad branch: rc=$rc"; fi
out="$(bia --bundles "" --branches develop,main)"
has "init-apply: the confirmed branch strategy is written" 'merged .agent-kit/config.json branchStrategy {"development":"develop","production":"main"}'
if jq -e '.branchStrategy == {development: "develop", production: "main"} and .protectedBranches == ["main", "develop"]' "$bp/.agent-kit/config.json" >/dev/null; then
  echo "PASS init-apply: branchStrategy written, other keys kept"
else fail=1; printf 'FAIL init-apply branchStrategy:\n%s\n' "$(cat "$bp/.agent-kit/config.json")"; fi
out="$(bia --bundles "" --branches main)"
has "init-apply: branchStrategy present is kept" "skipped .agent-kit/config.json branchStrategy (present)"
out="$(run_in "$bp")"
has "doctor: branchStrategy.development set is ok" "ok  working branch — develop (branchStrategy.development)"
git -C "$bp" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
out="$(bia --print-branches)"
if [ "$out" = "$(printf 'development main\nproduction -')" ]; then echo "PASS init-apply: origin/HEAD main, no separate production"
else fail=1; printf 'FAIL init-apply --print-branches main:\n%s\n' "$out"; fi
# a clone without origin/HEAD: the remote's HEAD (git ls-remote --symref) is the proposal
git init -q --bare -b develop "$tmp/branchorigin.git" && git -C "$bp" remote add origin "$tmp/branchorigin.git" &&
  git -C "$bp" push -q origin develop develop:main && git -C "$bp" symbolic-ref -d refs/remotes/origin/HEAD
out="$(bia --print-branches)"
if [ "$out" = "$(printf 'development develop\nproduction main')" ]; then echo "PASS init-apply: no origin/HEAD, the remote's HEAD proposed"
else fail=1; printf 'FAIL init-apply --print-branches via ls-remote:\n%s\n' "$out"; fi
# Git Bash: the hooks call jq -b (a native jq.exe writes CRLF without it); a jq that rejects -b is missing.
mkdir -p "$tmp/win"
printf '#!/bin/sh\necho MINGW64_NT-10.0-19045\n' >"$tmp/win/uname"
printf '#!/bin/sh\n[ "$1" = -b ] && { echo "jq: Unknown option -b" >&2; exit 2; }\nexec %q "$@"\n' "$(type -P jq)" >"$tmp/win/jq"
chmod +x "$tmp/win/uname" "$tmp/win/jq"
out="$(OSTYPE=msys PATH="$tmp/win:$PATH" run --tools)"
has "windows: a jq without -b is missing" "missing  jq >= 1.6 — jq-"
has "windows: the -b line names jq 1.7" "rejects -b (--binary)"
rm "$tmp/win/jq"
out="$(OSTYPE=msys PATH="$tmp/win:$PATH" run --tools)"
has "windows: a jq with -b is ok" "ok  jq >= 1.6"

# bash: the bash on PATH is what #!/usr/bin/env bash runs, so the doctor checks it, not the bash running it;
# the WSL launcher stubs note only the version probe (scripts the doctor runs, such as ak-forge, start it via env bash).
rb() { (cd "$proj" && env -u CLAUDE_PLUGIN_ROOT HOME="$tmp/home" CLAUDE_CONFIG_DIR="$cfg" "$@" "$BASH" "$DOCTOR" --tools 2>&1); }
mkdir -p "$tmp/oldbash" "$tmp/wsl/Windows/System32" "$tmp/wslapps/WindowsApps"
printf '#!/bin/sh\necho "3 2 3.2.57(1)-release"\n' >"$tmp/oldbash/bash"
printf '#!/bin/sh\ncase "$*" in *BASH_VERSINFO*) echo ran >"%s/wsl.ran" ;; esac\n' "$tmp" | tee "$tmp/wsl/Windows/System32/bash.exe" >"$tmp/wslapps/WindowsApps/bash.exe"
chmod +x "$tmp/oldbash/bash" "$tmp/wsl/Windows/System32/bash.exe" "$tmp/wslapps/WindowsApps/bash.exe"
ln -s bash.exe "$tmp/wsl/Windows/System32/bash" && ln -s bash.exe "$tmp/wslapps/WindowsApps/bash"
out="$(rb env PATH="$tmp/oldbash:$PATH")"
has "bash: an old bash first on PATH is missing" "missing  bash >= 4.4 — $tmp/oldbash/bash is bash 3.2.57(1)-release, too old"
out="$(rb env PATH="$tmp/win:$tmp/oldbash:$PATH")"
has "bash: the Git Bash fix on Windows" "install or update Git for Windows (gitforwindows.org) and start Claude Code from Git Bash"
mkdir -p "$tmp/mac" && printf '#!/bin/sh\necho Darwin\n' >"$tmp/mac/uname" && chmod +x "$tmp/mac/uname"
out="$(rb env PATH="$tmp/mac:$tmp/oldbash:$PATH")"
has "bash: the Homebrew fix on macOS" "brew install bash, then put Homebrew first on PATH"
out="$(rb env PATH="$tmp/wsl/Windows/System32:$PATH")"
has "bash: the System32 WSL launcher on PATH is missing" "missing  bash >= 4.4 — the bash on PATH is the WSL launcher ($tmp/wsl/Windows/System32/bash)"
out="$(rb env PATH="$tmp/wslapps/WindowsApps:$PATH")"
has "bash: the WindowsApps WSL launcher on PATH is missing" "the bash on PATH is the WSL launcher ($tmp/wslapps/WindowsApps/bash)"
out="$(rb env CLAUDE_CODE_GIT_BASH_PATH="$tmp/wsl/Windows/System32/bash.exe")"
has "bash: CLAUDE_CODE_GIT_BASH_PATH at the WSL launcher is missing" "CLAUDE_CODE_GIT_BASH_PATH is the WSL launcher"
out="$(rb env CLAUDE_CODE_GIT_BASH_PATH="$tmp/nope/bash.exe")"
has "bash: CLAUDE_CODE_GIT_BASH_PATH naming no file is missing" "CLAUDE_CODE_GIT_BASH_PATH names no file"
if [ -e "$tmp/wsl.ran" ]; then fail=1; echo "FAIL bash: the version check ran the WSL launcher"; else echo "PASS bash: the version check never runs the WSL launcher"; fi
out="$(rb env)"
has "bash: a current bash on PATH is ok with its path" "ok  bash >= 4.4 — bash $(bash -c 'echo "$BASH_VERSION"') ($(type -P bash))"

# --tools: only the required-tool lines, in text and --json.
tools="bash >= 4.4|git present|perl present|readlink -f works|gh present|ripgrep present|python3 present|Node.js >= 24|jq >= 1.6"
out="$(run --tools)"
if [ "$(sed -E 's/^[a-z]+  (.*) — .*/\1/' <<<"$out" | paste -sd'|' -)" = "$tools" ]; then echo "PASS --tools prints the 9 tool lines only"
else fail=1; printf 'FAIL --tools:\n%s\n' "$out"; fi
js="$(run --tools --json)"
if [ "$(jq -r '[.[].check] | join("|")' <<<"$js" 2>/dev/null)" = "$tools" ]; then echo "PASS --tools --json is the same 9 checks"
else fail=1; printf 'FAIL --tools --json:\n%s\n' "$js"; fi

# python3: the Windows Store alias (prints a hint, exits non-zero) is not Python 3.
mkdir -p "$tmp/pystub" && printf '#!/bin/sh\necho "Python was not found; run without arguments to install from the Microsoft Store"\nexit 9\n' >"$tmp/pystub/python3" &&
  chmod +x "$tmp/pystub/python3"
out="$(cd "$proj" && PATH="$tmp/linux:$tmp/pystub:$PATH" bash "$DOCTOR" --tools 2>&1)"
has "python3: the Store alias warns with the install line" "warn  python3 present — /reflect and /context-audit run Python 3 scripts: sudo apt install python3"

# A kit companion with an update available still says to vet: the doctor cannot map a version to the vetted ref.
jq -n '{plugins: {"ponytail@ponytail": [{scope: "user", version: "1.0.0", installPath: "/nonexistent"}]}}' >"$cfg/plugins/installed_plugins.json"
mkdir -p "$cfg/plugins/marketplaces/ponytail/.claude-plugin"
echo '{"plugins": [{"name": "ponytail", "version": "1.1.0"}]}' >"$cfg/plugins/marketplaces/ponytail/.claude-plugin/marketplace.json"
echo '{"enabledPlugins": {"ponytail@ponytail": true}}' >"$cfg/settings.json"
out="$(run)"
has "companion update says to vet" "warn  companion:ponytail — update available (1.0.0 -> 1.1.0): claude plugin marketplace update ponytail; claude plugin update ponytail@ponytail (vet before installing: the new version may be past the vetted ref)"

# Node.js >= 24: the hooks run on it; missing or older is a missing line with the OS install hint
nonode="$(without "$tmp/nonode" node)"
out="$(PATH="$tmp/linux:$nonode" run --tools)"
has "node absent: missing with the install hint" "missing  Node.js >= 24 — install Node.js 24 or later (install Node.js 24 from your distro or NodeSource, or nodejs.org / nvm (nvm install 24)); the agent-kit hooks run on it"
mkdir -p "$tmp/oldnode" && printf '#!/bin/sh\necho v22.11.0\n' >"$tmp/oldnode/node" && chmod +x "$tmp/oldnode/node"
out="$(PATH="$tmp/oldnode:$nonode" run --tools)"
has "node 22: missing, too old" "missing  Node.js >= 24 — v22.11.0 is too old"
out="$(run --tools)"
has "node 24+: ok" "ok  Node.js >= 24 — v"

[ "$fail" = 0 ] && echo "doctor: all checks passed"
exit "$fail"
