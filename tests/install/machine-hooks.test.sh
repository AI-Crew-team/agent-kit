#!/usr/bin/env bash
# kit/bin/install's optional machine step adds the kit's hooks to Git's template for new repos.
# HOME and Git's global config point into a temp folder.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig" XDG_CONFIG_HOME="$HOME/.config"
unset AGENT_KIT_MACHINE_HOOKS CLAUDE_CONFIG_DIR
prof="$tmp/profile"; mkdir -p "$prof"
inst() { "$src/kit/bin/install" --profile "$prof" --no-brain --no-projects "$@" 2>&1; }
tdir="$XDG_CONFIG_HOME/git/template"
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

opted_out() {
  local mode="$1" out rc hook
  out="$(inst)"; rc=$?; check "$mode install" 0 "$rc"
  is "$mode: init.templateDir not set" "" "$(git config --global --get init.templateDir)"
  lacks "$mode: no Git template setup" "git:" "$out"
  git init -q -b main "$tmp/new-$mode"
  for hook in commit-msg pre-push; do
    [ ! -e "$tmp/new-$mode/.git/hooks/$hook" ] || {
      echo "  $mode: an unrelated new repo got a $hook hook"
      fails=$((fails+1))
    }
  done
}
opted_out unset
AGENT_KIT_MACHINE_HOOKS=off opted_out off

out="$(AGENT_KIT_MACHINE_HOOKS=on inst --dry-run)"; rc=$?; check "dry run" 0 "$rc"
contains "dry run: says what git lacks" "git: git has no init.templateDir" "$out"
is "dry run: init.templateDir not set" "" "$(git config --global --get init.templateDir)"

out="$(AGENT_KIT_MACHINE_HOOKS=on inst)"; rc=$?; check "install" 0 "$rc"
is "install: init.templateDir" "$tdir" "$(git config --global --get init.templateDir)"
cmp -s "$src/kit/templates/git-hooks/commit-msg" "$tdir/hooks/commit-msg" || { echo "  install: the template hook is missing"; fails=$((fails+1)); }
contains "install: says the template has the hook" "now has the kit's commit-msg hook" "$out"
git init -q -b main "$tmp/new"
for hook in commit-msg pre-push; do
  [ -x "$tmp/new/.git/hooks/$hook" ] || { echo "  a repo made after install has no $hook hook"; fails=$((fails+1)); }
done

out="$(AGENT_KIT_MACHINE_HOOKS=on inst)"; rc=$?; check "rerun" 0 "$rc"
lacks "rerun: no git line" "git:" "$out"

out="$(AGENT_KIT_MACHINE_HOOKS=on inst --uninstall)"; rc=$?; check "uninstall" 0 "$rc"
is "uninstall leaves init.templateDir" "$tdir" "$(git config --global --get init.templateDir)"

custom="$tmp/custom-template"
mkdir -p "$custom/hooks"
printf '#!/bin/sh\nexit 0\n' >"$custom/hooks/commit-msg"
chmod +x "$custom/hooks/commit-msg"
cp "$custom/hooks/commit-msg" "$tmp/custom-hook"
git config --global init.templateDir "$custom"
out="$(AGENT_KIT_MACHINE_HOOKS=on inst)"; rc=$?; check "install with a user-owned hook" 0 "$rc"
is "user-owned template stays configured" "$custom" "$(git config --global --get init.templateDir)"
cmp -s "$tmp/custom-hook" "$custom/hooks/commit-msg" || {
  echo "  install: the user-owned hook was changed"
  fails=$((fails+1))
}

exit "$fails"
