#!/usr/bin/env bash
# The Linux package's command on an account that has a download already: one from install.sh or Homebrew, and a start from a
# git hook. The rest is in tests/linux-wrapper.test.sh.
# Usage: bash tests/linux-wrapper-takeover.test.sh
# reads: packaging/linux/agent-kit.sh packaging/lib.sh agent-kit install.sh tests/linux/build.sh tests/linux/common.sh .github/workflows/linux-package-tests.yml
# shellcheck source=setup/wrapper.sh
source "$(dirname "$0")/setup/wrapper.sh"

# =====================================================================================================================
# The package's command
# =====================================================================================================================
if [ "$(uname -s)" != Linux ]; then incomplete "the package's command: Linux only"; finish; fi
# shellcheck disable=SC2154 # src comes with setup/wrapper.sh
wrapper="$src/packaging/linux/agent-kit.sh"
[ -f "$wrapper" ] || { fail "there is no packaging/linux/agent-kit.sh"; finish; }
command_path="$tmp/usrbin/agent-kit"
cp "$wrapper" "$command_path"; chmod +x "$command_path"

# --- coming from install.sh or Homebrew -------------------------------------------------------------------------------
# other_download AT NEWEST TAG...: a download with these tags, checked out at AT, whose origin is on the network, and
# the link install.sh puts in place.
other_download() {
  local at="$1"; shift
  fresh_home; make_bundle "$tmp/old.bundle" "$@"
  mkdir -p "$(dirname "$source_dir")" "$(dirname "$link")"
  git clone -q -b main "$tmp/old.bundle" "$source_dir"
  git -C "$source_dir" checkout -q "$at"
  git -C "$source_dir" remote set-url origin "$NET_ORIGIN"
  ln -s "$source_dir/agent-kit" "$link"
}
# taken_over LABEL: the download now follows the package and nothing hides the package's command.
taken_over() {
  same "$1: origin" "$bundle" "$(origin_url)"
  same "$1: tags" "$(bundle_tags)" "$(tags_of)"
  [ ! -e "$link" ] && [ ! -L "$link" ] || fail "$1: the old link stays"
}
# left_alone LABEL: the download and its link are as they were; tags_before is from before the start.
left_alone() {
  same "$1: origin" "$NET_ORIGIN" "$(origin_url)"
  same "$1: tags" "$tags_before" "$(tags_of)"
  same "$1: link" "$source_dir/agent-kit" "$(readlink "$link")"
}

other_download "$V1" "$V1" "$V1"
make_bundle "$bundle" "$V2" "$V1" "$V2"
moved_path="$(dirname "$link"):$tmp/usrbin:$base_path"
same "fixture: the old link is first on PATH" "$link" "$(PATH="$moved_path" command -v agent-kit)"
out="$(PATH="$moved_path" pkg accounts)"; ok_exit "move from install.sh" 0 $?
contains "move from install.sh" "$NONE_YET" "$out"
contains "move from install.sh says the link is gone" ".local/bin/agent-kit" "$out"
taken_over "move from install.sh"
same "move from install.sh: the checked-out version stays" "$(commit_of "$V1")" "$(head_commit)"
same "move from install.sh: agent-kit is now the package's" "$command_path" "$(PATH="$moved_path" command -v agent-kit)"
out="$(pkg accounts)"; ok_exit "second start after the move" 0 $?
lacks "second start after the move" ".local/bin/agent-kit" "$out"

# A launcher from before the packages links itself at every setup: with `setup`, with the first start of a tool, and
# again when the accounts are there.
for words in setup claude "accounts setup setup"; do
  other_download "$BEFORE_PACKAGES" "$BEFORE_PACKAGES" "$BEFORE_PACKAGES"
  make_bundle "$bundle" "$V2" "$BEFORE_PACKAGES" "$V2"
  for word in $words; do
    git -C "$source_dir" checkout -q "$BEFORE_PACKAGES"
    out="$(PATH="$moved_path" AGENT_KIT_TOOLS=claude pkg "$word")"; ok_exit "an old launcher, $words" 0 $?
  done
  taken_over "an old launcher, $words"
  same "an old launcher, $words: the account" "$V2" "$(release_of claude-main)"
