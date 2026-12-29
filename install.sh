#!/usr/bin/env bash
# Installs agent-kit: curl -fsSL https://raw.githubusercontent.com/AI-Crew-team/agent-kit/main/install.sh | bash
# While the repository is private that address answers 404: use the line under "Install" in README.md.
# It downloads the kit, makes ~/brain when you have none, and adds one command: agent-kit.
# It lists the settings folders your coding tools use and asks which ones to set up. To undo: agent-kit remove
set -euo pipefail

readonly REPO="${AGENT_KIT_REPO:-https://github.com/AI-Crew-team/agent-kit.git}"
readonly SOURCE="$HOME/.local/share/agent-kit/source"
# Without a saved sign-in git would ask for a password, which GitHub refuses: fail and say what to do instead.
export GIT_TERMINAL_PROMPT=0

stop() { echo "agent-kit: $*" >&2; exit 1; }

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
