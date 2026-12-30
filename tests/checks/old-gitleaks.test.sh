#!/usr/bin/env bash
# The kit's gitleaks: where it is found (kit/bin/lib.sh) and kit/bin/checks/scan-text on releases without `gitleaks stdin`,
# which Ubuntu and Debian ship (8.16.0). Stand-ins play the old releases; AGENT_KIT_TEST_OLD_GITLEAKS=PATH adds a real one.
# The last part: the scan of staged files that feature-docs runs.
# reads: kit/bin/lib.sh kit/bin/checks/scan-text kit/bin/stages/feature-docs
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/old-gitleaks.sh
source "$src/tests/lib/old-gitleaks.sh"
readonly EXIT_OK=0 EXIT_HIT=1 EXIT_CANNOT=2 NOT_DEFINED=99
readonly FIXED_ARGS=2 AFTER_ALLOW=3 LAST_LINE=4 PROBE_AND_TWO_SCANS=3
readonly NEEDED_VERSION=8.16 NEEDED_NEWER=8.22.1
# filler in front of a token so that it lies across the end of a read of 10000 bytes: scan-text puts 40000 in front
readonly BEFORE_BOUNDARY=9980
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/plain" "$tmp/hostile"
export AGENT_KIT_PACKAGE_LIB="$tmp/no-package"
unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML
scan="$src/kit/bin/checks/scan-text"; lib="$src/kit/bin/lib.sh"
fail() { echo "  $1"; fails=$((fails+1)); }
eq() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
# put together here, so that no secret scanner finds a token in this file
fake_secret="ghp_$(printf '%s%s' a1B2c3D4e5F6g7H8i9 J0k1L2m3N4o5P6q7R8)"

for flavour in 8.16.0 8.18.4 8.10.0; do old_gitleaks_make "$tmp/$flavour" "$flavour"; done
new_gitleaks="$(type -P gitleaks)" || { echo "  this suite needs gitleaks on PATH"; exit 1; }
path_without_gitleaks "$tmp/nogl"
mkdir -p "$tmp/pkg/bin"
printf '#!/bin/sh\necho "$@" >>"%s"\nexec "%s" "$@"\n' "$tmp/pkg/log" "$new_gitleaks" >"$tmp/pkg/bin/gitleaks"; chmod +x "$tmp/pkg/bin/gitleaks"

# --- the two helpers of kit/bin/lib.sh --------------------------------------------------------------------------------------
helper() {   # helper PACKAGE-DIR PATH FUNCTION ARGS...: sets out, rc
  local package="$1" path="$2"; shift "$FIXED_ARGS"
  out="$(env "AGENT_KIT_PACKAGE_LIB=$package" "PATH=$path" "$BASH" -c \
    'source "$1"; shift; declare -F "$1" >/dev/null || exit "$0"; "$@"' "$NOT_DEFINED" "$lib" "$@" 2>/dev/null)"; rc=$?
  [ "$rc" -ne "$NOT_DEFINED" ] || fail "lib.sh has no function $1"
}
with_old="$tmp/8.16.0:$tmp/nogl"
helper "$tmp/pkg" "$with_old" gitleaks_program; check "packaged and on PATH" "$EXIT_OK" "$rc"; eq "the packaged one wins" "$tmp/pkg/bin/gitleaks" "$out"
helper "$tmp/pkg" "$tmp/nogl" gitleaks_program; check "packaged only" "$EXIT_OK" "$rc"; eq "packaged only" "$tmp/pkg/bin/gitleaks" "$out"
helper "$tmp/no-package" "$with_old" gitleaks_program; check "on PATH only" "$EXIT_OK" "$rc"; eq "on PATH only" "$tmp/8.16.0/gitleaks" "$out"
mkdir -p "$tmp/plainfile/bin" "$tmp/folder/bin/gitleaks"; echo x >"$tmp/plainfile/bin/gitleaks"
helper "$tmp/plainfile" "$with_old" gitleaks_program; eq "a packaged file that cannot run is passed over" "$tmp/8.16.0/gitleaks" "$out"
helper "$tmp/folder" "$with_old" gitleaks_program; eq "a packaged folder is passed over" "$tmp/8.16.0/gitleaks" "$out"
helper "$tmp/no-package" "$tmp/nogl" gitleaks_program; [ "$rc" -ne 0 ] || fail "no gitleaks anywhere: success"; eq "no gitleaks anywhere: prints nothing" "" "$out"
helper "$tmp/no-package" "$PATH" gitleaks_has_command "$tmp/8.16.0/gitleaks" detect; check "old has detect" "$EXIT_OK" "$rc"
helper "$tmp/no-package" "$PATH" gitleaks_has_command "$tmp/8.16.0/gitleaks" stdin; [ "$rc" -ne 0 ] || fail "8.16 is said to have stdin"
helper "$tmp/no-package" "$PATH" gitleaks_has_command "$new_gitleaks" stdin; check "a new one has stdin" "$EXIT_OK" "$rc"

