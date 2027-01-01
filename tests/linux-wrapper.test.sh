#!/usr/bin/env bash
# The Linux package's command, packaging/linux/agent-kit.sh, and the package mode of agent-kit. Bundles are made here the
# way the packages carry them: main and version tags. Nothing may reach the network.
# Usage: bash tests/linux-wrapper.test.sh
# reads: packaging/linux/agent-kit.sh packaging/lib.sh agent-kit install.sh tests/linux/build.sh tests/linux/common.sh .github/workflows/linux-package-tests.yml
# shellcheck source=lib/dist.sh
source "$(dirname "$0")/lib/dist.sh"

readonly BEFORE_PACKAGES=v8.9.0 V1=v9.0.0 V2=v9.0.1 V3_RC=v9.0.2-rc1 V3=v9.0.2
readonly NONE_YET="no accounts yet" REMOVE_LINE="Remove the command too:" REINSTALL="reinstall the agent-kit package"
readonly NONE_FOUND="found none of Claude Code, Codex, Antigravity or Grok"
readonly NET_ORIGIN=https://example.invalid/agent-kit.git DEAD_PROXY=http://127.0.0.1:1
readonly CUT_BYTES=2000 BARRIER_TRIES=50 ROUNDS=3 SETTLE_SECONDS=1 ARGS_BEFORE_TAGS=2 BOTH=2
readonly PACKAGE_MANAGERS="apt-get dnf zypper apk" CODING_TOOLS="claude codex grok agy"

setup_home
dist="$tmp/dist"
copy_checkout "$dist"
# A launcher from before the packages does not know AGENT_KIT_FROM_PACKAGE.
cp "$dist/agent-kit" "$tmp/launcher"
grep -v AGENT_KIT_FROM_PACKAGE "$tmp/launcher" >"$dist/agent-kit"
gitc -C "$dist" commit -qam "$BEFORE_PACKAGES"; gitc -C "$dist" tag "$BEFORE_PACKAGES"
cp "$tmp/launcher" "$dist/agent-kit"
gitc -C "$dist" commit -qam "$V1"; gitc -C "$dist" tag "$V1"
# next_version TAG: one more commit on main, tagged.
next_version() {
  echo "$1" >"$dist/kit/release-$1.txt"
  git -C "$dist" add -A; gitc -C "$dist" commit -qm "$1"; gitc -C "$dist" tag "$1"
}
next_version "$V2"; next_version "$V3_RC"; next_version "$V3"
git clone -q --mirror "$dist" "$tmp/bundler.git"
git -C "$tmp/bundler.git" symbolic-ref HEAD refs/heads/main

# make_bundle FILE NEWEST TAG...: main at NEWEST, with these tags. FILE is replaced in one step, as a package does.
make_bundle() {
  local file="$1" newest="$2" tag refs=(); shift "$ARGS_BEFORE_TAGS"
  for tag in "$@"; do refs+=("refs/tags/$tag"); done
  git -C "$tmp/bundler.git" update-ref refs/heads/main "$(git -C "$dist" rev-parse "$newest^{commit}")"
  git -C "$tmp/bundler.git" bundle create --quiet "$file.new" HEAD refs/heads/main "${refs[@]}" 2>/dev/null ||
    { fail "fixture: no bundle for $*"; return; }
  mv "$file.new" "$file"
}

mkdir -p "$tmp/share" "$tmp/usrbin" "$tmp/spy"
bundle="$tmp/share/agent-kit.bundle"
source_dir="$home/.local/share/agent-kit/source"
link="$home/.local/bin/agent-kit"
export AGENT_KIT_BUNDLE="$bundle"
# No network: git may use local files only, and any web request meets a closed port.
export GIT_ALLOW_PROTOCOL=file http_proxy="$DEAD_PROXY" https_proxy="$DEAD_PROXY" ALL_PROXY="$DEAD_PROXY"
base_path="$PATH"

