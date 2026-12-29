# shellcheck shell=bash
# Shared by the package builders and packaging/fetch-linux-tools. Sourced after PROGRAM and USAGE_LINES are set.
# Works with macOS's bash 3.2.
# shellcheck disable=SC2034  # each script reads some of the names

readonly EXIT_USAGE=2 SHA_BITS=256 SOURCE_ARGS=3
readonly VERSION_RE='^v[0-9]+\.[0-9]+\.[0-9]+(-rc[0-9]+)?$'
readonly MAIN_BRANCH=main BUNDLE=agent-kit.bundle
# git packs with several threads by default, and then two bundles of one commit can differ. A local clone drops
# `git -c` settings before it starts upload-pack, so that command gets the setting itself.
readonly ONE_THREAD=pack.threads=1
readonly ONE_THREAD_UPLOAD="git -c $ONE_THREAD upload-pack"

# The pinned releases the Linux packages are made with. Each entry is "file sha256".
readonly NFPM_RELEASE_URL=https://github.com/goreleaser/nfpm/releases/download/v2.49.2
readonly GITLEAKS_RELEASE_URL=https://github.com/gitleaks/gitleaks/releases/download/v8.30.1
readonly NFPM_ARM64="nfpm_2.49.2_Linux_arm64.tar.gz c8fbda66464c76d0dff238ac6edbca5d818c14b333a10611f7dd9a492b7cefde"
readonly NFPM_AMD64="nfpm_2.49.2_Linux_x86_64.tar.gz 494554fc9105c0bcea5c5e8e6cb9b4ac155ff5b22f27501c9e9e8d8803ca1c15"
readonly GITLEAKS_ARM64="gitleaks_8.30.1_linux_arm64.tar.gz e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080"
readonly GITLEAKS_AMD64="gitleaks_8.30.1_linux_x64.tar.gz 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
readonly -a LINUX_TOOLS=("$NFPM_ARM64" "$NFPM_AMD64" "$GITLEAKS_ARM64" "$GITLEAKS_AMD64")

usage() { sed -n "$USAGE_LINES" "$0" | sed 's/^# \{0,1\}//'; exit "$EXIT_USAGE"; }
stop() { echo "$PROGRAM: $*" >&2; exit 1; }
sha256() {
  local line
  if command -v sha256sum >/dev/null; then line="$(sha256sum "$1")"; else line="$(shasum -a "$SHA_BITS" "$1")"; fi
  echo "${line%% *}"
}
default_tools_dir() { echo "${XDG_CACHE_HOME:-$HOME/.cache}/agent-kit/linux-tools"; }

check_version() {
  [[ "$1" =~ $VERSION_RE ]] || stop "the version must look like v1.2.3 or v1.2.3-rc1: $1"
}

# Sets root and commit: this repository and its HEAD. Refuses a work tree a package must not be made from.
open_repository() {
  root="$(cd "$(dirname "$0")/.." && pwd)"
  git -C "$root" rev-parse --git-dir >/dev/null 2>&1 || stop "$root is not a git repository"
  [ -z "$(git -C "$root" status --porcelain)" ] || stop "there are uncommitted changes; commit them first"
  [ "$(git -C "$root" rev-parse --is-shallow-repository)" = false ] ||
    stop "this clone is shallow; fetch the whole history first"
  commit="$(git -C "$root" rev-parse HEAD)"
}

# clone_source DIR VERSION: a throwaway clone of root, with main at commit and the tag VERSION on it.
clone_source() {
  local tagged
  git clone --quiet --no-local --no-checkout --upload-pack "$ONE_THREAD_UPLOAD" "$root" "$1"
  git -C "$1" checkout --quiet --force -B "$MAIN_BRANCH" "$commit"
  tagged="$(git -C "$1" rev-parse -q --verify "refs/tags/$2^{commit}")" || tagged=""
  if [ -z "$tagged" ]; then git -C "$1" tag "$2" "$commit"
  elif [ "$tagged" != "$commit" ]; then stop "the tag $2 is on another commit ($tagged)"; fi
}

# bundle_source DIR FILE VERSION [REF...]: HEAD, main, the tag VERSION and the other REFs of that clone.
bundle_source() {
  local source="$1" file="$2" version="$3"
  shift "$SOURCE_ARGS"
  git -C "$source" -c "$ONE_THREAD" bundle create --quiet "$file" HEAD "refs/heads/$MAIN_BRANCH" "refs/tags/$version" "$@"
}
