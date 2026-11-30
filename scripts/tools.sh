#!/usr/bin/env bash
# Installs the pinned shellcheck, gitleaks and ripgrep binaries into the gitignored .tools/ (sha256-verified
# release archives; the only network use in kit CI) and prints nothing on success. Linux x86_64 and
# Windows x86_64 (Git Bash: the .exe builds); macOS takes them from Homebrew (docs/setup.md).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="$ROOT/.tools"

SHELLCHECK_VERSION="0.10.0"
SHELLCHECK_URL="https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.linux.x86_64.tar.xz"
SHELLCHECK_SHA256="6c881ab0698e4e6ea235245f22832860544f17ba386442fe7e9d629f8cbedf87"

GITLEAKS_VERSION="8.24.3"
GITLEAKS_URL="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
GITLEAKS_SHA256="9991e0b2903da4c8f6122b5c3186448b927a5da4deef1fe45271c3793f4ee29c"

RIPGREP_VERSION="14.1.1"
RIPGREP_URL="https://github.com/BurntSushi/ripgrep/releases/download/${RIPGREP_VERSION}/ripgrep-${RIPGREP_VERSION}-x86_64-unknown-linux-musl.tar.gz"
RIPGREP_SHA256="4cf9f2741e6c465ffdb7c26f38056a59e2a2544b51f7cc128ef28337eeae4d8e"

EXE=""
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) ;;
  MINGW*-x86_64 | MSYS*-x86_64)
    EXE=.exe
    SHELLCHECK_URL="https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.zip"
    SHELLCHECK_SHA256="eb6cd53a54ea97a56540e9d296ce7e2fa68715aa507ff23574646c1e12b2e143"
    GITLEAKS_URL="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_windows_x64.zip"
    GITLEAKS_SHA256="3f1a35578631dbfe633cc5b49e6c906e55ff14a4bfd7336a10fb27fe33b6dcd2"
    RIPGREP_URL="https://github.com/BurntSushi/ripgrep/releases/download/${RIPGREP_VERSION}/ripgrep-${RIPGREP_VERSION}-x86_64-pc-windows-msvc.zip"
    RIPGREP_SHA256="d0f534024c42afd6cb4d38907c25cd2b249b79bbe6cc1dbee8e3e37c2b6e25a1"
    ;;
  *)
    echo "tools.sh: pinned binaries exist for Linux and Windows x86_64 only (this is $(uname -s)-$(uname -m))" >&2
    exit 1
    ;;
esac

# fetch <name> <version> <url> <sha256> <member-in-archive>
fetch() {
  local name="$1$EXE" version="$2" url="$3" sha="$4" member="$5" dl
  if [ -x "$TOOLS/$name" ] && [ "$(cat "$TOOLS/$1.version" 2>/dev/null)" = "$version" ]; then
    return 0
  fi
  mkdir -p "$TOOLS"
  dl="$(mktemp -d "${TMPDIR:-/tmp}/ak-tools.XXXXXX")"
  trap 'rm -rf "$dl"' RETURN
  curl -fsSL --retry 3 -o "$dl/archive" "$url"
  echo "$sha  $dl/archive" | sha256sum -c --quiet - || {
    echo "tools.sh: sha256 mismatch for $url" >&2
    return 1
  }
  mkdir "$dl/x"
  case "$url" in
    *.zip) unzip -q "$dl/archive" "$member" -d "$dl/x" ;;
    *) tar -xf "$dl/archive" -C "$dl/x" "$member" ;;
  esac
  install -m 0755 "$dl/x/$member" "$TOOLS/$name"
  echo "$version" >"$TOOLS/$1.version"
}

if [ -n "$EXE" ]; then
  fetch shellcheck "$SHELLCHECK_VERSION" "$SHELLCHECK_URL" "$SHELLCHECK_SHA256" shellcheck.exe
  fetch gitleaks "$GITLEAKS_VERSION" "$GITLEAKS_URL" "$GITLEAKS_SHA256" gitleaks.exe
  fetch rg "$RIPGREP_VERSION" "$RIPGREP_URL" "$RIPGREP_SHA256" "ripgrep-${RIPGREP_VERSION}-x86_64-pc-windows-msvc/rg.exe"
  exit 0
fi
fetch shellcheck "$SHELLCHECK_VERSION" "$SHELLCHECK_URL" "$SHELLCHECK_SHA256" \
  "shellcheck-v${SHELLCHECK_VERSION}/shellcheck"
fetch gitleaks "$GITLEAKS_VERSION" "$GITLEAKS_URL" "$GITLEAKS_SHA256" gitleaks
fetch rg "$RIPGREP_VERSION" "$RIPGREP_URL" "$RIPGREP_SHA256" "ripgrep-${RIPGREP_VERSION}-x86_64-unknown-linux-musl/rg"
