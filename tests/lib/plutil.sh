# shellcheck shell=bash
# The Mac sections of a suite read the plist with plutil. Source this after lib.sh.
# plutil_stand_in DIR: where there is no plutil (Linux), DIR gets the stand-in for it and a line says so. DIR is on the
# caller's PATH.
plutil_stand_in() {
  command -v plutil >/dev/null 2>&1 && return 0
  # shellcheck disable=SC2154  # src comes from lib.sh
  mkdir -p "$1" && cp "$src/tests/lib/plutil-stand-in" "$1/plutil" && chmod +x "$1/plutil" || { echo "  cannot set up the plutil stand-in"; fails=$((fails+1)); return 1; }
  echo "  plutil is a stand-in on this system: the launchd paths run, the plist format itself is not checked"
}