# A git that records what it was asked to do.
real_git="$(command -v git)"
printf '#!/bin/sh\necho "$*" >>"%s"\nexec "%s" "$@"\n' "$tmp/git.log" "$real_git" >"$tmp/spy/git"
chmod +x "$tmp/spy/git"
spy_on() { : >"$tmp/git.log"; PATH="$tmp/spy:$base_path"; }
spy_off() { sleep "$SETTLE_SECONDS"; PATH="$base_path"; }   # a background fetch gets time to show
fetched() { grep -qE '(^| )fetch( |$)' "$tmp/git.log"; }

# A claude that says whether the package variable reached it.
printf '#!/bin/sh\necho "STUB claude FROM_PACKAGE=${AGENT_KIT_FROM_PACKAGE-unset} args=$*"\n' >"$tmp/stubs/claude"

fresh_home() {
  chmod -R u+w "$home" 2>/dev/null; rm -rf "$home"; mkdir -p "$home"
  git config --file "$GIT_CONFIG_GLOBAL" gc.auto 0; git config --file "$GIT_CONFIG_GLOBAL" maintenance.auto false
}
run() { (cd "$tmp/proj" && run_bounded "$@" </dev/null 2>&1); }
kit() { run bash "$source_dir/agent-kit" "$@"; }
packaged() { AGENT_KIT_FROM_PACKAGE=1 kit "$@"; }
tags_of() { git -C "$source_dir" for-each-ref --format='%(refname:short) %(objectname)' refs/tags | LC_ALL=C sort; }
bundle_tags() { git ls-remote --tags --refs "$bundle" | awk '{ sub("refs/tags/", "", $2); print $2, $1 }' | LC_ALL=C sort; }
# The commits, not the tag names: a downgrade takes the newer tag away and the checkout stays on its commit.
head_commit() { git -C "$source_dir" rev-parse HEAD 2>/dev/null; }
commit_of() { git -C "$dist" rev-parse "$1^{commit}"; }
origin_url() { git -C "$source_dir" remote get-url origin 2>/dev/null; }
release_of() { jq -r .release "$home/.$1/.agent-kit/manifest.json" 2>/dev/null; }
same() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }

# tool_free DIR: every program on PATH, linked into DIR, without the package managers and the coding tools.
tool_free() {
  local dir file name folders
  mkdir -p "$1"
  IFS=: read -r -a folders <<<"$base_path"
  for dir in "${folders[@]}"; do
    [ "$dir" != "$tmp/stubs" ] || continue
    for file in "$dir"/*; do
      name="${file##*/}"
      case " $PACKAGE_MANAGERS $CODING_TOOLS " in *" $name "*) continue ;; esac
      [ ! -x "$file" ] || [ -e "$1/$name" ] || [ -L "$1/$name" ] || ln -s "$file" "$1/$name"
    done
  done
}
tool_free "$tmp/bare"

# =====================================================================================================================
# agent-kit in package mode, without the wrapper
# =====================================================================================================================
make_bundle "$bundle" "$V1" "$V1"
# download_at TAG: a download as install.sh leaves it, checked out at TAG.
download_at() {
  mkdir -p "$(dirname "$source_dir")"
  git clone -q -b main "$bundle" "$source_dir"
  git -C "$source_dir" checkout -q "$1"
}

fresh_home; download_at "$V1"
out="$(packaged setup)"; ok_exit "package setup" 0 $?
same "package setup installs" "$V1" "$(release_of claude-main)"
[ ! -e "$link" ] && [ ! -L "$link" ] || fail "package setup made a link in ~/.local/bin"
lacks "package setup" "Start it with: $link" "$out"

if [ ! -f /etc/apt/sources.list.d/agent-kit.sources ] && [ ! -f /etc/yum.repos.d/agent-kit.repo ]; then
  contains "package update without a repository says where a newer package is" "releases/latest" "$(packaged update)"
fi
lacks "update without a package" "releases/latest" "$(kit update)"

