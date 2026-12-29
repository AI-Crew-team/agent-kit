#!/usr/bin/env bash
# agent-kit finds the settings folders a person already has, on throwaway HOMEs.
# Usage: bash tests/find-accounts.test.sh
# shellcheck source=lib/dist.sh
source "$(dirname "$0")/lib/dist.sh"

readonly V_OLD=v9.0.0 V_NEW=v9.0.1
readonly TOKEN=hidden-login-text SESSION=old-session-text OWN_RULE=my-own-rule-text OWN_VALUE=my-own-setting
readonly HINT="agent-kit add" NONE_YET="no accounts yet" LIST_DRAWN="esc quit" CHOOSE_TITLE="Choose an account"
readonly MOVE_QUESTION="Move it" NEW_ACCOUNT="new account" HINT_NAME=fromhint ADD_END_TENTHS=1800
readonly TOOL_STUBS="claude codex agy grok" LAST_LINES=6
# shellcheck disable=SC2088  # the tilde is the text a row shows
readonly TILDE="~"

setup_home
copy_checkout "$tmp/dist"
gitc -C "$tmp/dist" tag "$V_OLD"
echo second >"$tmp/dist/kit/second.txt"
git -C "$tmp/dist" add -A; gitc -C "$tmp/dist" commit -qm second; gitc -C "$tmp/dist" tag "$V_NEW"
git clone -q --bare "$tmp/dist" "$tmp/origin.git"

# This machine may have the real tools on PATH. A folder that holds one is replaced by links to everything else in it.
clean_path=""
mirrors=0
IFS=: read -r -a path_dirs <<<"${PATH#"$tmp/stubs:"}"
for dir in "${path_dirs[@]}"; do
  holds=""
  for tool in $TOOL_STUBS; do [ ! -e "$dir/$tool" ] || holds=1; done
  if [ -n "$holds" ]; then
    mirrors=$((mirrors + 1)); mirror="$tmp/path$mirrors"; mkdir -p "$mirror"
    for entry in "$dir"/*; do
      case " $TOOL_STUBS " in *" ${entry##*/} "*) ;; *) ln -s "$entry" "$mirror/${entry##*/}" ;; esac
    done
    dir="$mirror"
  fi
  clean_path="$clean_path${clean_path:+:}$dir"
done

# new_home LABEL LEAF TOOL...: a fresh HOME named LEAF with the download in it, and only these tools installed.
new_home() {
  local label="$1" leaf="$2" tool variable; shift 2
  home="$tmp/$label/$leaf"; stubs="$tmp/$label/stubs"
  mkdir -p "$home" "$stubs"
  export HOME="$home"
  for tool in "$@"; do
    case "$tool" in claude) variable=CLAUDE_CONFIG_DIR ;; codex) variable=CODEX_HOME ;; grok) variable=GROK_HOME ;; *) variable=NONE ;; esac
    printf '#!/bin/sh\necho "STUB %s %s=${%s-unset} args=$*"\n' "$tool" "$variable" "$variable" >"$stubs/$tool"
    chmod +x "$stubs/$tool"
  done
  export PATH="$stubs:$clean_path"
  unset AGENT_KIT_TOOLS CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME
  source_dir="$home/.local/share/agent-kit/source"
  accounts_file="$home/.config/agent-kit/accounts.tsv"
  mkdir -p "$(dirname "$source_dir")"
  git clone -q "$tmp/origin.git" "$source_dir"
}

# Runs a command without a controlling terminal, so a suite started from a terminal gets no question either.
detached() {
  perl -e 'use POSIX; my $s = shift; my $p = fork; defined $p or die;
    if (!$p) { POSIX::setsid(); alarm $s; exec @ARGV; die } waitpid $p, 0; exit(($? & 127) ? 1 : $? >> 8)' "$COMMAND_SECONDS" "$@"
}
kit() { (cd "$tmp/proj" && detached bash "$source_dir/agent-kit" "$@" </dev/null 2>&1); }

