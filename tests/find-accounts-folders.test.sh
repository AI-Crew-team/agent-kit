#!/usr/bin/env bash
# agent-kit finds the settings folders a person already has, on throwaway HOMEs: odd names and folders, tools that are missing, install.sh over an old download, a shared folder.
# Through agent-kit it runs kit/bin/install and kit/bin/update.
# reads: install.sh kit/bin/host/lanify kit/bin/host/lanify-folders
# shellcheck source=tests/setup/accounts.sh
source "$(dirname "$0")/setup/accounts.sh"
PICK_END_TENTHS=$ADD_END_TENTHS

# --- names that are no account names, and folders elsewhere (2) ------------------------------------------------------
new_home odd "odd home" claude codex grok
odd=("claude:$home/.claude-My_Work" "claude:$home/.claude-a.b" "claude:$home/.claude-two words" "codex:$home/.codex-Old"
  "claude:$tmp/odd/else where/claude's profile" "codex:$home/cfg/codex" "grok:$home/cfg/grok")
for item in "${odd[@]}"; do
  folder="${item#*:}"
  case "${item%%:*}" in claude) login "$folder/.credentials.json" ;; *) login "$folder/auth.json" ;; esac
done
export CLAUDE_CONFIG_DIR="$tmp/odd/else where/claude's profile" CODEX_HOME="$home/cfg/codex" GROK_HOME="$home/cfg/grok"
out="$(kit setup)"
[ ! -e "$accounts_file" ] || fail "2 odd folders: something was added without being asked"
if [ -n "$interactive" ]; then
  list_and_leave bash "$source_dir/agent-kit" setup
  shown_on_terminal="$picked"
  lacks "4 a tool whose folder is elsewhere gets no new account" "$NEW_ACCOUNT" "$rows"
fi
number=0
for item in "${odd[@]}"; do
  tool="${item%%:*}" folder="${item#*:}"; number=$((number + 1))
  [ -z "$interactive" ] || find_command "$shown_on_terminal" "$tool" "$folder" ||
    fail "2 the list run prints no command for $folder: $shown_on_terminal"
  if ! find_command "$out" "$tool" "$folder"; then fail "2 no command for $folder in: $out"; continue; fi
  cmd_args[0]="$tool-$HINT_NAME$number"
  added="$(kit add "${cmd_args[@]}")"; ok_exit "2 the printed command for $folder works ($added)" 0 $?
done

# --- variables that name an empty folder, another tool's ~/.gemini, grok profiles (1, 4) -----------------------------
new_home other home agy grok
put_file "$home/.gemini/settings.json" '{"theme":"dark"}'; login "$home/.gemini/oauth_creds.json"
login "$home/.grok/auth.json"; put_file "$home/.grok-two/config.toml" 'x = 1'
session "$home/.grok-three/sessions/s.jsonl"; put_file "$home/.grok-four/hooks/agent-kit.json" '{}'
mkdir -p "$home/empty-grok"
if [ -n "$interactive" ]; then
  PICK_END_TENTHS=$PICK_WAIT_TENTHS
  list_and_leave env "GROK_HOME=$home/empty-grok" bash "$source_dir/agent-kit"
  expect_row "1 grok" grok-main Grok "$TILDE/.grok"
  expect_row "1 grok, settings only" grok-two Grok "$TILDE/.grok-two"
  expect_row "1 grok, sessions only" grok-three Grok "$TILDE/.grok-three"
  expect_row "1 grok, the kit's hook only" grok-four Grok "$TILDE/.grok-four"
  rows_named antigravity-main | grep -qF "$NEW_ACCOUNT" ||
    fail "4 ~/.gemini of another tool is not Antigravity's: no new-account row in: $rows"
  [ "$(row_count)" = 5 ] || fail "1 grok: expected 5 rows: $rows"
  lacks "2 an empty variable folder gets no command" "empty-grok" "$picked"
fi

# --- tools that are not installed, or not supported here (10) --------------------------------------------------------
new_home absent home claude
login "$home/.claude/.credentials.json"; login "$home/.codex/auth.json"; login "$home/.codex-work/auth.json"
if [ -n "$interactive" ]; then
  list_and_leave bash "$source_dir/agent-kit"
  expect_row "10 the installed tool" claude-main "Claude Code" "$TILDE/.claude"
  [ "$(row_count)" = 1 ] || fail "10 a tool that is not installed is in the list: $rows"
  [ "$(plain <<<"$picked" | grep -c Codex)" = 1 ] || fail "10 not one line about Codex, which is not installed: $picked"
fi

new_home windows home claude agy
printf '#!/bin/sh\nfor last; do :; done\nprintf "%%s\\n" "$last"\n' >"$stubs/cygpath"; chmod +x "$stubs/cygpath"
login "$home/.claude-work/.credentials.json"; put_file "$home/.gemini/antigravity-cli/settings.json" '{}'
out="$(AGENT_KIT_OS=windows kit setup)"
grep -q 'Antigravity.*support' <<<"$out" || fail "10 Windows: Antigravity is not mentioned as unsupported: $out"
lacks "10 Windows: Antigravity is not offered" "$HINT antigravity" "$out"
find_command "$out" claude "$home/.claude-work" || fail "10 Windows: the Claude folder is not listed: $out"

# --- more marks of a folder in use -----------------------------------------------------------------------------------
new_home marks home codex grok agy
mkdir -p "$home/.codex-archived/archived_sessions" "$home/.grok-host/agent-host"
put_file "$home/.codex-hooked/hooks.json" '{}'
put_file "$home/.gemini/config/hooks.json" '{}'
out="$(kit setup)"
for item in codex:.codex-archived codex:.codex-hooked grok:.grok-host antigravity:.gemini; do
  tool="${item%%:*}" folder="${item#*:}"
  find_command "$out" "$tool" "$home/$folder" || fail "marks: $folder is not found as in use: $out"