# On Alpine the repository is a line the user added, and it brings the updates. /etc is moved for this copy only.
alpine="$tmp/alpine"; mkdir -p "$alpine/etc/apk/keys" "$tmp/apk-bin"
printf '#!/bin/sh\nexit 0\n' >"$tmp/apk-bin/apk"; chmod +x "$tmp/apk-bin/apk"
sed "s|/etc/|$alpine/etc/|g" "$source_dir/agent-kit" >"$tmp/agent-kit-alpine"
alpine_update() { PATH="$tmp/apk-bin:$PATH" AGENT_KIT_FROM_PACKAGE=1 run bash "$tmp/agent-kit-alpine" update; }
echo "https://dl-cdn.alpinelinux.org/alpine/v3.22/main" >"$alpine/etc/apk/repositories"
contains "Alpine without the repository says where a newer package is" "releases/latest" "$(alpine_update)"
echo "https://packages.ai-crew.dev/apk/stable" >>"$alpine/etc/apk/repositories"
echo key >"$alpine/etc/apk/keys/agent-kit.rsa.pub"
out="$(alpine_update)"; ok_exit "update on Alpine" 0 $?
lacks "Alpine with the repository" "releases/latest" "$out"

rm -f "$home/.local/state/agent-kit/version-asked"
spy_on; out="$(packaged claude-main)"; ok_exit "package start" 0 $?; spy_off
contains "package start keeps the variable from the tool" "STUB claude FROM_PACKAGE=unset" "$out"
! fetched || fail "package start fetched in the background: $(cat "$tmp/git.log")"
rm -f "$home/.local/state/agent-kit/version-asked"
spy_on; kit claude-main >/dev/null; spy_off
fetched || fail "fixture: a start without a package no longer asks for versions"
# A download the package left alone still asks its own origin.
rm -f "$home/.local/state/agent-kit/version-asked"
git -C "$source_dir" remote set-url origin "$NET_ORIGIN"
spy_on; packaged claude-main >/dev/null; spy_off
fetched || fail "a start of a download with another origin no longer asks for versions"
git -C "$source_dir" remote set-url origin "$bundle"

# remove: the package manager found decides the words; the first of apt-get, dnf, zypper, apk wins.
remove_with() {   # remove_with WANTED MANAGER...
  local wanted="$1" name dir="$tmp/managers"; shift
  rm -rf "$dir"; mkdir -p "$dir"
  for name in "$@"; do printf '#!/bin/sh\nexit 0\n' >"$dir/$name"; chmod +x "$dir/$name"; done
  out="$(packaged add codex-main --no-brain)"; ok_exit "add before remove ($*)" 0 $?
  out="$(PATH="$dir:$tmp/stubs:$tmp/bare" packaged remove)"; ok_exit "remove with $*" 0 $?
  contains "remove with $*" "$REMOVE_LINE $wanted" "$out"
}
out="$(packaged remove codex-main)"; ok_exit "remove one of two" 0 $?
lacks "remove with an account left" "$REMOVE_LINE" "$out"
out="$(packaged remove)"; ok_exit "remove the rest" 0 $?
remove_with "sudo apt remove agent-kit" apt-get dnf zypper apk
remove_with "sudo dnf remove agent-kit" dnf zypper apk
remove_with "sudo zypper remove agent-kit" zypper apk
remove_with "apk del agent-kit" apk

# No coding tool: the same first words as before, then how to get one. For every kind of install.
for package in "" 1; do
  fresh_home; download_at "$V1"
  out="$(unset AGENT_KIT_TOOLS; PATH="$tmp/bare" AGENT_KIT_FROM_PACKAGE="$package" kit setup)"
  ok_exit "no coding tool (package='$package')" 1 $?
  for part in "$NONE_FOUND" "curl -fsSL https://claude.ai/install.sh | bash" https://github.com/openai/codex \
    https://docs.grok.com/build/overview https://antigravity.google/download "run agent-kit again"; do
    contains "no coding tool (package='$package')" "$part" "$out"
  done
done

