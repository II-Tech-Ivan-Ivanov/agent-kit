#!/usr/bin/env bash
# Gate: plugin skills and executables. Each SKILL.md has parseable frontmatter, name = folder, a description
# (model-invoked: a "Use when/if/whenever/before/after/during" trigger; over 1536 chars only warns), and an
# argument-hint when it reads $ARGUMENTS. ${CLAUDE_PLUGIN_ROOT}/… and `plugins/…` paths resolve; no
# retired /command is named; every bin/ file is executable (git mode 100755; `_` helpers are sourced only)
# and every bin/ and skills/*/scripts/ file is named by a test. Usage: check-skills.sh [ROOT]
set -u
ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
cd "$ROOT" || exit 1
RETIRED='align|baux\.specify|board|tech\.investigate' # renamed commands; the list stays after the stubs go
MAX_DESC=1536                                          # Claude Code's skillListingMaxDescChars default
bad=0
fail() {
  bad=$((bad + 1))
  echo "FAIL $*"
}

# frontmatter <file>: prints key<TAB>value per top-level key (block and multi-line values joined), or
# "!<reason>" for a line YAML would reject. shortcut: covers the scalar keys skills use, not full YAML.
frontmatter() {
  awk -v q="'" '
    function bad(why) { print "!line " NR ": " why }
    NR == 1 { if ($0 != "---") { print "!no opening ---"; exit } next }
    /^---[[:space:]]*$/ { closed = 1; exit }
    /\t/ { bad("tab"); next }
    /^[[:space:]]*(#.*)?$/ { next }
    /^[[:space:]]/ {
      if (key == "") { bad("indented line before any key"); next }
      line = $0; sub(/^[[:space:]]+/, "", line)
      if (!block && (line ~ /: / || line ~ / #/)) bad("\": \" or \" #\" inside a plain value")
      val[key] = val[key] (val[key] == "" ? "" : " ") line; next
    }
    /^[A-Za-z][A-Za-z0-9_-]*:([[:space:]]|$)/ {
      key = $0; sub(/:.*/, "", key)
      v = substr($0, length(key) + 2); sub(/^[[:space:]]+/, "", v); sub(/[[:space:]]+$/, "", v)
      if (key in val) bad("duplicate key " key)
      c = substr(v, 1, 1); block = (v ~ /^[>|][-+]?$/)
      if (block) v = ""
      else if (c == "\"" || c == q) {
        if (length(v) < 2 || substr(v, length(v), 1) != c) bad("unclosed quote"); else v = substr(v, 2, length(v) - 2)
      } else if (index("[]{}&*!%@`,>|", c) || v ~ /: / || v ~ / #/) bad("plain value YAML would reject")
      val[key] = v; order[++n] = key; next
    }
    { bad("not \"key: value\"") }
    END {
      if (NR > 0 && !closed) print "!no closing ---"
      for (i = 1; i <= n; i++) print order[i] "\t" val[order[i]]
    }' "$1"
}
get() { sed -n "s/^$1"$'\t'"//p" <<<"$fm"; } # get <key>: its value from the current $fm

nskills=0
for dir in plugins/*/skills/*/; do
  [ -d "$dir" ] || continue
  dir="${dir%/}" f="${dir%/}/SKILL.md"
  [ -f "$f" ] || { fail "$dir: no SKILL.md"; continue; }
  nskills=$((nskills + 1))
  fm="$(frontmatter "$f")"
  if grep -q '^!' <<<"$fm"; then
    while IFS= read -r e; do fail "$f: frontmatter ${e#!}"; done < <(grep '^!' <<<"$fm")
    continue
  fi
  name="$(get name)" desc="$(get description)"
  [ "$name" = "$(basename "$dir")" ] || fail "$f: name '$name' is not the folder name '$(basename "$dir")'"
  [ -n "$desc" ] || fail "$f: empty description"
  if [ "$(get disable-model-invocation)" != true ]; then
    grep -qiE '\buse (when|if|whenever|before|after|during)\b' <<<"$desc" \
      || fail "$f: model-invoked description has no trigger phrase (Use when/if/whenever/before/after/during …)"
    extra="$(get when_to_use)"
    len=$((${#desc} + ${#extra}))
    [ "$len" -le "$MAX_DESC" ] || echo "WARN $f: description + when_to_use is $len chars; the skill listing cuts it at $MAX_DESC"
  fi
  if grep -q '\$ARGUMENTS' "$f" && ! grep -q '^argument-hint' <<<"$fm"; then
    fail "$f: reads \$ARGUMENTS but has no argument-hint"
  fi
done

# Paths. Placeholders (<…>, *, {…}, $VAR, …) are not paths; a trailing . , or \ is punctuation or a JSON escape.
skip_placeholder() { case "$1" in *[\<\>\*\{\}\$]* | *…*) return 0 ;; esac; return 1; }
while IFS= read -r hit; do
  file="${hit%%:*}" p="${hit#*\}/}"
  plugin="${file#plugins/}" p="${p%[.,\\]}"
  plugin="${plugin%%/*}"
  skip_placeholder "$p" && continue
  [ -e "plugins/$plugin/$p" ] || fail "$file: \${CLAUDE_PLUGIN_ROOT}/$p does not exist in plugins/$plugin"
done < <(grep -rHoE '\$\{CLAUDE_PLUGIN_ROOT\}/[^][ "'"'"'`(),;:]+' plugins --exclude=CHANGELOG.md)
while IFS= read -r hit; do
  file="${hit%%:*}" p="${hit#*:\`}"
  p="${p%\`}"
  p="${p%%:*}"
  skip_placeholder "$p" && continue
  [ -e "$p" ] || fail "$file: \`$p\` does not exist"
done < <(grep -rHoE '`plugins/[^` ]*`' plugins --include='*.md' --exclude=CHANGELOG.md)

# Retired commands: only their own stub folders and lines that say "Deprecated" may name them.
while IFS= read -r hit; do
  file="${hit%%:*}" rest="${hit#*:}"
  lineno="${rest%%:*}" text="${rest#*:}"
  case "$file" in */skills/*/*) basename "$(dirname "$file")" | grep -qxE "$RETIRED" && continue ;; esac
  [[ "$text" = *Deprecated* ]] || fail "$file:$lineno names a retired command: $text"
done < <(grep -rnE "(^|[^A-Za-z0-9._/-])/($RETIRED)([^A-Za-z0-9._-]|\$)" plugins --exclude=CHANGELOG.md)

# Executables: exec bit (the git index mode when tracked, else the file mode) and a test naming them.
nbins=0
for f in plugins/*/bin/* plugins/*/skills/*/scripts/*; do
  [ -f "$f" ] || continue
  case "$f" in */bin/_*) continue ;; esac # sourced-only helpers: tested through the bins that source them
  nbins=$((nbins + 1))
  if [[ "$f" = */bin/* ]]; then
    mode="$(git ls-files -s -- "$f" 2>/dev/null | cut -c1-6)"
    if [ -n "$mode" ]; then
      [ "$mode" = 100755 ] || fail "$f: git mode $mode, need 100755 (git update-index --chmod=+x $f)"
    else
      [ -x "$f" ] || fail "$f: not executable (chmod +x $f)"
    fi
  fi
  b="$(basename "$f")"
  grep -rqF --exclude='*.md' -- "$b" tests scripts/test-*.sh 2>/dev/null || fail "$f: no test under tests/ names $b"
done

echo "check-skills: $nskills skill(s), $nbins executable(s), $bad failure(s)"
[ "$bad" = 0 ]