# --- scan-text --------------------------------------------------------------------------------------------------------------
# run PATH CWD NAME FILE...: sets out, err, rc
run() {
  local path="$1" cwd="$2"; shift "$FIXED_ARGS"
  out="$(cd "$cwd" && PATH="$path" "$scan" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"
  lacks "no matched text in the output" "$fake_secret" "$out$err"
}
text() { printf '%s' "$2" >"$tmp/plain/$1"; }   # text FILE CONTENT, without a line end of its own
text clean $'A clean title\n\nA clean body.\n'
text first "$fake_secret"$'\n'
text third $'one\ntwo\n'"then $fake_secret"
text allow "$fake_secret gitleaks:allow"$'\n'
text after $'a gitleaks:allow note\n\n'"$fake_secret # gitleaks:allow"$'\nlast '"$fake_secret"$'\n'
text harmless $'write gitleaks:allow behind a line\n'
text program $'\177ELF\002\001\001 '"$fake_secret"$'\n'
printf '.*\n' >"$tmp/hostile/.gitleaksignore"
printf '[allowlist]\nregexes = [".*"]\n' >"$tmp/hostile/.gitleaks.toml"
printf '%s' "$fake_secret" >"$tmp/hostile/relative"

old_release() {   # old_release LABEL FOLDER-WITH-gitleaks
  local label="$1" path="$2:$tmp/nogl" before
  run "$path" "$tmp/plain" title clean; check "$label, clean text" "$EXIT_OK" "$rc"; eq "$label, clean text: output" "" "$out$err"
  run "$path" "$tmp/plain" title first; check "$label, a secret" "$EXIT_HIT" "$rc"; eq "$label, a secret" "title, line 1: secret" "$out"
  run "$path" "$tmp/plain" title clean description third; check "$label, two texts" "$EXIT_HIT" "$rc"
  eq "$label, two texts" "description, line 3: secret" "$out"
  before="$(cat "$tmp/plain/allow")"
  run "$path" "$tmp/plain" title allow; check "$label, an allow comment" "$EXIT_HIT" "$rc"; eq "$label, an allow comment" "title, line 1: secret" "$out"
  eq "$label: the caller's file is left as it was" "$before" "$(cat "$tmp/plain/allow")"
  run "$path" "$tmp/plain" body after; check "$label, lines after an allow comment" "$EXIT_HIT" "$rc"
  eq "$label, lines after an allow comment" "body, line $AFTER_ALLOW: secret"$'\n'"body, line $LAST_LINE: secret" "$out"
  run "$path" "$tmp/plain" body harmless; check "$label, the words alone" "$EXIT_OK" "$rc"; eq "$label, the words alone: output" "" "$out$err"
  run "$path" "$tmp/plain" title program; check "$label, a text that opens like a program" "$EXIT_HIT" "$rc"
  run "$path" "$tmp/hostile" title relative; check "$label, a folder that ignores everything" "$EXIT_HIT" "$rc"
  eq "$label, a folder that ignores everything" "title, line 1: secret" "$out"
  GITLEAKS_CONFIG="$tmp/hostile/.gitleaks.toml" GITLEAKS_CONFIG_TOML="$(cat "$tmp/hostile/.gitleaks.toml")" \
    run "$path" "$tmp/hostile" title relative
  check "$label, the GITLEAKS_CONFIG variables" "$EXIT_HIT" "$rc"
}
: >"$tmp/8.16.0/log"
old_release "stand-in 8.16.0" "$tmp/8.16.0"
scans="$(grep -F -- '--report-path' "$tmp/8.16.0/log")"
[ -n "$scans" ] || fail "stand-in 8.16.0: no scan reached it"
eq "stand-in 8.16.0: every scan runs in an empty folder" "" "$(grep -v '^cwd-entries=0 ' <<<"$scans")"
# one probe for a call of scan-text, however many texts it has
: >"$tmp/8.16.0/log"
run "$tmp/8.16.0:$tmp/nogl" "$tmp/plain" title clean description clean
check "8.16, two clean texts" "$EXIT_OK" "$rc"
eq "8.16: one probe and one scan for each text" "$PROBE_AND_TWO_SCANS" "$(grep -c ' detect --no-git ' "$tmp/8.16.0/log")"

# a release that reads in pieces loses a secret across two reads, so nothing it says counts
text boundary "$(printf '%*s' "$BEFORE_BOUNDARY" '' | tr ' ' .) $fake_secret"$'\n'
for name in boundary clean first; do
  run "$tmp/8.18.4:$tmp/nogl" "$tmp/plain" title "$name"; check "reads in pieces, $name" "$EXIT_CANNOT" "$rc"
  eq "reads in pieces, $name: no result" "" "$out"
  contains "reads in pieces, $name: says why" "reads a file in pieces" "$err"
  contains "reads in pieces, $name: says what to install" "$NEEDED_NEWER" "$err"