# =====================================================================================================================
# The package's command
# =====================================================================================================================
if [ "$(uname -s)" != Linux ]; then incomplete "the package's command: Linux only"; finish; fi
wrapper="$src/packaging/linux/agent-kit.sh"
[ -f "$wrapper" ] || { fail "there is no packaging/linux/agent-kit.sh"; finish; }
command_path="$tmp/usrbin/agent-kit"
cp "$wrapper" "$command_path"; chmod +x "$command_path"
pkg() { run "$command_path" "$@"; }
pkg_stdout() { (cd "$tmp/proj" && run_bounded "$command_path" "$@" </dev/null 2>/dev/null); }
leftovers() { (cd "$(dirname "$source_dir")" 2>/dev/null && /bin/ls -A | grep -vx source); }
only_download() {
  [ -z "$(leftovers)" ] || fail "$1: left beside the download: $(leftovers)"
  [ ! -e "$source_dir/source" ] && [ -z "$(find "$source_dir" -mindepth 1 -maxdepth 1 -name 'source*')" ] ||
    fail "$1: a folder is nested in the download"
}

# --- first start, offline ---------------------------------------------------------------------------------------------
fresh_home; make_bundle "$bundle" "$V1" "$V1"
out="$(pkg accounts)"; ok_exit "first start" 0 $?
contains "first start" "$NONE_YET" "$out"
[ -d "$source_dir/.git" ] || { fail "first start made no download: $out"; finish; }
same "first start: origin" "$bundle" "$(origin_url)"
same "first start: tags" "$(bundle_tags)" "$(tags_of)"
only_download "first start"
out="$(pkg setup)"; ok_exit "offline setup" 0 $?
same "offline setup installs" "$V1" "$(release_of claude-main)"
same "offline setup installs" "$V1" "$(release_of codex-main)"
[ ! -e "$link" ] && [ ! -L "$link" ] || fail "offline setup made a link in ~/.local/bin"
out="$(pkg claude-main --flag 'two words')"; ok_exit "start through the package" 0 $?
contains "start through the package" "STUB claude FROM_PACKAGE=unset args=--flag two words" "$out"
spy_on; pkg claude-main >/dev/null; spy_off
! fetched || fail "a start with an unchanged package fetched: $(cat "$tmp/git.log")"

# --- a newer package, update, then an older package -------------------------------------------------------------------
make_bundle "$bundle" "$V2" "$V1" "$V2"
out="$(pkg claude-main)"; ok_exit "start after an upgrade" 0 $?
contains "start after an upgrade" "$V2 is out (you have $V1). Run: agent-kit update" "$out"
contains "start after an upgrade" "STUB claude" "$out"
same "upgrade: tags" "$(bundle_tags)" "$(tags_of)"
same "upgrade: the checked-out version stays" "$(commit_of "$V1")" "$(head_commit)"
same "upgrade: the account stays" "$V1" "$(release_of claude-main)"
spy_on; pkg claude-main >/dev/null; spy_off
! fetched || fail "a second start after an upgrade fetched again: $(cat "$tmp/git.log")"
out="$(pkg update)"; ok_exit "update" 0 $?
same "update" "$V2" "$(release_of claude-main)"
same "update" "$V2" "$(release_of codex-main)"

make_bundle "$bundle" "$V1" "$V1"
out="$(pkg accounts)"; ok_exit "start after a downgrade" 0 $?
same "downgrade: tags" "$(bundle_tags)" "$(tags_of)"
same "downgrade: the checked-out version stays" "$(commit_of "$V2")" "$(head_commit)"
out="$(pkg update)"; ok_exit "update after a downgrade" 0 $?
same "update after a downgrade" "$V1" "$(release_of claude-main)"
same "update after a downgrade" "$V1" "$(release_of codex-main)"

# A tag that the package has on another commit moves in the download too.
git -C "$tmp/bundler.git" tag -f "$V1" "$(git -C "$dist" rev-parse "$V2^{commit}")" >/dev/null
make_bundle "$bundle" "$V2" "$V1"
git -C "$tmp/bundler.git" tag -f "$V1" "$(git -C "$dist" rev-parse "$V1^{commit}")" >/dev/null
out="$(pkg accounts)"; ok_exit "start after a moved tag" 0 $?
same "moved tag" "$(bundle_tags)" "$(tags_of)"

