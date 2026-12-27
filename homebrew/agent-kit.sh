#!/usr/bin/env bash
# The command Homebrew installs. It downloads the kit on the first start, then hands over to the kit's own command.
set -euo pipefail
readonly REPO="${AGENT_KIT_REPO:-https://github.com/AI-Crew-team/agent-kit.git}"
readonly SOURCE="$HOME/.local/share/agent-kit/source"
# Without a saved sign-in git would ask for a password, which GitHub refuses: fail and say what to do instead.
export GIT_TERMINAL_PROMPT=0
if [ ! -d "$SOURCE/.git" ]; then
  echo "Downloading agent-kit"
  mkdir -p "$(dirname "$SOURCE")"
  # Into a new folder first, so a download that breaks off never looks like a finished one.
  part="$(mktemp -d "$SOURCE.XXXXXX")"
  git clone --quiet "$REPO" "$part" || {
    rm -rf "$part"
    echo "agent-kit: the download failed. If GitHub asked for a sign-in, run gh auth login, then gh auth setup-git, and try again." >&2
    exit 1
  }
  mv "$part" "$SOURCE"
fi
AGENT_KIT_FROM_BREW=1 exec bash "$SOURCE/agent-kit" "$@"
