#!/usr/bin/env bash
# The tools of the `suites` jobs of .github/workflows/macos.yml, on a Mac of GitHub. TOOLS/bin gets a link to each tool that
# macOS lacks, and nothing else: the suites run with TOOLS/bin before the folders of macOS itself, so bash, perl and python3
# are the ones every Mac has, never Homebrew's. TOOLS/node_modules holds what the code checks look for.
# Usage: tests/macos/setup.sh TOOLS
set -euo pipefail
readonly GO=1.27.4 NODE=24 PNPM=12.18 OXLINT=1.98.0 VUE=3.5.47
readonly FROM_BREW="mise lefthook gitleaks golangci-lint" LINKED_FROM_BREW="mise lefthook gitleaks golangci-lint gh jq git"
tools="$1"
root="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "$tools/bin"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
# shellcheck disable=SC2086  # one word per formula
brew install --quiet $FROM_BREW
cd "$root"
mise trust --quiet
mise install --quiet
mise install --quiet "go@$GO" "node@$NODE" "pnpm@$PNPM"
brew_bin="$(brew --prefix)/bin"
for tool in $LINKED_FROM_BREW; do [ ! -x "$brew_bin/$tool" ] || ln -sf "$brew_bin/$tool" "$tools/bin/$tool"; done
# link TOOL@VERSION NAME...: the programs of a tool that mise installed
link() {
  local tool="$1" name; shift
  for name in "$@"; do ln -sf "$(mise which --tool="$tool" "$name")" "$tools/bin/$name"; done
}
link "go@$GO" go gofmt
link "node@$NODE" node npm npx
link "pnpm@$PNPM" pnpm
export PATH="$tools/bin:$PATH"
npm install --silent --no-save --no-audit --no-fund --prefix "$tools" "oxlint@$OXLINT" "vue@$VUE"
