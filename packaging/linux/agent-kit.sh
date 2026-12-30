#!/usr/bin/env bash
# The command the Linux packages install as /usr/bin/agent-kit. It takes the kit from the bundle the package carries,
# never from the network, then hands over to the kit's own command.
set -euo pipefail
# A git hook sets GIT_DIR and friends: left in place, every git call here would act on the hook's repository.
# shellcheck disable=SC2046  # one word per variable
unset $(git rev-parse --local-env-vars)

readonly BUNDLE="${AGENT_KIT_BUNDLE:-/usr/share/agent-kit/agent-kit.bundle}"
readonly SOURCE="$HOME/.local/share/agent-kit/source" COMMAND="$HOME/.local/bin/agent-kit"
readonly TAG_PREFIX=refs/tags/ VERSION_RE='^v([0-9]+)\.([0-9]+)\.([0-9]+)(-rc([0-9]+))?$'
# The groups of VERSION_RE. A release has no rc number and sorts after every test version of it.
readonly MAJOR=1 MINOR=2 PATCH=3 RC=5 RELEASE_RANK=999999999 DECIMAL=10 KEY_PART='%09d.'

stop() { echo "agent-kit: $*" >&2; exit 1; }
unreadable() { stop "could not read the kit in $BUNDLE; reinstall the agent-kit package"; }

# Cloned beside its place first, so a broken clone leaves nothing. mv -T never puts one download inside another.
first_download() {
  local part
  mkdir -p "$(dirname "$SOURCE")"
  part="$(mktemp -d "$SOURCE.XXXXXX")"
  # shellcheck disable=SC2064  # the folder of this run
  trap "rm -rf '$part'" EXIT
  git clone --quiet "$BUNDLE" "$part" || unreadable
  # A second first start may have moved its copy into place meanwhile; that one serves as well.
  mv -T "$part" "$SOURCE" 2>/dev/null || [ -d "$SOURCE/.git" ] ||
    stop "$SOURCE is not the kit's download; move it away and run this again"
  rm -rf "$part"
  trap - EXIT
}

# newest_version: of the ref or tag names on standard input, the highest version; nothing when there is none.
newest_version() {
  local name key best="" best_key=""
  while read -r name; do
    name="${name##*"$TAG_PREFIX"}"
    [[ "$name" =~ $VERSION_RE ]] || continue
    key="$(version_key "$name")"
    [[ "$key" > "$best_key" ]] || continue
    best="$name" best_key="$key"
  done
  echo "$best"
}

# version_key VERSION: text that sorts as the versions do; nothing for no version.
version_key() {
  local part
  [[ "$1" =~ $VERSION_RE ]] || return 0
  for part in "${BASH_REMATCH[$MAJOR]}" "${BASH_REMATCH[$MINOR]}" "${BASH_REMATCH[$PATCH]}" \
    "${BASH_REMATCH[$RC]:-$RELEASE_RANK}"; do
    # shellcheck disable=SC2059  # the format is a constant
    printf "$KEY_PART" "$(($DECIMAL#$part))"
  done
}

# A line of `git ls-remote`: %09 is a tab.
readonly REF_LINE='%(objectname)%09%(refname)'
# The download's branches and tags, written as `git ls-remote` writes the bundle's.
download_refs() {
  git -C "$SOURCE" for-each-ref --format="$REF_LINE" refs/tags refs/remotes/origin |
    sed -e '/refs\/remotes\/origin\/HEAD$/d' -e 's|refs/remotes/origin/|refs/heads/|' | LC_ALL=C sort
}

# Brings the download's branches and tags in line with the bundle's. The checked-out version stays.
fetch_bundle() {
  [ "$(LC_ALL=C sort <<<"$1")" != "$(download_refs)" ] || return 0
  git -C "$SOURCE" fetch --quiet --force --prune --prune-tags --tags origin ||
    echo "agent-kit: could not take the new version from the package; starting the one you have" >&2
}

# A download from install.sh or Homebrew moves to the package, unless it is newer than the package.
follow_package() {
  local refs origin ours theirs
  refs="$(git ls-remote --refs "$BUNDLE" 2>/dev/null)" || return 0
  origin="$(git -C "$SOURCE" remote get-url origin 2>/dev/null)" || origin=""
  if [ "$origin" = "$BUNDLE" ]; then fetch_bundle "$refs"; return; fi
  ours="$(git -C "$SOURCE" tag | newest_version)"
  theirs="$(newest_version <<<"$refs")"
  if [[ "$(version_key "$ours")" > "$(version_key "$theirs")" ]]; then
    echo "agent-kit: your download has $ours, newer than the package's ${theirs:-none}, so it stays as it is." \
      "The package takes over once it is as new." >&2
    return
  fi
  git -C "$SOURCE" remote set-url origin "$BUNDLE"
  fetch_bundle "$refs"
  # The old link may come before the package's command on PATH.
  if [ -L "$COMMAND" ] && [ "$COMMAND" -ef "$SOURCE/agent-kit" ]; then
    rm "$COMMAND"
    echo "agent-kit: removed the old link $COMMAND; the package's command takes its place" >&2
  fi
}

if [ -d "$SOURCE/.git" ]; then follow_package
else
  git ls-remote "$BUNDLE" >/dev/null 2>&1 || unreadable
  first_download
fi
# A launcher from before the packages would put the old link back whenever it sets up. It skips that when told that
# Homebrew started it, and only its `remove` would then name Homebrew too.
if [ "${1:-}" != remove ] && ! grep -qF AGENT_KIT_FROM_PACKAGE "$SOURCE/agent-kit"; then export AGENT_KIT_FROM_BREW=1; fi
AGENT_KIT_FROM_PACKAGE=1 exec bash "$SOURCE/agent-kit" "$@"