put_file() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" >"$1"; }
login() { put_file "$1" "{\"token\":\"$TOKEN\"}"; }
session() { put_file "$1" "{\"text\":\"$SESSION\"}"; }
claude_settings() { put_file "$1" "{\"env\":{\"OWN_KEY\":\"$OWN_VALUE\"}}"; }
# kit_before FOLDER FLAGS...: the older release of the kit, installed in a Claude Code folder.
kit_before() {
  local folder="$1"; shift
  mkdir -p "$folder"
  { "$source_dir/kit/bin/install" --target claude --profile "$folder" "$@" &&
    "$source_dir/kit/bin/update" --target claude --profile "$folder" --tag "$V_OLD"; } >"$tmp/fixture.log" 2>&1 ||
    { cat "$tmp/fixture.log"; fail "fixture: the older kit did not install into $folder"; finish; }
}
# The whole HOME except the download, which a run may refresh.
home_state() { snapshot "$home" | grep -v -e '\./\.local/share/agent-kit/source' -e '\./\.local/state'; }
files_of() { local f; for f in "$@"; do cksum "$f" 2>&1; done; }
account_names() { [ ! -f "$accounts_file" ] || cut -f1 "$accounts_file" | LC_ALL=C sort | tr '\n' ' '; }
# has_account LABEL NAME TOOL FOLDER: the folder is recorded as it was, not moved or resolved.
has_account() {
  local want; want="$(printf '%s\t%s\t%s' "$2" "$3" "$4")"
  grep -qxF -- "$want" "$accounts_file" 2>/dev/null || fail "$1: no account '$want'; have: $(cat "$accounts_file" 2>/dev/null)"
}

# --- reading the list ------------------------------------------------------------------------------------------------
plain() { perl -pe 's/\e\[[0-9;?]*[A-Za-z]//g'; }
# The rows of the list as first drawn, one per line. Sets rows.
read_rows() { rows="$(plain <<<"$1" | awk -v end="$LIST_DRAWN" 'index($0, end) { exit } /\[[x ]\] /')"; }
# A name or folder as a whole word, so claude-work is not found in ~/.claude-work or claude-workshop.
word_re() { printf '(^|[^A-Za-z0-9/_.-])%s($|[^A-Za-z0-9/_.-])' "${1//./[.]}"; }
rows_named() { grep -E -- "$(word_re "$1")" <<<"$rows"; }
row_count() { if [ -z "$rows" ]; then echo 0; else grep -c . <<<"$rows"; fi; }
# expect_row LABEL NAME TOOL-LABEL FOLDER-AS-SHOWN
expect_row() {
  local found; found="$(rows_named "$2")"
  if [ -z "$found" ] || [ "$(grep -c . <<<"$found")" != 1 ]; then fail "$1: not one row for $2 in: ${rows:-no list}"; return; fi
  contains "$1: the row of $2 names the tool" "$3" "$found"
  grep -qE -- "$(word_re "$4")" <<<"$found" || fail "$1: the row of $2 does not show $4: $found"
}
no_row() { [ -z "$(rows_named "$2")" ] || fail "$1: a row for $2: $(rows_named "$2")"; }

# list_and_leave COMMAND...: opens it, reads the list and presses Esc. Sets picked and rows.
list_and_leave() {
  pick_open "$@"; pick_wait "$LIST_DRAWN"; pick_keys '\033'; pick_close
  read_rows "$picked"
}
# tick NAME...: on an open list, leaves exactly these rows ticked. It does not press Enter.
tick() {
  local all i count cursor=0 want have name row found="" keys=""
  pick_wait "$LIST_DRAWN"
  read_rows "$(tr -d '\r' <"$tmp/pick.out")"
  count="$(row_count)"
  all=()
  while IFS= read -r row; do all+=("$row"); done <<<"$rows"
  for ((i = 0; i < count; i++)); do case "${all[i]}" in *❯*) cursor="$i" ;; esac; done
  # Without any of the rows Enter could not end the list: leave it, so the run fails at once.
  for name in "$@"; do [ -z "$(rows_named "$name")" ] || found=1; done
  [ -n "$found" ] || [ $# -eq 0 ] || { fail "no list with any of: $*"; pick_keys '\033'; return; }
  for ((i = 0; i < count; i++)); do
    row="${all[(cursor + i) % count]}"
    want=" "; for name in "$@"; do ! grep -qE -- "$(word_re "$name")" <<<"$row" || want=x; done
    have=" "; case "$row" in *"[x]"*) have=x ;; esac
    [ "$want" = "$have" ] || keys="$keys "
    keys="${keys}j"
  done
  pick_keys "$keys"
}

