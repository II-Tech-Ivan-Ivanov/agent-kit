#!/usr/bin/env bash
# Gate: in a throwaway HOME, register ROOT as a directory marketplace, install every catalog plugin at
# user scope and assert `claude plugin list` shows each installed and enabled (default-off bundles: off
# after install, on after `plugin enable`). Real ~/.claude untouched.
set -u
ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
CLAUDE_BIN="${CLAUDE_BIN:-$(command -v claude)}"
[ -x "$CLAUDE_BIN" ] || { echo "FAIL claude CLI not found (set CLAUDE_BIN)"; exit 1; }
mp="$ROOT/.claude-plugin/marketplace.json"
name="$(jq -r '.name' "$mp" 2>/dev/null)"
mapfile -t plugins < <(jq -r '.plugins[] | select(.source | type == "string") | .name' "$mp" 2>/dev/null)
if [ -z "$name" ] || [ "${#plugins[@]}" = 0 ]; then
  echo "FAIL no relative-path plugins in $mp"
  exit 1
fi

real_home="${HOME:-}"
snap() { # snap <file>: checksum or "absent", to prove the real config was not written
  if [ -f "$1" ]; then sha256sum "$1" | cut -d' ' -f1; else echo absent; fi
}
watched=("$real_home/.claude/plugins/known_marketplaces.json" "$real_home/.claude/plugins/installed_plugins.json"
  "$real_home/.claude/settings.json")
declare -A before=()
for f in "${watched[@]}"; do before["$f"]="$(snap "$f")"; done

tmp="$(mktemp -d "${TMPDIR:-/tmp}/ak-smoke.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home" "$tmp/tmp"
run() { # neutral cwd: run from inside the repo and its .claude/settings.json enabledPlugins leak into the sandbox
  ( cd "$tmp" && env -i PATH="$PATH" HOME="$tmp/home" TMPDIR="$tmp/tmp" LANG=C.UTF-8 TERM=dumb \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1 "$CLAUDE_BIN" "$@" </dev/null )
}

bad=0
fail() { bad=$((bad + 1)); echo "FAIL $*"; }
out="$(run plugin marketplace add "$ROOT" 2>&1)" || fail "marketplace add: $out"
off=()
for p in "${plugins[@]}"; do
  out="$(run plugin install --scope user "$p@$name" 2>&1)" || fail "install $p@$name: $out"
  src="$(jq -r --arg p "$p" '.plugins[] | select(.name == $p) | .source' "$mp")"
  [ "$(jq -r '.defaultEnabled' "$ROOT/$src/.claude-plugin/plugin.json")" = false ] && off+=("$p")
done
list="$(run plugin list --json 2>&1)"
for p in "${off[@]}"; do
  if jq -e --arg id "$p@$name" 'type == "array" and any(.[]; .id == $id and .enabled == true)' \
    >/dev/null 2>&1 <<<"$list"; then
    fail "$p@$name has defaultEnabled false but is enabled right after install"
  fi
  out="$(run plugin enable --scope user "$p@$name" 2>&1)" || fail "enable $p@$name: $out"
done
[ "${#off[@]}" = 0 ] || list="$(run plugin list --json 2>&1)"
if ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"$list"; then
  fail "plugin list --json did not return an array: ${list:0:300}"
else
  for p in "${plugins[@]}"; do
    row="$(jq -c --arg id "$p@$name" '[.[] | select(.id == $id)] | first // empty' <<<"$list")"
    if [ -z "$row" ]; then
      fail "$p@$name not listed"
    elif ! jq -e '.enabled == true and .scope == "user"' >/dev/null <<<"$row"; then
      fail "$p@$name listed but not enabled at user scope: $row"
    else
      echo "PASS $p@$name installed, enabled, user scope"
    fi
  done
fi
[ -f "$tmp/home/.claude/plugins/installed_plugins.json" ] || fail "no installed_plugins.json in the temp HOME"
for f in "${watched[@]}"; do
  [ "$(snap "$f")" = "${before["$f"]}" ] || fail "real config changed: $f"
done
echo "smoke-install: ${#plugins[@]} plugin(s) in catalog, $bad failure(s)"
[ "$bad" = 0 ]