done
git -C "$source_dir" checkout -q "$BEFORE_PACKAGES"
out="$(pkg remove)"; ok_exit "remove with an old launcher" 0 $?
lacks "remove with an old launcher" "brew" "$out"

other_download "$V2" "$V2" "$V1" "$V2"
make_bundle "$bundle" "$V2" "$V1" "$V2"
pkg accounts >/dev/null; ok_exit "move with the same version" 0 $?
taken_over "same version"

other_download "$V3_RC" "$V3_RC" "$V1" "$V3_RC"
make_bundle "$bundle" "$V3" "$V1" "$V3"
pkg accounts >/dev/null; ok_exit "move from a test version to its release" 0 $?
taken_over "a test version sorts before its release"

# newer_stays LABEL DOWNLOAD_VERSION PACKAGE_VERSION: after other_download and make_bundle.
newer_stays() {
  tags_before="$(tags_of)"
  out="$(pkg accounts)"; ok_exit "$1" 0 $?
  contains "$1: still starts" "$NONE_YET" "$out"
  for part in "$2" "$3" package; do contains "$1: message" "$part" "$out"; done
  lacks "$1: the message is on stderr" "$3" "$(pkg_stdout accounts)"
  left_alone "$1"
}
other_download "$V2" "$V2" "$V1" "$V2"
make_bundle "$bundle" "$V1" "$V1"
newer_stays "a newer download" "$V2" "$V1"
other_download "$V3" "$V3" "$V1" "$V3"
make_bundle "$bundle" "$V3_RC" "$V1" "$V3_RC"
newer_stays "a release against its test version" "$V3" "$V3_RC"
other_download "$V1" "$V3" "$V1" "$V3"
make_bundle "$bundle" "$V2" "$V1" "$V2"
newer_stays "a download with a newer tag" "$V3" "$V2"

# --- started from a git hook --------------------------------------------------------------------------------------------
# A hook gets GIT_DIR and friends. With them set, every git call of the command would act on the project of the hook.
foreign="$tmp/foreign"
git init -q "$foreign"; echo mine >"$foreign/file"; git -C "$foreign" add -A; gitc -C "$foreign" commit -qm mine
gitc -C "$foreign" tag v1.0.0
for variable in "GIT_DIR=$foreign/.git" "GIT_WORK_TREE=$foreign"; do
  before="$(snapshot "$foreign")"
  other_download "$V1" "$V1" "$V1"
  make_bundle "$bundle" "$V2" "$V1" "$V2"
  out="$(export "${variable?}"; pkg accounts)"; ok_exit "start with ${variable%%=*} set" 0 $?
  taken_over "start with ${variable%%=*} set"
  fresh_home
  out="$(export "${variable?}"; pkg accounts)"; ok_exit "first start with ${variable%%=*} set" 0 $?
  same "first start with ${variable%%=*} set: origin" "$bundle" "$(origin_url)"
  same "${variable%%=*} set: the other repository is as it was" "$before" "$(snapshot "$foreign")"
done

# What is not the download's own link stays.
for kind in file link; do
  other_download "$V1" "$V1" "$V1"
  make_bundle "$bundle" "$V2" "$V1" "$V2"
  rm "$link"
  if [ "$kind" = file ]; then printf '#!/bin/sh\necho mine\n' >"$link"; chmod +x "$link"
  else ln -s "$tmp/stubs/codex" "$link"; fi
  before="$(cksum <"$link") $(readlink "$link")"
  pkg accounts >/dev/null; ok_exit "move with a foreign $kind" 0 $?
  same "a foreign $kind stays" "$before" "$(cksum <"$link") $(readlink "$link")"
  same "foreign $kind: origin" "$bundle" "$(origin_url)"
done

finish