# --- reading the printed commands ------------------------------------------------------------------------------------
# find_command TEXT TOOL FOLDER: the printed `agent-kit add` for this folder. Sets cmd_name and cmd_args.
find_command() {
  local text="$1" tool="$2" wanted="$3" line folder
  while IFS= read -r line; do
    line="${line#*"$HINT "}"
    eval "set -- $line" 2>/dev/null || continue
    case "${1:-}" in "$tool"-*) ;; *) continue ;; esac
    cmd_name="$1"; cmd_args=("$@"); folder="$HOME/.$1"
    while [ $# -gt 0 ]; do [ "$1" != --folder ] || folder="${2:-}"; shift; done
    [ ! "$folder" -ef "$wanted" ] || return 0
  done < <(plain <<<"$text" | grep -E "$HINT $tool-[A-Za-z0-9-]+")
  cmd_name="" cmd_args=()
  return 1
}
# The lines that point to `agent-kit add`; empty without one.
waiting_line() { plain <<<"$1" | grep -F "$HINT"; }

# =====================================================================================================================
# A person who has used several tools for a while, with a space in HOME.
new_home main "my home" claude codex agy grok
brain="$home/my brain"; mkdir -p "$brain"; cp -R "$source_dir/brain-template/." "$brain/"
claude_settings "$home/.claude/settings.json"; login "$home/.claude/.credentials.json"; session "$home/.claude/projects/p/one.jsonl"
login "$home/.claude-work/.credentials.json"
session "$home/.claude-seo/projects/p/two.jsonl"
claude_settings "$home/.claude-conf/settings.json"
login "$home/.claude-old/.credentials.json"; kit_before "$home/.claude-old" --brain "$brain"
kit_before "$home/.claude-bare" --no-brain
login "$tmp/main/elsewhere/profile/.credentials.json"; ln -s "$tmp/main/elsewhere/profile" "$home/.claude-linked"
put_file "$home/.codex/config.toml" 'model = "own-model"'; login "$home/.codex/auth.json"; session "$home/.codex/sessions/2026/s.jsonl"
session "$home/.codex-hist/sessions/2026/t.jsonl"
login "$home/.codex-side/auth.json"; ln -s "$home/.codex-side" "$home/.codex-side2"
put_file "$home/.gemini/antigravity-cli/settings.json" '{}'
# Not profiles.
mkdir -p "$home/.claude-empty" "$home/.gemini-copy/antigravity-cli"
put_file "$home/.gemini-copy/antigravity-cli/settings.json" '{}'
put_file "$home/.claude-notes/notes.txt" "nothing of the tool"
put_file "$home/.codex-file" "a plain file"
put_file "$home/.claude.json" '{}'
readonly MAIN_ROWS=12
UNRELATED=("$home/.claude-empty" "$home/.claude-notes" "$home/.codex-file" "$home/.claude.json" "$home/.gemini-copy")
unrelated_state() {
  local f
  for f in "${UNRELATED[@]}"; do if [ -d "$f" ]; then snapshot "$f"; else cksum "$f"; fi; done
}

# expect_found LABEL: the whole list of this HOME.
expect_found() {
  expect_row "$1" claude-main "Claude Code" "$TILDE/.claude"
  expect_row "$1" claude-work "Claude Code" "$TILDE/.claude-work"
  expect_row "$1" claude-seo "Claude Code" "$TILDE/.claude-seo"
  expect_row "$1" claude-conf "Claude Code" "$TILDE/.claude-conf"
  expect_row "$1" claude-old "Claude Code" "$TILDE/.claude-old"
  expect_row "$1" claude-bare "Claude Code" "$TILDE/.claude-bare"
  expect_row "$1" claude-linked "Claude Code" "$TILDE/.claude-linked"
  expect_row "$1" codex-main Codex "$TILDE/.codex"
  expect_row "$1" codex-hist Codex "$TILDE/.codex-hist"
  expect_row "$1" antigravity-main Antigravity "$TILDE/.gemini"
  [ "$(grep -cE "$(word_re codex-side)|$(word_re codex-side2)" <<<"$rows")" = 1 ] ||
    fail "$1: two paths to one folder must give one row: $rows"
  rows_named grok-main | grep -qF "$NEW_ACCOUNT" || fail "$1: Grok has no folder, but no 'new account' row: $rows"
  [ "$(grep -cF "$NEW_ACCOUNT" <<<"$rows")" = 1 ] || fail "$1: only Grok may get a new account: $rows"
  [ "$(row_count)" = "$MAIN_ROWS" ] || fail "$1: expected $MAIN_ROWS rows, got $(row_count): $rows"
  local name
  for name in claude-empty claude-notes codex-file gemini-copy; do lacks "$1: not a profile" "$name" "$rows"; done
}

