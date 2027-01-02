#!/usr/bin/env bash
# The Linux package's command, packaging/linux/agent-kit.sh, and the package mode of agent-kit. Bundles are made here the
# way the packages carry them: main and version tags. Nothing may reach the network.
# Usage: bash tests/linux-wrapper.test.sh
# reads: packaging/linux/agent-kit.sh packaging/lib.sh agent-kit install.sh tests/linux/build.sh tests/linux/common.sh .github/workflows/linux-package-tests.yml
# shellcheck source=setup/wrapper.sh
source "$(dirname "$0")/setup/wrapper.sh"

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
# shellcheck disable=SC2154 # src comes with setup/wrapper.sh
wrapper="$src/packaging/linux/agent-kit.sh"
[ -f "$wrapper" ] || { fail "there is no packaging/linux/agent-kit.sh"; finish; }
command_path="$tmp/usrbin/agent-kit"
cp "$wrapper" "$command_path"; chmod +x "$command_path"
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

finish
