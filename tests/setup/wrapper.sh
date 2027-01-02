# Shared set-up of the Linux package command's suites: the bundles, the homes and the helpers. Sourced, not run.
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154 # the suites read and set these
source "$(dirname "${BASH_SOURCE[0]}")/../lib/dist.sh"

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

# for the cases of the command
pkg() { run "$command_path" "$@"; }
pkg_stdout() { (cd "$tmp/proj" && run_bounded "$command_path" "$@" </dev/null 2>/dev/null); }
leftovers() { (cd "$(dirname "$source_dir")" 2>/dev/null && /bin/ls -A | grep -vx source); }
only_download() {
  [ -z "$(leftovers)" ] || fail "$1: left beside the download: $(leftovers)"
  [ ! -e "$source_dir/source" ] && [ -z "$(find "$source_dir" -mindepth 1 -maxdepth 1 -name 'source*')" ] ||
    fail "$1: a folder is nested in the download"
}