# --- no terminal, no AGENT_KIT_TOOLS (9, 2, 12) ----------------------------------------------------------------------
chmod 000 "$home/.claude-work/.credentials.json"   # finding looks at names only
out="$(kit setup)"; code=$?
chmod 600 "$home/.claude-work/.credentials.json"
[ "$code" -ne 0 ] || fail "9 no terminal: setup did not stop"
lacks "12 an unreadable login file is never opened" "ermission denied" "$out"
lacks "12 no terminal" "$TOKEN" "$out"
lacks "12 no terminal" "$SESSION" "$out"
lacks "12 no terminal" "$OWN_VALUE" "$out"
for pair in claude:.claude:claude-main claude:.claude-work:claude-work claude:.claude-seo:claude-seo claude:.claude-old:claude-old \
  claude:.claude-linked:claude-linked codex:.codex:codex-main antigravity:.gemini:antigravity-main; do
  IFS=: read -r tool folder name <<<"$pair"
  if find_command "$out" "$tool" "$home/$folder"; then
    [ "$cmd_name" = "$name" ] || fail "9 no terminal: $folder is offered as $cmd_name, not $name"
  else fail "9 no terminal: no '$HINT' command for $folder in: $out"; fi
done
[ ! -e "$accounts_file" ] || fail "9 no terminal: an account was made"
[ ! -e "$home/.claude/.agent-kit" ] || fail "9 no terminal: a profile was changed"
[ ! -e "$home/.grok-main" ] && [ ! -e "$home/.claude-main" ] || fail "9 no terminal: a folder was made"

# --- the list (1, 2, 4, 6, 8, 12) ------------------------------------------------------------------------------------
interactive=""
if has_pty; then interactive=1; else echo "  SKIP every test on a terminal: no script(1) here"; fi

