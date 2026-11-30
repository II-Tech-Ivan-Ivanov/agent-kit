#!/usr/bin/env bash
# Self-test toys' library: a frozen copy of the bash hook library (the plugins use src/lib.ts). Fails open without jq;
# ask()/deny() emit a PreToolUse decision (reason via stdin: an argv string over 128 KB fails with E2BIG);
# ak_config reads .agent-kit/config.json (+ config.local.json merged over: objects deep-merge,
# arrays/scalars replace) walking up from a start dir — absent = empty.

command -v jq >/dev/null || { echo "[agent-kit hook] jq missing — hook disabled" >&2; exit 0; }
# Git Bash: a native jq.exe writes CRLF unless given -b (--binary), so each $(jq -r …) would end in \r.
# A jq that rejects -b (an MSYS2-built 1.6; Windows builds and every 1.7+ take it) is an ak-doctor missing line.
case "${OSTYPE:-}" in msys* | cygwin*) jq() { command jq -b "$@"; } ;; esac

# Per-user switches (plugin userConfig): option hook_x reaches hooks as CLAUDE_PLUGIN_OPTION_HOOK_X=true|false
# and fills HOOK_X with on|off unless HOOK_X is already set (the settings env block wins).
for _o in $(compgen -e CLAUDE_PLUGIN_OPTION_HOOK_); do
  _n="${_o#CLAUDE_PLUGIN_OPTION_}"
  [ -n "${!_n:-}" ] && continue
  case "${!_o}" in true) printf -v "$_n" on ;; false) printf -v "$_n" off ;; esac
done

ask() {
  printf '%s' "$1" | jq -Rs '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: .}}'
  exit 0
}

deny() {
  printf '%s' "$1" | jq -Rs '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
  exit 0
}

# ak_normpath <path>: payload path for pattern matching — backslashes to slashes, drive letter to
# Git Bash form (C:\x -> /c/x), so Windows payloads match the Unix-shaped patterns in hooks.
ak_normpath() {
  local p="${1//\\//}"
  case "$p" in
    [A-Za-z]:/*) p="/$(printf '%s' "${p%%:*}" | tr '[:upper:]' '[:lower:]')${p#?:}" ;;
  esac
  printf '%s' "$p"
}

# ak_config_dir <start-dir>: print the dir holding .agent-kit/config.json, walking up; rc 1 if none.
ak_config_dir() {
  local d="${1:-$PWD}"
  d="$(cd "$d" 2>/dev/null && pwd)" || return 1
  while :; do
    [ -f "$d/.agent-kit/config.json" ] && { printf '%s' "$d"; return 0; }
    [ "$d" = "/" ] && return 1
    d="$(dirname "$d")"
  done
}

# ak_config <jq-filter> [start-dir]: raw value(s), one per line for arrays. Absent config, absent key,
# invalid JSON or a false value all print nothing — callers must treat empty as "feature off".
ak_config() {
  local filter="$1" start="${2:-$PWD}" dir base local_f
  dir="$(ak_config_dir "$start")" || return 0
  base="$dir/.agent-kit/config.json"
  local_f="$dir/.agent-kit/config.local.json"
  if [ -f "$local_f" ]; then
    jq -rs "(.[0] // {}) * (.[1] // {}) | ($filter) // empty" "$base" "$local_f" 2>/dev/null || true
  else
    jq -r "($filter) // empty" "$base" 2>/dev/null || true
  fi
}

# ak_branch_match <branch> <patterns>: rc 0 when the branch matches one of the newline-separated patterns
# (protectedBranches entries). An entry holding * ? or [ is a bash glob whose * and ? match / too
# (release/* covers release/1.2/rc); any other entry is an exact name. Empty never matches.
ak_branch_match() {
  local p
  [ -n "$1" ] || return 1
  while IFS= read -r p; do
    # shellcheck disable=SC2053 # unquoted right side: the entry is a glob
    case "$p" in "") ;; *[*?[]*) [[ $1 == $p ]] && return 0 ;; *) [ "$1" = "$p" ] && return 0 ;; esac
  done <<<"$2"
  return 1
}

# AK_DEV_FALLBACK: ak_config filter for the development branch fallback after branchStrategy.development and origin/HEAD:
# the first protectedBranches entry that names a branch (a glob entry names none).
# shellcheck disable=SC2034 # read by the bins that source this file
AK_DEV_FALLBACK='first(.protectedBranches[]? | strings | select(test("[*?\\[]") | not))'

# ak_secret_file <path>: rc 0 when the path marks a secret (.env.example and *.pub do not).
ak_secret_file() {
  case "$1" in */.aws/credentials | */.kube/config | */.docker/config.json) return 0 ;; esac
  case "${1##*/}" in
    .env.example | *.pub) return 1 ;;
    .env | .env.* | *.pem | *.key | .netrc | .pgpass | credentials.json | client_secret*.json) return 0 ;;
    .npmrc | .pypirc | .git-credentials) return 0 ;;
    id_rsa* | id_dsa* | id_ecdsa* | id_ed25519*) return 0 ;;
  esac
  return 1
}

