#!/usr/bin/env bash
# Gate: every hook script (plugins/*/hooks/*.sh and the self-test toys, minus the toys' own _lib.sh) starts with a
# shebang and a 2–3 line header, every TypeScript check (plugins/*/src/hooks/*.ts minus main.ts) with a // line and a 2–3 line
# // header; each plugin's hooks.json and its hooks/*.sh and src/hooks/*.ts match both ways (a `node
# ".../hooks/main.mjs" <event> <check> ...` command registers src/hooks/<check>.ts), header event/matcher = its
# registration, every HOOK_* it reads is on its header switch: line, in the README and a boolean userConfig key
# (lowercased) in plugin.json; no duplicate JSON keys.
# Usage: check-hook-headers.sh [ROOT]
set -u
ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
n=0
bad=0
fail() {
  bad=$((bad + 1))
  echo "FAIL $*"
}
for f in "$ROOT"/plugins/*/hooks/*.sh "$ROOT"/tests/selftest/plugins/*/hooks/*.sh "$ROOT"/plugins/*/src/hooks/*.ts; do
  [ -e "$f" ] || continue
  case "$(basename "$f")" in _lib.sh | main.ts) continue ;; esac
  n=$((n + 1))
  rel="${f#"$ROOT"/}"
  c='#' first='^#!' what='a shebang'
  [[ $f == *.ts ]] && c='//' first='^//' what='a // comment'
  if ! head -n 1 "$f" | grep -q "$first"; then
    fail "$rel: first line is not $what"
    continue
  fi
  lines="$(tail -n +2 "$f" | awk -v c="$c" 'index($0, c) == 1 { n++; next } { exit } END { print n + 0 }')"
  empty="$(tail -n +2 "$f" | head -n "$lines" | grep -c "^${c}[[:space:]]*\$")"
  if [ "$lines" -lt 2 ] || [ "$lines" -gt 3 ] || [ "$empty" -gt 0 ]; then
    fail "$rel: header comment block has $lines line(s) ($empty empty); need 2–3 non-empty"
  else
    echo "PASS $rel"
  fi
done

# words <a|b|c>: the |-separated words, sorted, one per line
words() { tr '|' '\n' <<<"$1" | LC_ALL=C sort -u; }
leaves() { LC_ALL=C sort <<<"$1"; }
for hdir in "$ROOT"/plugins/*/hooks/; do
  [ -d "$hdir" ] || continue
  pdir="${hdir%/hooks/}"
  hj="$pdir/hooks/hooks.json"
  rel="${hj#"$ROOT"/}"
  regs=""
  if [ -f "$hj" ]; then
    # Leaf paths as written vs. as parsed: a duplicate key adds written paths the parsed object dropped.
    dups="$(LC_ALL=C comm -23 <(leaves "$(jq -c --stream 'select(length == 2) | .[0]' "$hj")") \
      <(leaves "$(jq -c 'tostream | select(length == 2) | .[0]' "$hj")"))"
    [ -z "$dups" ] || fail "$rel: duplicate key, JSON keeps only the last one: $(head -n1 <<<"$dups")"
    # one row per registration: event, matcher (none when absent), the command's file under the plugin; a
    # node ".../hooks/main.mjs" <event> <check> ... (exec form: "command": "node", "args": [...]): one row per check,
    # file src/hooks/<check>.ts; node ".../bin/<name>" (a TypeScript bin hooks.json runs): file bin/<name>
    regs="$(jq -r '.hooks // {} | to_entries[] | .key as $e | .value[] | (.matcher // "" | if . == "" then "none" else . end) as $m
      | .hooks[] | (if .args then [.command] + .args else .command | gsub("\""; "") | split(" ") end) as $w
      | if $w[0] == "node" and ($w[1] | endswith("/hooks/main.mjs")) then
          ($w[3:][] as $c | [$e, $m, (if $w[2] == $e then "src/hooks/\($c).ts" else "event-mismatch:\($w[2])" end)])
        else [$e, $m, ((if $w[0] == "node" then $w[1] else $w[0] end) | sub("^\\$\\{CLAUDE_PLUGIN_ROOT\\}/"; ""))] end | @tsv' "$hj")" \
      || { fail "$rel: not valid hooks JSON"; continue; }
    while IFS= read -r ev; do fail "$rel: a node command names event ${ev#event-mismatch:} under another event key"; done \
      < <(cut -f3 <<<"$regs" | grep '^event-mismatch:')
    regs="$(grep -v $'\tevent-mismatch:' <<<"$regs")"
  fi
  for f in "$pdir"/hooks/*.sh "$pdir"/src/hooks/*.ts; do
    [ -e "$f" ] || continue
    case "$(basename "$f")" in _lib.sh | main.ts) continue ;; esac
    cut -f3 <<<"$regs" | grep -qxF "${f#"$pdir"/}" || fail "${f#"$ROOT"/}: not registered in $rel"
  done
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    script="$pdir/$file"
    srel="${script#"$ROOT"/}"
    [ -f "$script" ] || { fail "$rel: registered $file does not exist"; continue; }
    # a TypeScript bin's file is the shared launcher: its header lives in its source
    [[ $file == bin/* ]] && head -n1 "$script" | grep -q '^#!.*node' && [ -f "$pdir/src/$file.ts" ] && script="$pdir/src/$file.ts"
    header="$(sed -n '2,4p' "$script")"
    hevent="$(sed -n 's/.*event: *\([^ ]*\).*/\1/p' <<<"$header" | head -n1)"
    hmatch="$(sed -n 's/.* matcher: *\([^ ]*\).*/\1/p' <<<"$header" | head -n1)"
    revent="$(awk -F'\t' -v f="$file" '$3 == f { print $1 }' <<<"$regs" | paste -sd'|' -)"
    rmatch="$(awk -F'\t' -v f="$file" '$3 == f { print $2 }' <<<"$regs" | paste -sd'|' -)"
    [ "$(words "$hevent")" = "$(words "$revent")" ] \
      || fail "$srel: header event '$hevent', registered as '$(words "$revent" | paste -sd'|' -)'"
    [ "$(words "$hmatch")" = "$(words "$rmatch")" ] \
      || fail "$srel: header matcher '$hmatch', registered as '$(words "$rmatch" | paste -sd'|' -)'"
    switches="$(sed -n 's/.*switch: *//p' <<<"$header")"
    while IFS= read -r v; do
      [ -n "$v" ] || continue
      grep -qE "(^|[^A-Z0-9_])$v([^A-Z0-9_]|\$)" <<<"$switches" || fail "$srel: reads $v but its header switch: line does not name it"
      grep -qw -- "$v" "$pdir/README.md" 2>/dev/null || fail "$srel: reads $v but ${pdir#"$ROOT"/}/README.md does not name it"
      # lib.ts hookSwitch() maps userConfig option hook_x to HOOK_X: each switch is settable once per user.
      k="$(tr '[:upper:]' '[:lower:]' <<<"$v")"
      jq -e --arg k "$k" '.userConfig[$k].type == "boolean"' "$pdir/.claude-plugin/plugin.json" >/dev/null 2>&1 \
        || fail "$srel: reads $v but ${pdir#"$ROOT"/}/.claude-plugin/plugin.json has no boolean userConfig.$k"
    done < <(grep -oE '(^|[^A-Za-z0-9_])HOOK_[A-Z0-9_]+' "$script" | grep -oE 'HOOK_[A-Z0-9_]+' | LC_ALL=C sort -u)
  done < <(cut -f3 <<<"$regs" | LC_ALL=C sort -u)
done
echo "check-hook-headers: $n hook header(s), $bad failure(s)"
[ "$bad" = 0 ]
