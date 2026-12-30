#!/bin/sh
# The phases of the install job that run on Alpine while it has no bash: before the package is installed, and its
# removal, which takes bash away again. The others are in phase.sh. tests/linux/install.sh calls it as root.
# Usage: alpine.sh NAME     NOTES is the file whose lines go into the report. busybox's sh, so no bash here.
set -eu

phase="$1"
here="$(dirname "$0")"
# Its assignments are plain sh.
# shellcheck source=common.sh
. "$here/common.sh"
readonly FOLDERS_OF_PACKAGE="/usr/share/agent-kit /usr/lib/agent-kit /usr/share/doc/agent-kit"
readonly REPOSITORIES=/etc/apk/repositories KEY=/etc/apk/keys/agent-kit.rsa.pub

fail() { echo "FAILED in phase $phase: $*" >&2; exit 1; }
note() { echo "$*" >>"$NOTES"; echo "note: $*"; }
# apk writes version 1 of a package as -r1, the other families as -1.
installed_version() { apk list -I agent-kit | sed -n 's/^agent-kit-\([^ ]*\)-r\([0-9]*\) .*/\1-\2/p'; }

case "$phase" in
make-user)
  id "$TEST_USER" >/dev/null 2>&1 || adduser -D -s /bin/sh "$TEST_USER"
  ;;

install-first)
  command="$(sed "s#$PACKAGES_HOST#$REPO_URL#g" "$here/../../packaging/linux/install-commands/apk.sh")"
  echo "$command"
  sh -e -c "$command" || fail "the documented command of apk.sh failed"
  [ "$(installed_version)" = "$OLD_PACKAGE" ] || fail "the installed package is '$(installed_version)', not $OLD_PACKAGE"
  ;;

remove-package)
  files="$(apk info -q -L agent-kit | sed -n 's#^\(usr/.*\)#/\1#p')"
  [ -n "$files" ] || fail "apk lists no files of the package"
  apk del agent-kit
  sed -i "\#^$REPO_URL/apk/#d" "$REPOSITORIES"
  rm "$KEY"
  rc=0
  out="$(apk -U upgrade 2>&1)" || rc=$?
  printf '%s\n' "$out"
  [ "$rc" -eq 0 ] || fail "the upgrade after the removal ended with $rc"
  ! printf '%s\n' "$out" | grep -Eiq "^(WARNING|ERROR).*(agent-kit|$SERVE_HOST)" ||
    fail "warnings or errors about agent-kit after the removal"
  left=""
  for file in $files $FOLDERS_OF_PACKAGE; do
    if [ -e "$file" ] || [ -L "$file" ]; then
      if [ ! -d "$file" ] || [ -L "$file" ]; then left="$left $file"; fi
    fi
  done
  for file in $FOLDERS_OF_PACKAGE; do [ ! -e "$file" ] || left="$left $file"; done
  [ -z "$left" ] || fail "left after the removal:$left"
  note "removed with apk del, the repository line and the key"
  ;;

*) fail "no such phase" ;;
esac
echo "ok: $phase"