# Secret shapes (Anthropic, OpenAI, GitHub, AWS, Slack, Google, Supabase keys, JWTs, PEM private-key
# headers, bearer tokens, password=-style assignments; not switch values on/off/true/false, and an
# HTML tag ends the value) for jq test() (Oniguruma, so no grep -P on macOS).
# The one list: ak-doctor's allow-rule check (ak-discipline); src/lib.ts SECRET_RE (the secret-notice hook) is its JavaScript twin.
# shellcheck disable=SC2034 # used by the scripts that source this file
AK_SECRET_RE='sk-ant-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9]{32,}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|sbp_[a-f0-9]{40}|eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY|[Bb]earer [A-Za-z0-9._~+/-]{20,}|(?i:api[_-]?key|token|secret|passw(or)?d)[A-Za-z0-9_]*=(?!(?i:on|off|true|false)\b)[^][[:space:]$"\x27`*()/.<{][^][[:space:]"\x27`*()<>]{7,}'

# ak_abspath <path> <cwd>: a shell path as an absolute, normalised path (~ and $HOME expanded).
ak_abspath() {
  local p="$1"
  # shellcheck disable=SC2088,SC2016 # the literal "~/" and "$HOME/" a command line carries
  case "$p" in "~/"* | '$HOME/'* | '${HOME}/'*) p="$HOME/${p#*/}" ;; esac
  p="$(ak_normpath "$p")"
  case "$p" in /*) ;; *) p="${2%/}/$p" ;; esac
  printf '%s' "$p"
}

# ak_bash_src <command>: the command without heredoc bodies (data, unless fed to a shell: `bash -e <<EOF`,
# `cat <<EOF | sh`).
ak_bash_src() {
  printf '%s\n' "$1" | awk '
    body { l = $0; if (dash) sub(/^\t+/, "", l); if (l == tag) { body = 0; next } }
    body { next }
    match($0, /<<-?[ ]*["\x27]?[A-Za-z_][A-Za-z0-9_]*/) {
      tag = substr($0, RSTART, RLENGTH); dash = (substr(tag, 1, 3) == "<<-"); sub(/^<<-?[ ]*["\x27]?/, "", tag)
      if ($0 !~ /(^|[;&|(][ ]*)(bash|sh|zsh)([ ]+-[A-Za-z]+)*[ ]+<</ && $0 !~ /\|[ ]*(bash|sh|zsh)([ ]|$)/) body = 1
    }
    { print }'
}

# ak_bash_lines <src>: one simple command per line, "<dir><TAB><words>". Quotes, \ and # comments are
# read as the shell reads them: a quoted part keeps its text when it holds no shell syntax (a space
# becomes \003), else it is @Q@ (data); a $(...) or `...` in a word is @CS@ (its commands get lines
# of their own). Words expand ~, $HOME, $TMPDIR and NAME=value set earlier on the line (unknown ones
# stay as written); NAME=$(mktemp ...) and NAME=$(cd "$(mktemp ...)" && pwd) are @TMP@, a fresh temp
# dir. <dir> is where the command runs: "" (the session dir) until a plain `cd <dir>` at the start,
# after ;, && or a newline; ( ... ) and $(...) restore it. Any other cd (after || or |, behind &, in a
# then/else/do body, pushd/popd, an unknown dir) makes it \002, unknown; so does the end of an &&-chain
# whose cd came after a test (test, [, false, grep, which, ( ... ), NAME=$(...); the cd may not have run).
# shortcut: honest accidents only; a cd that fails, functions, loops and eval are not modeled.
ak_bash_lines() {
  printf '%s\n' "$1" \
    | sed -E 's/([A-Za-z_][A-Za-z0-9_]*)="?\$\((cd "?\$\()?mktemp[^)]*\)("? *&& *pwd( -P)?\))?"?/\1=@TMP@/g' \
    | tr '\n' '\001' | awk -v sq="'" -v home="$HOME" -v tmp="${TMPDIR:-}" -v U=$'\002' '
      function qw(q) { if (q !~ /^[A-Za-z0-9_.\/@%+=:,${} -]*$/) return "@Q@"; gsub(/ /, "\003", q); return q }
      function ex(w,   nm) {
        if (w ~ /^~(\/|$)/) w = home substr(w, 2)
        while (match(w, /\$\{[A-Za-z_][A-Za-z0-9_]*\}|\$[A-Za-z_][A-Za-z0-9_]*/)) {
          nm = substr(w, RSTART, RLENGTH); gsub(/[${}]/, "", nm)
          if (!(nm in v)) return w
          w = substr(w, 1, RSTART - 1) v[nm] substr(w, RSTART + RLENGTH)
        }
        return w
      }
      function endw() { if (inw) t[++n] = w; w = ""; inw = 0 }
      # endc <sep>: the simple command t[1..n] ends at <sep>: set its variables and dir, print it.
      function endc(sep,   j, k, nm, val, b, l) {
        endw()
        if (n) {
          j = (t[1] ~ /^(export|local|declare|readonly|typeset)$/) ? 2 : 1
          for (k = j; k <= n && t[k] ~ /^[A-Za-z_][A-Za-z0-9_]*=/; k++) ;
          if (k > n) for (k = j; k <= n; k++) {
            nm = t[k]; sub(/=.*/, "", nm); val = ex(substr(t[k], length(nm) + 2))
            if (val ~ /[$`]|@Q@|@CS@/) delete v[nm]; else v[nm] = val
          }
          b = (prev !~ /^(;|&&|\()$/)
          for (k = 1; k < n && t[k] ~ /^([A-Za-z_][A-Za-z0-9_]*=.*|then|do|else|elif|if|while|until|[{}!])$/; k++) if (t[k] !~ /=|^(if|[{}])$/) b = 1
          l = ex(t[1]); for (j = 2; j <= n; j++) l = l " " ex(t[j])
          if (t[1] == "!" || t[k] ~ /^(test|\[\[?|false|e?f?grep|rg|command|type|which|hash)$/ || prev ~ /^(\|\|?|&)$/ || l ~ /^([^ ]+=[^ ]* )*[A-Za-z_][A-Za-z0-9_]*=[^ ]*@CS@/) cnd = 1
          if (t[k] == "cd") {
            val = ex(t[n])
            if (b || k != n - 1 || val ~ /^-|[$`]|@Q@|@CS@/) dir = U
            else { if (val ~ /^(\/|@TMP@)/ || dir == "") dir = val; else if (dir != U) dir = dir "/" val; if (cnd) pend = 1 }
          } else if (t[k] ~ /^(pushd|popd)$/) dir = U
          print dir "\t" l
        }
        # The &&-chain ends: a cd in it behind a test (test, [, grep, ...) may not have run.
        if (sep !~ /^(&&|\()$/ && (n || prev != "&&")) { if (pend) dir = U; pend = cnd = 0 }
        if (n || sep == "(" || prev == ")") prev = sep
        n = 0
      }
      # push <subst>: a ( ... ) subshell, or with <subst> a $(...) inside the word being read.
      function push(cs,   k) {
        dep++; ds[dep] = cs; sd[dep] = dir
        if (!cs) { endc("("); return }
        sw[dep] = w; sn[dep] = n; sp[dep] = prev; for (k = 1; k <= n; k++) sv[dep, k] = t[k]
        n = 0; w = ""; inw = 0; prev = "("
      }
      function pop(   k) {
        endc(";"); if (!dep) return
        dir = sd[dep]; if (!ds[dep]) { prev = ")"; cnd = 1 }
        if (ds[dep]) { n = sn[dep]; for (k = 1; k <= n; k++) t[k] = sv[dep, k]; w = sw[dep] "@CS@"; inw = 1; prev = sp[dep] }
        dep--
      }
      BEGIN { v["HOME"] = home; if (tmp != "") v["TMPDIR"] = tmp; prev = ";"; dir = "" }
      {
        s = $0; L = length(s)
        for (i = 1; i <= L; i++) {
          c = substr(s, i, 1); c2 = substr(s, i + 1, 1)
          if (c == "\\") { i++; if (c2 != "\001") { w = w (c2 ~ /[A-Za-z0-9_.\/@%+=:,-]/ ? c2 : c2 == " " ? "\003" : "@Q@"); inw = 1 } continue }
          if (c == sq) { j = index(substr(s, i + 1), sq); if (!j) j = L - i + 1; w = w qw(substr(s, i + 1, j - 1)); i += j; inw = 1; continue }
          if (c == "\"") {
            for (j = i + 1; j <= L && substr(s, j, 1) != "\""; j++) if (substr(s, j, 1) == "\\") j++
            w = w qw(substr(s, i + 1, j - i - 1)); i = j; inw = 1; continue
          }
          if (c == "#" && !inw) { while (i < L && substr(s, i + 1, 1) != "\001") i++; continue }
          if (c == " " || c == "\t") { endw(); continue }
          if ((c == "<" || c == ">") && c2 == "(") { i++; push(1); continue }
          if (c == "<" || c == ">" || (c == "&" && c2 == ">")) {
            if (w ~ /^[0-9]+$/) inw = 0
            endw(); while (substr(s, i + 1, 1) ~ /[<>|]/) i++
            if (c != "&" && substr(s, i + 1, 1) == "&") { i++; while (substr(s, i + 1, 1) ~ /[0-9-]/) i++; continue }
            t[++n] = (c == "<") ? "<" : ">"; continue
          }
          if (c == "(") { if (inw && w ~ /\$$/) { w = substr(w, 1, length(w) - 1); push(1) } else push(0); continue }
          if (c == ")") { pop(); continue }
          if (c == "`") { if (bq[dep]) { bq[dep] = 0; pop() } else { push(1); bq[dep] = 1 } continue }
          if (c == ";" || c == "&" || c == "|" || c == "\001") {
            if (c2 == c && c != "\001") { c = c c; i++ } else if (c == "|" && c2 == "&") i++
            endc(c == "\001" ? ";" : c); continue
          }
          w = w c; inw = 1
        }
        endc(";")
      }'
}

# ak_bash_paths <src>: "w<TAB>path" / "r<TAB>path" for paths a command writes (>, >>, tee, sed -i,
# cp/mv/install target) or reads (<, cat, head, source, grep, cp source, ...), resolved by
# ak_bash_lines: absolute, @TMP@/..., or relative to the session dir (also when the dir is unknown).
ak_bash_paths() {
  ak_bash_lines "$1" | awk -F'\t' -v U=$'\002' '
      function out(k, p) {
        if (p == "" || p ~ /^-/) return
        if (p !~ /^(\/|@TMP@)/ && $1 != "" && $1 != U) p = $1 "/" p
        gsub(/\003/, " ", p); print k "\t" p
      }
      {
        nt = split($2, t, / /); cmd = ""; n = 0; inplace = 0
        for (i = 1; i <= nt; i++) {
          w = t[i]
          if (w == "") continue
          if (w == ">") { if (i < nt) out("w", t[++i]); continue }
          if (w == "<") { if (i < nt) out("r", t[++i]); continue }
          if (cmd == "") {
            if (w ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || w ~ /^(sudo|command|env|exec|time|nohup|then|do|else|if|while|until|[{}!])$/) continue
            cmd = w; sub(/.*\//, "", cmd); continue
          }
          if (w ~ /^-/) { if (cmd == "sed" && w ~ /^(-[a-zA-Z]*i|--in-place)/) inplace = 1; continue }
          a[++n] = w
        }
        if (cmd == "tee") { for (j = 1; j <= n; j++) out("w", a[j]) }
        else if (cmd ~ /^(cp|mv|install)$/) { for (j = 1; j < n; j++) out("r", a[j]); out("w", a[n]) }
        else if (cmd == "sed" && inplace) out("w", a[n])
        else if (cmd ~ /^(cat|tac|head|tail|less|more|bat|nl|source|\.|xxd|od|strings|base64|grep|egrep|fgrep|rg|awk|sed|cut|sort|diff|jq)$/) {
          for (j = 1; j <= n; j++) out("r", a[j])
        }
      }'
}

# ak_realpath <path>: ".." taken off by name, then the symlinks of the longest existing prefix followed.
ak_realpath() {
  local seg out="" rest="" parts p
  IFS=/ read -ra parts <<<"$1"
  for seg in "${parts[@]}"; do
    case "$seg" in "" | .) ;; ..) out="${out%/*}" ;; *) out="$out/$seg" ;; esac
  done
  p="${out:-/}"
  while [ "$p" != / ] && [ ! -e "$p" ] && [ ! -L "$p" ]; do rest="/${p##*/}$rest"; p="${p%/*}"; p="${p:-/}"; done
  out="$(readlink -f -- "$p" 2>/dev/null)" || return 1
  printf '%s' "${out%/}$rest"
}

# ak_scratch <path> <project>: rc 0 when an absolute path, or @TMP@/... (a fresh mktemp dir, no ".."),
# lies in a temp dir and outside <project>, the session's own: Claude Code's temp root
# (${CLAUDE_CODE_TMPDIR:-/tmp}/claude-<uid>, its scratchpads) or a per-user $TMPDIR (macOS; a shared
# /tmp is not one).
ak_scratch() {
  local p o t u
  u="claude-$(id -u)"
  case "$1" in @TMP@*) [[ /${1#@TMP@}/ != */../* ]]; return ;; /*) ;; *) return 1 ;; esac
  p="$(ak_realpath "$1")" || return 1
  [ -n "$2" ] && o="$(ak_realpath "$2")" && { [ "$p" = "$o" ] || [[ $p == "$o"/* ]]; } && return 1
  t="$(readlink -f -- "${CLAUDE_CODE_TMPDIR:-/tmp}/$u" 2>/dev/null)" && [[ $p == "$t"/?* ]] && return 0
  t="$(readlink -f -- "${TMPDIR:-/}" 2>/dev/null)" || return 1
  case "$t" in / | /tmp | /var/tmp | /private/tmp) t="$t/$u" ;; esac
  [[ $p == "$t"/?* ]]
}

# Process info for hooks that watch running programs: Linux reads /proc and ss; macOS has no /proc,
# so lsof. Windows prints "none": Git Bash's /proc shows only its own processes, not claude.exe.
# AK_PROC_SOURCE=proc|lsof|none forces a path, so Linux fixtures cover the macOS and Windows code.
ak_proc_source() {
  case "${AK_PROC_SOURCE:-}" in proc | lsof | none) echo "$AK_PROC_SOURCE"; return ;; esac
  case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) echo none; return ;; esac
  if [ -d /proc/self ]; then
    echo proc
  elif command -v lsof >/dev/null 2>&1; then
    echo lsof
  else
    echo none
  fi
}

# ak_cwds [pid]: "<pid>\t<cwd>" per visible process (or just that pid); rc 1 when the OS can't tell.
ak_cwds() {
  # shellcheck disable=SC2012,SC2086 # /proc/<pid> names are numeric; the glob is meant
  case "$(ak_proc_source)" in
    proc) ls -l /proc/${1:-[0-9]*}/cwd 2>/dev/null | sed -n 's|^.*/proc/\([0-9]*\)/cwd -> \(.*\)$|\1\t\2|p' ;;
    lsof) lsof -w ${1:+-a -p "$1"} -d cwd -Fpn 2>/dev/null | awk '/^p/ { p = substr($0, 2) } /^n/ { print p "\t" substr($0, 2) }' ;;
    *) return 1 ;;
  esac
}

# ak_own_pid <pid> <session>: rc 0 when the process carries CLAUDE_CODE_SESSION_ID=<session> in its environment.
# Claude Code sets it for every command a session runs (its subagents share the id), and a server started in
# the background keeps it after its shell exits; a process the user or another session started lacks it.
# macOS reads the environment with ps -E, procps (the lsof path's Linux fixtures) with ps eww. rc 1 where the
# OS can't tell (Windows) or the process is gone.
ak_own_pid() {
  local s
  s="$(printf '%s' "$2" | tr -cd 'A-Za-z0-9_-')"
  [ -n "$s" ] && [ -n "$1" ] || return 1
  case "$(ak_proc_source)" in
    proc) tr '\0' '\n' <"/proc/$1/environ" 2>/dev/null | grep -qxF "CLAUDE_CODE_SESSION_ID=$s" ;;
    lsof) { ps -E -ww -o command= -p "$1" 2>/dev/null || ps eww -o command= -p "$1" 2>/dev/null; } | grep -qE "(^|[[:space:]])CLAUDE_CODE_SESSION_ID=$s([[:space:]]|\$)" ;;
    *) return 1 ;;
  esac
}

# ak_listeners: "<port>\t<pid>" per listening TCP socket; rc 1 when the OS can't tell (no /proc+ss or lsof).
ak_listeners() {
  case "$(ak_proc_source)" in
    proc) command -v ss >/dev/null 2>&1 || return 1; ss -ltnpH 2>/dev/null | sed -nE 's/.*:([0-9]+) .*pid=([0-9]+).*/\1\t\2/p' ;;
    lsof) lsof -w -nP -iTCP -sTCP:LISTEN -Fpn 2>/dev/null | awk '/^p/ { p = substr($0, 2) } /^n/ { n = $0; sub(/.*:/, "", n); print n "\t" p }' ;;
    *) return 1 ;;
  esac
}
