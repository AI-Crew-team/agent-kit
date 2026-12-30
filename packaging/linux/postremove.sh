#!/bin/sh
# Run by rpm after the files are gone. It takes back the link that postinstall.sh made for zypper.
set -eu

readonly RPM_REPOSITORY=/etc/yum.repos.d/agent-kit.repo
readonly ZYPP_REPOSITORY=/etc/zypp/repos.d/agent-kit.repo
# rpm passes the number of installed instances that stay: an upgrade leaves one.
readonly REMOVED=0

[ "${1:-}" = "$REMOVED" ] || exit 0
if [ -L "$ZYPP_REPOSITORY" ] && [ "$(readlink "$ZYPP_REPOSITORY")" = "$RPM_REPOSITORY" ]; then
  rm "$ZYPP_REPOSITORY"
fi