# --- a fetch that fails warns and still starts ------------------------------------------------------------------------
make_bundle "$bundle" "$V3" "$V1" "$V2" "$V3"
head -c "$(($(wc -c <"$bundle") - CUT_BYTES))" "$bundle" >"$bundle.cut"; mv "$bundle.cut" "$bundle"
tags_before="$(tags_of)"
out="$(pkg claude-main)"; ok_exit "start with a fetch that fails" 0 $?
contains "a failing fetch still starts" "STUB claude" "$out"
contains "a failing fetch warns" "agent-kit: " "$out"
same "a failing fetch changes no tag" "$tags_before" "$(tags_of)"

# --- no bundle, or one that cannot be read ----------------------------------------------------------------------------
rm -f "$bundle"
out="$(pkg claude-main)"; ok_exit "no bundle, with a download" 0 $?
contains "no bundle, with a download" "STUB claude" "$out"
printf 'not a bundle\n' >"$bundle"
out="$(pkg claude-main)"; ok_exit "unreadable bundle, with a download" 0 $?
contains "unreadable bundle, with a download" "STUB claude" "$out"
for kind in missing unreadable; do
  fresh_home; rm -f "$bundle"
  [ "$kind" = missing ] || printf 'not a bundle\n' >"$bundle"
  out="$(pkg accounts)"; ok_exit "$kind bundle, no download" 1 $?
  contains "$kind bundle, no download" "agent-kit: " "$out"
  contains "$kind bundle, no download" "$REINSTALL" "$out"
  [ ! -e "$source_dir" ] && [ -z "$(leftovers)" ] || fail "$kind bundle: something was left"
done

# A clone that breaks off leaves nothing, and the next start works.
fresh_home; make_bundle "$bundle" "$V1" "$V1"
cp "$bundle" "$tmp/whole.bundle"
head -c "$(($(wc -c <"$bundle") - CUT_BYTES))" "$tmp/whole.bundle" >"$bundle"
out="$(pkg accounts)" && fail "a broken clone is not an error: $out"
[ ! -e "$source_dir" ] && [ -z "$(leftovers)" ] || fail "a broken clone left something: $(leftovers)"
cp "$tmp/whole.bundle" "$bundle"
out="$(pkg accounts)"; ok_exit "start after a broken clone" 0 $?
contains "start after a broken clone" "$NONE_YET" "$out"

# --- two first starts at once -----------------------------------------------------------------------------------------
# This git holds each clone until the other one is done too, so both starts have seen that there is no download.
mkdir -p "$tmp/slow"
cat >"$tmp/slow/git" <<STUB
#!/usr/bin/env bash
case " \$* " in *" clone "*) ;; *) exec "$real_git" "\$@" ;; esac
"$real_git" "\$@"; code=\$?
touch "$tmp/barrier/\$\$"
for ((i = 0; i < $BARRIER_TRIES; i++)); do
  [ "\$(/bin/ls "$tmp/barrier" | wc -l)" -lt $BOTH ] || break
  sleep 0.1
done
exit \$code
STUB
chmod +x "$tmp/slow/git"
for ((round = 0; round < ROUNDS; round++)); do
  fresh_home; rm -rf "$tmp/barrier"; mkdir "$tmp/barrier"
  PATH="$tmp/slow:$base_path" pkg accounts >"$tmp/first.out" & first=$!
  PATH="$tmp/slow:$base_path" pkg accounts >"$tmp/second.out" & second=$!
  wait "$first"; ok_exit "parallel start, first" 0 $?
  wait "$second"; ok_exit "parallel start, second" 0 $?
  contains "parallel start, first" "$NONE_YET" "$(cat "$tmp/first.out")"
  contains "parallel start, second" "$NONE_YET" "$(cat "$tmp/second.out")"
  only_download "parallel start"
  [ -f "$source_dir/agent-kit" ] || fail "parallel start: the download is not whole"
done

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