if [ -n "$interactive" ]; then
  before="$(home_state)"; unrelated_before="$(unrelated_state)"
  list_and_leave bash "$source_dir/agent-kit"
  expect_found "1 bare agent-kit"
  contains "1 the list takes several" "space tick" "$picked"
  rows_named claude-old | grep -qF "has kit $V_OLD" || fail "1 claude-old does not show 'has kit $V_OLD': $rows"
  rows_named claude-bare | grep -qF "has kit $V_OLD" || fail "1 claude-bare does not show 'has kit $V_OLD': $rows"
  lacks "1 a profile without the kit" "has kit" "$(rows_named claude-work)"
  lacks "12 the list" "$TOKEN" "$picked"
  [ "$before" = "$(home_state)" ] || fail "8 Esc changed HOME"
  [ ! -e "$accounts_file" ] || fail "8 Esc made an accounts file"

  list_and_leave bash "$source_dir/agent-kit" setup
  expect_found "1 agent-kit setup"
  list_and_leave env AGENT_KIT_FROM_WINDOWS=1 bash "$source_dir/agent-kit" setup   # what install.ps1 runs
  expect_found "1 the Windows installer's setup"

  # The tool's variable names a folder that is in the list already, written another way.
  list_and_leave env "CLAUDE_CONFIG_DIR=$home/.claude-work/" bash "$source_dir/agent-kit" setup
  expect_found "6 CLAUDE_CONFIG_DIR at a listed folder"

  # Every row unticked: Enter, and Esc in case the list stays.
  pick_open bash "$source_dir/agent-kit"
  tick; read_rows "$(tr -d '\r' <"$tmp/pick.out")"
  [ "$(row_count)" = "$MAIN_ROWS" ] || fail "8 nothing chosen: no list of profiles"
  pick_keys '\r'; sleep "$KEY_PAUSE"; pick_keys '\033'; pick_close
  [ "$before" = "$(home_state)" ] || fail "8 nothing chosen changed HOME"
  [ "$unrelated_before" = "$(unrelated_state)" ] || fail "8 unrelated folders changed"

  # --- every row chosen (3, 4) ---------------------------------------------------------------------------------------
  kept=("$home/.claude/.credentials.json" "$home/.claude/projects/p/one.jsonl" "$home/.claude-work/.credentials.json"
    "$home/.claude-seo/projects/p/two.jsonl" "$home/.claude-old/.credentials.json" "$tmp/main/elsewhere/profile/.credentials.json"
    "$home/.codex/auth.json" "$home/.codex/sessions/2026/s.jsonl" "$home/.codex-hist/sessions/2026/t.jsonl"
    "$home/.codex-side/auth.json")
  kept_before="$(files_of "${kept[@]}")"
  PICK_END_TENTHS=$ADD_END_TENTHS
  pick_open bash "$source_dir/agent-kit" setup
  pick_wait "$LIST_DRAWN"; read_rows "$(tr -d '\r' <"$tmp/pick.out")"
  tick claude-main claude-work claude-seo claude-conf claude-old claude-bare claude-linked codex-main codex-hist \
    codex-side codex-side2 antigravity-main grok-main
  pick_keys '\r'; pick_close
  contains "3 adding everything succeeds" "PICK-EXIT=0" "$picked"
  has_account "3" claude-main claude "$home/.claude"
  has_account "3" claude-work claude "$home/.claude-work"
  has_account "3" claude-seo claude "$home/.claude-seo"
  has_account "3" claude-conf claude "$home/.claude-conf"
  has_account "3" claude-old claude "$home/.claude-old"
  has_account "3" claude-linked claude "$home/.claude-linked"
  has_account "3" codex-main codex "$home/.codex"
  has_account "3" antigravity-main antigravity "$home/.gemini"
  has_account "4 the new account" grok-main grok "$home/.grok-main"
  [ -d "$home/.grok-main" ] || fail "4 no folder for the new Grok account"
  [ ! -e "$home/.claude-main" ] && [ ! -e "$home/.codex-main" ] || fail "4 a tool with a folder got an empty account too"
  [ -L "$home/.claude-linked" ] || fail "3 the link was replaced"
  [ "$kept_before" = "$(files_of "${kept[@]}")" ] || fail "3 a login or session file changed"
  [ "$unrelated_before" = "$(unrelated_state)" ] || fail "3 unrelated folders changed"
  [ "$(jq -r .env.OWN_KEY "$home/.claude/settings.json" 2>/dev/null)" = "$OWN_VALUE" ] || fail "3 an own setting was lost"
  grep -qF own-model "$home/.codex/config.toml" || fail "3 the Codex config lost the own setting"
  manifest_is() { [ "$(jq -r "$2 // empty" "$home/$1/.agent-kit/manifest.json" 2>/dev/null)" = "$3" ] || fail "3 $1: $2 is not '$3'"; }
  manifest_is .claude-old .brain "$brain"
  manifest_is .claude-old .release "$V_NEW"
  manifest_is .claude-bare .brain ""
  manifest_is .claude-bare .release "$V_NEW"
  manifest_is .claude-work .brain "$home/brain"
  lacks "12 adding" "$TOKEN" "$picked"
  out="$(kit claude-work --flag)"
  contains "3 the added account starts in its own folder" "STUB claude CLAUDE_CONFIG_DIR=$home/.claude-work args=--flag" "$out"
fi

# --- install.sh (1) --------------------------------------------------------------------------------------------------
if [ -n "$interactive" ]; then
  new_home installer home claude codex
  login "$home/.claude/.credentials.json"; login "$home/.claude-work/.credentials.json"; login "$home/.codex/auth.json"
  rm -rf "$source_dir"
  list_and_leave env "AGENT_KIT_REPO=$tmp/origin.git" bash "$tmp/dist/install.sh"
  expect_row "1 install.sh" claude-main "Claude Code" "$TILDE/.claude"
  expect_row "1 install.sh" claude-work "Claude Code" "$TILDE/.claude-work"
  expect_row "1 install.sh" codex-main Codex "$TILDE/.codex"
  [ "$(row_count)" = 3 ] || fail "1 install.sh: expected 3 rows: $rows"
  [ ! -e "$accounts_file" ] && [ ! -e "$home/.claude/.agent-kit" ] || fail "8 install.sh then Esc changed a profile"
fi

# --- only some rows, and a profile with rules of its own (3, 7) ------------------------------------------------------
if [ -n "$interactive" ]; then
  new_home some home claude codex
  claude_settings "$home/.claude/settings.json"
  put_file "$home/.claude-rules/CLAUDE.md" "$OWN_RULE"; login "$home/.claude-rules/.credentials.json"
  put_file "$home/.claude-keep/CLAUDE.md" "$OWN_RULE"; login "$home/.claude-keep/.credentials.json"
  login "$home/.claude-skip/.credentials.json"
  login "$home/.codex/auth.json"; login "$home/.codex-skip/auth.json"
  skipped_before="$(snapshot "$home/.claude")$(snapshot "$home/.claude-skip")$(snapshot "$home/.codex-skip")$(snapshot "$home/.claude-rules")"
  pick_open bash "$source_dir/agent-kit"
  tick claude-keep codex-main
  pick_keys '\r'; pick_wait "$MOVE_QUESTION"; pick_keys 'y\r'
  # A first start goes on to the list of accounts, which waits for a key.
  pick_wait "$CHOOSE_TITLE"; pick_keys '\033'; pick_close
  contains "5 a first start goes on to the list of accounts" "$CHOOSE_TITLE" "$picked"
  [ "$(account_names)" = "claude-keep codex-main " ] || fail "3 some rows: accounts are '$(account_names)'"
  [ "$skipped_before" = "$(snapshot "$home/.claude")$(snapshot "$home/.claude-skip")$(snapshot "$home/.codex-skip")$(snapshot "$home/.claude-rules")" ] ||
    fail "3 some rows: a folder that was not chosen changed"
  grep -qF "$OWN_RULE" "$home/.claude-keep/AGENTS.own.md" 2>/dev/null || fail "3 own rules are not kept in AGENTS.own.md"
  grep -rqF "$OWN_RULE" "$home/.claude-keep/.agent-kit/backups" 2>/dev/null || fail "3 the own rules file has no backup"

  # Declining the question is one profile's failure, not the end of the others.
  rules_before="$(snapshot "$home/.claude-rules")"
  pick_open bash "$source_dir/agent-kit" add
  tick claude-rules claude-skip
  pick_keys '\r'; pick_wait "$MOVE_QUESTION"; pick_keys '\r'; pick_close
  has_account "7 declined rules, the next one" claude-skip claude "$home/.claude-skip"
  lacks "7 declined rules: not success" "PICK-EXIT=0" "$picked"
  [ "$rules_before" = "$(snapshot "$home/.claude-rules")" ] || fail "7 the declined profile changed"
fi

# --- one failure does not stop the rest, AGENT_KIT_TOOLS (7, 9) ------------------------------------------------------
new_home tools home claude codex grok
claude_settings "$home/.claude/settings.json"; login "$home/.claude/.credentials.json"
put_file "$home/.claude-broken/settings.json" '{ this is not JSON'
put_file "$home/.claude-rules/CLAUDE.md" "$OWN_RULE"
login "$home/.claude-work/.credentials.json"
login "$home/.grok/auth.json"
bad_before="$(snapshot "$home/.claude-broken")$(snapshot "$home/.claude-rules")"
grok_before="$(snapshot "$home/.grok")"
out="$(AGENT_KIT_TOOLS="claude codex" kit setup)"; code=$?
[ "$code" -ne 0 ] || fail "7 a profile failed, but the exit code is 0"
has_account "9 named tool with folders" claude-main claude "$home/.claude"
has_account "7 after the failing ones" claude-work claude "$home/.claude-work"
has_account "9 named tool without a folder" codex-main codex "$home/.codex-main"
[ "$(account_names)" = "claude-main claude-work codex-main " ] || fail "7/9 accounts are '$(account_names)'"
[ ! -e "$home/.claude-main" ] || fail "9 a tool with folders got an empty one too"
[ "$grok_before" = "$(snapshot "$home/.grok")" ] || fail "9 a tool that was not named was changed"
[ "$bad_before" = "$(snapshot "$home/.claude-broken")$(snapshot "$home/.claude-rules")" ] || fail "7 a failed profile changed"
for name in claude-broken claude-rules; do contains "7 failed names at the end" "$name" "$(tail -n "$LAST_LINES" <<<"$out")"; done
out="$(kit claude-work)"
contains "7 the others work" "STUB claude CLAUDE_CONFIG_DIR=$home/.claude-work" "$out"

# --- later runs (5, 6, 2, 8) -----------------------------------------------------------------------------------------
new_home later "a home" claude codex grok
login "$home/.claude/.credentials.json"
login "$home/.claude-work/.credentials.json"
login "$home/.claude-seo/.credentials.json"
login "$home/.claude-two/.credentials.json"
login "$home/.codex/auth.json"; mkdir -p "$home/.codex-main"   # empty, but the name is taken by the folder
# Connected, each written another way. The account claude-main is not the folder ~/.claude.
ln -s "$home/.claude-work" "$home/.claude-worklink"
ln -s "$home/.claude-two" "$home/link to two"
out="$(kit add claude-main --folder "$home/.claude-worklink" --no-brain)"; ok_exit "fixture: add by a link ($out)" 0 $?
out="$(kit add claude-two --folder "$home/link to two" --no-brain)"; ok_exit "fixture: add by another link ($out)" 0 $?

before="$(home_state)"
out="$(kit accounts)"; ok_exit "5 accounts" 0 $?
line="$(waiting_line "$out")"
grep -qw 3 <<<"$line" || fail "5 accounts: no line that says 3 folders wait and names '$HINT': $out"
[ "$before" = "$(home_state)" ] || fail "5 accounts changed something"

if [ -n "$interactive" ]; then
  PICK_END_TENTHS=$PICK_WAIT_TENTHS
  list_and_leave bash "$source_dir/agent-kit" add
  expect_row "2 the name claude-main is taken" claude-default "Claude Code" "$TILDE/.claude"
  expect_row "2 ~/.codex-main exists" codex-default Codex "$TILDE/.codex"
  expect_row "5 add without a name" claude-seo "Claude Code" "$TILDE/.claude-seo"
  for name in claude-work claude-worklink claude-two claude-main; do no_row "6 connected already" "$name"; done
  lacks "5 add offers no new account" "$NEW_ACCOUNT" "$rows"
  [ "$(row_count)" = 3 ] || fail "5 add: expected 3 rows: $rows"
  [ "$before" = "$(home_state)" ] || fail "8 add then Esc changed HOME"

  pick_open bash "$source_dir/agent-kit"
  pick_wait "$CHOOSE_TITLE"; pick_keys '\r'; pick_close
  contains "5 bare agent-kit still starts an account" "STUB claude" "$picked"
  grep -qw 3 <<<"$(waiting_line "$picked")" || fail "5 bare agent-kit: no line about the 3 folders: $picked"

  PICK_END_TENTHS=$ADD_END_TENTHS
  pick_open bash "$source_dir/agent-kit" add
  tick claude-default codex-default claude-seo
  pick_keys '\r'; pick_close
  contains "5 add from the list succeeds" "PICK-EXIT=0" "$picked"
  has_account "2" claude-default claude "$home/.claude"
  has_account "2" codex-default codex "$home/.codex"
  has_account "5" claude-seo claude "$home/.claude-seo"
else
  kit add claude-default --folder "$home/.claude" >/dev/null
  kit add codex-default --folder "$home/.codex" >/dev/null
  kit add claude-seo >/dev/null
fi

before="$(home_state)"
out="$(kit add)"; ok_exit "5 add with nothing left" 0 $?
contains "5 add with nothing left says how to add by name" "$HINT " "$out"
lacks "5 add with nothing left" "$NEW_ACCOUNT" "$out"
[ "$before" = "$(home_state)" ] || fail "5 add with nothing left changed something"
login "$home/.claude-late/.credentials.json"
grep -qw 1 <<<"$(waiting_line "$(kit accounts)")" || fail "5 accounts: no line for one new folder"
rm -rf "$home/.claude-late"
out="$(kit accounts)"; lacks "5 no line when all are connected" "$HINT" "$out"

# --- accounts before any setup (5) -----------------------------------------------------------------------------------
new_home looking home claude codex
login "$home/.claude/.credentials.json"; login "$home/.codex/auth.json"
before="$(home_state)"
out="$(kit accounts)"; ok_exit "5 accounts before setup" 0 $?
contains "5 accounts before setup" "$NONE_YET" "$out"
grep -qw 2 <<<"$(waiting_line "$out")" || fail "5 accounts before setup: no line about the 2 folders: $out"
[ "$before" = "$(home_state)" ] || fail "5 accounts before setup changed HOME"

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
grep -qw 1 <<<"$(waiting_line "$out")" || fail "shared folder, accounts: it does not count once: $out"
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
grep -qw 1 <<<"$(waiting_line "$out")" || fail "shared folder, bare agent-kit: it does not count once: $out"

# --- add without a name tells Lanify only when it added something ----------------------------------------------------
# lanify_stub: in place of the program that tells Lanify; each run leaves a line. told empties the record when read.
lanify_stub() {
  lanify_log="${home%/*}/lanify.log"
  printf '#!/bin/sh\necho "$*" >>"%s"\n' "$lanify_log" >"$source_dir/kit/bin/host/lanify-folders"
  chmod +x "$source_dir/kit/bin/host/lanify-folders"
}
told() { [ -e "$lanify_log" ] || return 1; rm "$lanify_log"; }

new_home lanify home claude
lanify_stub
out="$(kit add claude-first --no-brain)"; ok_exit "lanify: add by name ($out)" 0 $?
told || fail "lanify: add by name did not tell Lanify"
out="$(kit add)"; ok_exit "lanify: nothing to add" 0 $?
! told || fail "lanify: nothing to add, but Lanify was told"
login "$home/.claude-My_Work/.credentials.json"
out="$(kit add)"; ok_exit "lanify: only a folder that needs a name" 0 $?
! told || fail "lanify: nothing to add but a folder that needs a name, and Lanify was told"
login "$home/.claude-late/.credentials.json"
if [ -n "$interactive" ]; then
  PICK_END_TENTHS=$PICK_WAIT_TENTHS
  list_and_leave bash "$source_dir/agent-kit" add
  ! told || fail "lanify: the person left the list, but Lanify was told"
  pick_open bash "$source_dir/agent-kit" add
  tick; pick_keys '\r'; sleep "$KEY_PAUSE"; pick_keys '\033'; pick_close
  ! told || fail "lanify: the person ticked nothing, but Lanify was told"
  PICK_END_TENTHS=$ADD_END_TENTHS
  pick_open bash "$source_dir/agent-kit" add
  tick claude-late; pick_keys '\r'; pick_close
  has_account "lanify: add from the list" claude-late claude "$home/.claude-late"
  told || fail "lanify: an account was added from the list, but Lanify was not told"
fi

# --- add without a name and no tool installed ------------------------------------------------------------------------
readonly NOTHING_RE='nothing|none|no [a-z ]*(tool|folder)'
new_home notools home
login "$home/.claude/.credentials.json"
before="$(home_state)"
out="$(kit add)"; ok_exit "no tool installed: add ($out)" 0 $?
grep -qiE "$NOTHING_RE" <<<"$out" || fail "no tool installed: add does not say that nothing can be added: $out"
contains "no tool installed: add says how to add by name" "$HINT claude-NAME" "$out"
[ "$before" = "$(home_state)" ] || fail "no tool installed: add changed HOME"
out="$(kit setup)"; ok_exit "no tool installed: setup still fails" 1 $?

# --- a folder that needs a name is printed with --folder -------------------------------------------------------------
new_home literal home claude
login "$home/.claude-NAME/.credentials.json"
out="$(kit setup)"
if find_command "$out" claude "$home/.claude-NAME"; then
  case " ${cmd_args[*]} " in
    *" --folder "*)
      cmd_args[0]="claude-$HINT_NAME"
      added="$(kit add "${cmd_args[@]}")"; ok_exit "literal NAME: the printed command works ($added)" 0 $?
      has_account "literal NAME" "claude-$HINT_NAME" claude "$home/.claude-NAME" ;;
    *) fail "literal NAME: the command for ~/.claude-NAME has no --folder: $(waiting_line "$out")" ;;
  esac
else fail "literal NAME: no command for ~/.claude-NAME: $out"; fi

finish