done
helper "$tmp/no-package" "$PATH" gitleaks_can_scan "$tmp/8.16.0/gitleaks"; check "8.16 can scan" "$EXIT_OK" "$rc"
helper "$tmp/no-package" "$PATH" gitleaks_can_scan "$new_gitleaks"; check "a new one can scan" "$EXIT_OK" "$rc"
helper "$tmp/no-package" "$PATH" gitleaks_can_scan "$tmp/8.18.4/gitleaks"; [ "$rc" -ne 0 ] || fail "a reader in pieces can scan"
if [ -n "${AGENT_KIT_TEST_OLD_GITLEAKS:-}" ]; then
  mkdir -p "$tmp/real"; ln -s "$AGENT_KIT_TEST_OLD_GITLEAKS" "$tmp/real/gitleaks"
  old_release "real $AGENT_KIT_TEST_OLD_GITLEAKS" "$tmp/real"
fi

# --- the scan of staged files (kit/bin/stages/feature-docs) ------------------------------------------------------------------
grep -q 'gitleaks_scan_staged' "$src/kit/bin/stages/feature-docs" || fail "feature-docs does not use the kit's staged scan"
repo="$tmp/repo"; git init -q "$repo"
staged() {   # staged CONTENT
  printf '%s\n' "$1" >"$repo/file"; git -C "$repo" add file
}
staged_scan() {   # staged_scan PATH: sets rc, err
  (cd "$repo" && PATH="$1" "$BASH" -c 'source "$1"; gitleaks_scan_staged' _ "$lib") >"$tmp/out" 2>"$tmp/err"; rc=$?; err="$(cat "$tmp/err")"
  lacks "no matched text in the staged scan" "$fake_secret" "$(cat "$tmp/out")$err"
}
staged_release() {   # staged_release LABEL PATH
  local label="$1" path="$2" index
  staged clean; staged_scan "$path"; check "$label, staged clean" "$EXIT_OK" "$rc"
  staged "$fake_secret"; staged_scan "$path"; check "$label, a staged secret" "$EXIT_HIT" "$rc"
  staged "$fake_secret gitleaks:allow"; staged_scan "$path"; check "$label, a staged allow comment" "$EXIT_OK" "$rc"
  staged "$fake_secret"
  index="$tmp/index"; cp "$repo/.git/index" "$index"; echo junk >"$repo/.git/index"
  staged_scan "$path"; check "$label, git fails" "$EXIT_HIT" "$rc"
  cp "$index" "$repo/.git/index"
}
: >"$tmp/8.16.0/log"
staged_release "stand-in 8.16.0" "$tmp/8.16.0:$tmp/nogl"
grep -q 'protect --staged' "$tmp/8.16.0/log" || fail "8.16 is not asked through protect"
# `protect` does not cut the diff, so a release that reads files in pieces still checks staged files
staged_release "stand-in 8.18.4" "$tmp/8.18.4:$tmp/nogl"
[ -z "${AGENT_KIT_TEST_OLD_GITLEAKS:-}" ] || staged_release "real $AGENT_KIT_TEST_OLD_GITLEAKS" "$tmp/real:$tmp/nogl"
: >"$tmp/pkg/log"
AGENT_KIT_PACKAGE_LIB="$tmp/pkg" staged_release "packaged" "$tmp/nogl"
grep -q '^git --staged' "$tmp/pkg/log" || fail "a new gitleaks is not asked through git"
staged clean; staged_scan "$tmp/nogl"; [ "$rc" -ne 0 ] || fail "staged scan without gitleaks: success"
contains "staged scan without gitleaks" "gitleaks: command not found" "$err"

# too old for both ways
for name in clean first; do
  run "$tmp/8.10.0:$tmp/nogl" "$tmp/plain" title "$name"; check "8.10, $name" "$EXIT_CANNOT" "$rc"; eq "8.10, $name: no result" "" "$out"
  contains "8.10, $name: says it is too old" "too old" "$err"; contains "8.10, $name: says what it needs" "$NEEDED_VERSION" "$err"
done

# the packaged program is the one that scans, also with none on PATH
: >"$tmp/pkg/log"
AGENT_KIT_PACKAGE_LIB="$tmp/pkg" run "$tmp/nogl" "$tmp/plain" title first
check "packaged, none on PATH" "$EXIT_HIT" "$rc"; eq "packaged, none on PATH" "title, line 1: secret" "$out"
# a release that has `stdin` is used as before
grep -q '^stdin .*--ignore-gitleaks-allow' "$tmp/pkg/log" || fail "a new gitleaks is not asked through stdin"
run "$tmp/nogl" "$tmp/plain" title clean; check "no gitleaks at all" "$EXIT_CANNOT" "$rc"; contains "no gitleaks at all" "gitleaks is not installed" "$err"
exit "$fails"
