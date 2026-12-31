#!/bin/sh
# Installs what a release published, in a fresh container of one distribution, and sets the kit up with a stand-in claude.
# .github/workflows/published.yml runs it as root. Alpine has no bash at the start, so this is POSIX sh.
# Usage: tests/linux/published.sh VERSION FROM
#   VERSION is vX.Y.Z. FROM is repository (packages.ai-crew.dev) or release (the README lines, from the GitHub release).
set -eu

readonly EXIT_USAGE=2 ARGS=2 HOST=https://packages.ai-crew.dev FROM_REPOSITORY=repository FROM_RELEASE=release
readonly VERSION_RE='^v[0-9]+\.[0-9]+\.[0-9]+$' PACKAGE=agent-kit PACKAGE_RELEASE=1

usage() { echo "usage: tests/linux/published.sh vX.Y.Z $FROM_REPOSITORY|$FROM_RELEASE" >&2; exit "$EXIT_USAGE"; }

[ $# -eq "$ARGS" ] || usage
version="$1" from="$2"
# One line only: grep alone would accept a value with a good line among others.
case "$version" in *'
'*) usage ;; esac
printf '%s\n' "$version" | grep -qE "$VERSION_RE" || usage
case "$from" in "$FROM_REPOSITORY" | "$FROM_RELEASE") ;; *) usage ;; esac

number="${version#v}"
lines="$(cd "$(dirname "$0")/../.." && pwd)/packaging/linux/install-commands"
work="$(mktemp -d)"
export DEBIAN_FRONTEND=noninteractive

if command -v apt-get >/dev/null; then
  if [ "$from" = "$FROM_REPOSITORY" ]; then
    apt-get update -q
    apt-get install -yq wget ca-certificates
    mkdir -p /etc/apt/keyrings
    wget -qO /etc/apt/keyrings/$PACKAGE.asc "$HOST/$PACKAGE.asc"
    echo "deb [signed-by=/etc/apt/keyrings/$PACKAGE.asc] $HOST/apt stable main" >/etc/apt/sources.list.d/first.list
    apt-get update -q
    apt-get install -yq "$PACKAGE"
    rm /etc/apt/sources.list.d/first.list
  else
    # The README line asks before it installs.
    echo 'APT::Get::Assume-Yes "true";' >/etc/apt/apt.conf.d/assume-yes
    bash "$lines/deb-root.sh"
  fi
  # A later update finds the repository that the package added.
  apt-get update
  apt-cache policy "$PACKAGE"
  apt-cache policy "$PACKAGE" | grep -F "$HOST"
  dpkg -s "$PACKAGE" | grep -x "Version: $number-$PACKAGE_RELEASE"
elif command -v apk >/dev/null; then
  # The README line adds the repository itself, so both ways are the same here.
  sh "$lines/apk.sh"
  apk update
  apk list -I "$PACKAGE"
  apk list -I "$PACKAGE" | grep -F "$PACKAGE-$number-r$PACKAGE_RELEASE "
elif command -v zypper >/dev/null; then
  if [ "$from" = "$FROM_REPOSITORY" ]; then
    rpm --import "$HOST/$PACKAGE.asc"
    zypper -n addrepo "$HOST/rpm/$(uname -m)" first
    zypper -n install "$PACKAGE"
    zypper -n removerepo first
  else
    command -v sudo >/dev/null || zypper -n install sudo
    sed 's/zypper install/zypper -n install/' "$lines/zypper.sh" >"$work/zypper.sh"
    bash "$work/zypper.sh"
  fi
  rpm -q "$PACKAGE" | grep -F "$number-$PACKAGE_RELEASE"
  zypper -n refresh
  zypper -n info "$PACKAGE"
else
  if [ "$from" = "$FROM_REPOSITORY" ]; then
    printf '[first]\nname=first\nbaseurl=%s/rpm/$basearch\ngpgcheck=1\nrepo_gpgcheck=1\ngpgkey=%s/%s.asc\n' \
      "$HOST" "$HOST" "$PACKAGE" >/etc/yum.repos.d/first.repo
    dnf install -y "$PACKAGE"
    rm /etc/yum.repos.d/first.repo
  else
    command -v sudo >/dev/null || dnf install -y sudo
    sed 's/dnf install/dnf install -y/' "$lines/rpm.sh" >"$work/rpm.sh"
    bash "$work/rpm.sh"
  fi
  rpm -q "$PACKAGE" | grep -F "$number-$PACKAGE_RELEASE"
  test -e /etc/yum.repos.d/$PACKAGE.repo
  dnf -y makecache
  dnf -y list "$PACKAGE"
fi

mkdir -p "$work/stub" "$work/home"
printf '#!/bin/sh\necho stub\n' >"$work/stub/claude"
chmod +x "$work/stub/claude"
export HOME="$work/home" PATH="$work/stub:$PATH"
AGENT_KIT_TOOLS=claude agent-kit setup </dev/null
agent-kit accounts
find "$HOME" -name manifest.json -exec cat {} + | grep -F '"release"' | grep -F "\"$version\""
echo "VERIFIED $version from $from"