done

# --- install.sh with a download that exists already ------------------------------------------------------------------
readonly REL_OLD=v9.1.0 REL_NEXT=v9.1.9 REL_NEW=v9.1.10 REL_TEST=v9.1.11-rc1 RAN=LAUNCHER-RAN
readonly RETRY_ADVICE=("could not download" "Check your connection")

# release REPO TEXT [TAG]: a commit on main whose launcher only says which one it is.
release() {
  printf '#!/usr/bin/env bash\necho "%s %s $*"\n' "$RAN" "$2" >"$1/agent-kit"
  git -C "$1" add -A; gitc -C "$1" commit -qm "$2"
  [ $# -lt 3 ] || gitc -C "$1" tag "$3"
}
# old_download LABEL ORIGIN-NAME [TAG]: a HOME whose download is on the one release its origin had. Sets work and origin.
old_download() {
  new_home "$1" home claude
  work="$tmp/$1/work" origin="$tmp/$1/$2"
  git init -q "$work"; git -C "$work" symbolic-ref HEAD refs/heads/main
  release "$work" old ${3:+"$3"}
  git clone -q --bare "$work" "$origin"
  git -C "$work" remote add origin "$origin"
  rm -rf "$source_dir"
  git clone -q "$origin" "$source_dir"
  [ -z "${3:-}" ] || git -C "$source_dir" checkout -q "$3"
}
publish_newer() {
  release "$work" next "$REL_NEXT"; release "$work" new "$REL_NEW"; release "$work" test "$REL_TEST"
  release "$work" unreleased
  git -C "$work" push -q origin main --tags
}
run_installer() { (cd "$tmp/proj" && detached env "AGENT_KIT_REPO=$origin" bash "$src/install.sh" </dev/null 2>&1); }
# runs_release LABEL TEXT TAG: the installer ran the launcher of that release, and the download is on it.
runs_release() {
  local out code
  out="$(run_installer)"; code=$?
  ok_exit "$1" 0 "$code"
  contains "$1: setup runs the newest launcher" "$RAN $2 setup" "$out"
  [ "$(git -C "$source_dir" rev-parse HEAD)" = "$(git -C "$work" rev-parse "$3^{commit}")" ] ||
    fail "$1: the download is not on $3"
}

old_download update releases.git "$REL_OLD"; publish_newer
runs_release "install.sh updates the download first" new "$REL_NEW"

old_download package releases.bundle "$REL_OLD"; publish_newer
runs_release "install.sh takes a test version from a .bundle origin" test "$REL_TEST"

old_download offline releases.git "$REL_OLD"
git -C "$source_dir" remote set-url origin "$tmp/offline/gone.git"
out="$(run_installer)"; code=$?
[ "$code" -ne 0 ] || fail "install.sh, failed fetch: exit 0"
for advice in "${RETRY_ADVICE[@]}"; do contains "install.sh, failed fetch" "$advice" "$out"; done
lacks "install.sh, failed fetch: no setup" "$RAN" "$out"

old_download untagged releases.git
before="$(git -C "$source_dir" rev-parse HEAD)"
release "$work" unreleased; git -C "$work" push -q origin main
out="$(run_installer)"; code=$?
ok_exit "install.sh, no release tag" 0 "$code"
contains "install.sh, no release tag: goes on" "$RAN old setup" "$out"
[ "$before" = "$(git -C "$source_dir" rev-parse HEAD)" ] || fail "install.sh, no release tag: the download moved"

# --- one folder that two tools see as theirs -------------------------------------------------------------------------
# shared_folder LABEL: ~/.codex-work and ~/.grok-work are links to one folder with a login.
shared_folder() {
  new_home "$1" home claude codex grok
  login "$tmp/$1/shared/auth.json"
  ln -s "$tmp/$1/shared" "$home/.codex-work"; ln -s "$tmp/$1/shared" "$home/.grok-work"
}

shared_folder shared
out="$(kit accounts)"
expect_unconnected "shared folder, accounts" "$out" "$TILDE/.codex-work" Codex
lacks "shared folder, accounts: listed once" .grok-work "$out"
out="$(kit setup)"
find_command "$out" codex "$home/.codex-work" || fail "shared folder, no terminal: no codex command: $out"
lacks "shared folder, no terminal: listed once" grok-work "$out"
if [ -n "$interactive" ]; then
  PICK_END_TENTHS=$PICK_WAIT_TENTHS
  list_and_leave bash "$source_dir/agent-kit" setup
  expect_row "shared folder, picker" codex-work Codex "$TILDE/.codex-work"
  no_row "shared folder, picker: listed once" grok-work
  rows_named grok-main | grep -qF "$NEW_ACCOUNT" ||
    fail "shared folder, picker: Grok lost its only folder but gets no new account: $rows"
fi
out="$(AGENT_KIT_TOOLS="codex grok" kit setup)"; code=$?
ok_exit "shared folder, AGENT_KIT_TOOLS ($out)" 0 "$code"
[ "$(account_names)" = "codex-work grok-main " ] || fail "shared folder, AGENT_KIT_TOOLS: accounts are '$(account_names)'"

shared_folder sharedbare
out="$(kit add claude-first --no-brain)"; ok_exit "fixture: shared folder, first account ($out)" 0 $?
out="$(kit)"
has_line "shared folder, bare agent-kit" "$(not_connected_line "$TILDE/.codex-work")" "$out"

finish
