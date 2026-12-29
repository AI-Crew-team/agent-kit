#!/usr/bin/env bash
# Installs agent-kit: curl -fsSL https://raw.githubusercontent.com/AI-Crew-team/agent-kit/main/install.sh | bash
# While the repository is private that address answers 404: use the line under "Install" in README.md.
# It downloads the kit, makes ~/brain when you have none, and adds one command: agent-kit.
# It lists the settings folders your coding tools use and asks which ones to set up. To undo: agent-kit remove
set -euo pipefail

readonly REPO="${AGENT_KIT_REPO:-https://github.com/AI-Crew-team/agent-kit.git}"
readonly SOURCE="$HOME/.local/share/agent-kit/source"
# The rule for the newest release, the same as newest and latest_tag in agent-kit: a download made from a package also
# takes a test version.
readonly TEST_VERSION_RE='^v[0-9]+\.[0-9]+\.[0-9]+(-rc[0-9]+)?$' TEST_VERSION_SUFFIX=-rc
readonly VERSION_RE='^v[0-9]+\.[0-9]+\.[0-9]+$'
# Without a saved sign-in git would ask for a password, which GitHub refuses: fail and say what to do instead.
export GIT_TERMINAL_PROMPT=0

stop() { echo "agent-kit: $*" >&2; exit 1; }

# Moves the download that is here to the newest release, so that setup runs its launcher.
to_newest() {
  local pattern="$VERSION_RE" origin version
  origin="$(git -C "$SOURCE" remote get-url origin 2>/dev/null)" || origin=""
  case "$origin" in *.bundle) pattern="$TEST_VERSION_RE" ;; esac
  git -C "$SOURCE" fetch --quiet --tags origin ||
    stop "could not download. If GitHub asked for a sign-in, run gh auth login, then gh auth setup-git, and try again."
  version="$(git -C "$SOURCE" -c versionsort.suffix="$TEST_VERSION_SUFFIX" tag --sort=-v:refname |
    grep -E "$pattern" | sed -n 1p)" || true
  [ -z "$version" ] || git -C "$SOURCE" -c core.autocrlf=false checkout --quiet "$version"
}

# Everything runs from main, called on the last line, so a download that breaks off runs nothing.
main() {
  case "$(uname -s)" in
    Darwin|Linux) ;;
    *) stop "install.sh is for Mac and Linux. Windows has its own installer: download agent-kit-VERSION-windows.zip from https://github.com/AI-Crew-team/agent-kit/releases/latest (under Assets), extract it and run its install.ps1 in PowerShell" ;;
  esac
  local tool missing=""
  for tool in git jq perl; do
    # On a new Mac `git` is a stub that opens a dialog, so ask it for its version.
    "$tool" --version >/dev/null 2>&1 || missing="$missing $tool"
  done
  # Fedora and Arch keep shasum in a package of its own.
  command -v shasum >/dev/null 2>&1 || missing="$missing shasum"
  [ -z "$missing" ] || stop "please install these first, then run this again:$missing"
  if [ -d "$SOURCE/.git" ]; then
    echo "agent-kit is already downloaded; updating it"
    to_newest
  else
    echo "Downloading agent-kit"
    mkdir -p "$(dirname "$SOURCE")"
    # Into a new folder first, so a download that breaks off never looks like a finished one.
    local part; part="$(mktemp -d "$SOURCE.XXXXXX")"
    git clone --quiet "$REPO" "$part" || {
      rm -rf "$part"
      stop "the download failed. If GitHub asked for a sign-in, run gh auth login, then gh auth setup-git, and try again."
    }
    mv "$part" "$SOURCE"
  fi
  # Standard input is this script under `curl ... | bash`, so setup asks its question on the terminal instead.
  bash "$SOURCE/agent-kit" setup </dev/null
}
main "$@"
