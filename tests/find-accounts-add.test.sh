#!/usr/bin/env bash
# agent-kit finds the settings folders a person already has, on throwaway HOMEs: add, ignore and what is connected.
# Through agent-kit it runs kit/bin/install and kit/bin/update, and kit/bin/host/lanify-folders.
# shellcheck source=tests/setup/accounts.sh
source "$(dirname "$0")/setup/accounts.sh"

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

# --- what is connected and what is not -------------------------------------------------------------------------------
# apart ARGS...: like kit, with the two outputs kept apart. Sets out, err and code.
apart() {
  (cd "$tmp/proj" && detached bash "$source_dir/agent-kit" "$@" </dev/null >"$tmp/apart.out" 2>"$tmp/apart.err")
  code=$?
  out="$(cat "$tmp/apart.out")" err="$(cat "$tmp/apart.err")"
}
# kit_from FOLDER ARGS...: kit, started in that folder.
kit_from() { local from="$1"; shift; (cd "$from" && detached bash "$source_dir/agent-kit" "$@" </dev/null 2>&1); }
same() { [ "$2" = "$3" ] || fail "$1: expected <<$2>>, got <<$3>>"; }

export AGENT_KIT_UPDATE_CHECK=off   # a line about a newer version is no part of these outputs
new_home show "my home" claude codex grok
login "$home/.claude-seo/.credentials.json"; login "$home/.codex/auth.json"
login "$home/.claude/.credentials.json"; login "$home/.grok/auth.json"
out="$(kit add claude-seo --no-brain)"; ok_exit "fixture: show, claude-seo ($out)" 0 $?
out="$(kit add codex-main --folder "$home/.codex" --no-brain)"; ok_exit "fixture: show, codex-main ($out)" 0 $?
account_rows="$(list_line claude-seo "Claude Code")$NEWLINE$(list_line codex-main Codex)"
not_connected_rows="$(list_line "$TILDE/.claude" "Claude Code")$NEWLINE$(list_line "$TILDE/.grok" Grok)"

apart accounts; ok_exit "show: accounts" 0 "$code"
same "show: accounts, standard output is the rows alone" "$account_rows" "$out"
same "show: accounts, standard error" \
  "$CONNECTED$NEWLINE$NEWLINE$UNCONNECTED$NEWLINE$not_connected_rows$NEWLINE$CONNECT_HINT" "$err"
same "show: accounts, the order on a terminal" \
  "$CONNECTED$NEWLINE$account_rows$NEWLINE$NEWLINE$UNCONNECTED$NEWLINE$not_connected_rows$NEWLINE$CONNECT_HINT" \
  "$(kit accounts)"

apart   # no terminal: it stops at the choice, after the line
has_line "show: bare agent-kit" "$(not_connected_line "$TILDE/.claude" "$TILDE/.grok")" "$err"
lacks "show: bare agent-kit, the old text" "$OLD_TEXT" "$err"
lacks "show: bare agent-kit, the line is not on standard output" "$UNCONNECTED" "$out"

# A folder outside HOME is written in full, also one whose path begins like HOME.
outside="${home}-two/the profile"
login "$outside/.credentials.json"
export CLAUDE_CONFIG_DIR="$outside"
apart accounts
has_line "show: a folder outside HOME" "$(list_line "$outside" "Claude Code")" "$err"
apart
has_line "show: bare agent-kit, a folder outside HOME" \
  "$(not_connected_line "$TILDE/.claude" "$outside" "$TILDE/.grok")" "$err"
printf '#!/usr/bin/env bash\nif [ "$1" = -w ]; then printf "W:%%s\\n" "${!#}"; else printf "%%s\\n" "${!#}"; fi\n' >"$stubs/cygpath"
chmod +x "$stubs/cygpath"
export AGENT_KIT_OS=windows
apart accounts
has_line "show: Windows, a folder outside HOME" "$(list_line "W:$outside" "Claude Code")" "$err"
has_line "show: Windows, a folder under HOME" "$(list_line "$TILDE/.claude" "Claude Code")" "$err"
unset AGENT_KIT_OS CLAUDE_CONFIG_DIR

# --- ignore ----------------------------------------------------------------------------------------------------------
readonly HIDDEN_WORD="Hidden:" UNDO="agent-kit ignore --undo" NONE_HIDDEN_RE='(^|[^a-z])(no|none|nothing)([^a-z]|$)'
hidden_file="$home/.config/agent-kit/hidden-folders"
hidden_text() { LC_ALL=C sort "$hidden_file" 2>/dev/null; }
hidden_count() { if [ -f "$hidden_file" ]; then grep -c . "$hidden_file"; else echo 0; fi; }
hidden_message() { printf '%s %s. To show it again: %s %s' "$HIDDEN_WORD" "$1" "$UNDO" "$1"; }
# refused LABEL MUST-NAME ARGS...: exit 1, the reason names it, and HOME stays as it is.
refused() {
  local label="$1" wanted="$2" before said code; shift 2
  before="$(home_state)"
  said="$(kit ignore "$@")"; code=$?
  ok_exit "$label" 1 "$code"
  contains "$label: says why" "$wanted" "$said"
  lacks "$label: ignore is a command" "$UNKNOWN_WORD" "$said"
  [ "$before" = "$(home_state)" ] || fail "$label: something was written"
}

out="$(kit ignore)"; ok_exit "ignore: the list with none hidden ($out)" 0 $?
grep -qi hidden <<<"$out" && grep -qiE "$NONE_HIDDEN_RE" <<<"$out" || fail "ignore: does not say that none is hidden: $out"

refused "ignore a folder that does not exist" no-such-folder "$home/no-such-folder"
put_file "$home/.codex-file" "a plain file"
refused "ignore a file" .codex-file "$home/.codex-file"
ln -s "$home/.claude-seo" "$home/link-to-seo"
for same_folder in "$home/.claude-seo" "$home/.claude-seo/" "$home/link-to-seo"; do
  refused "ignore an account's folder, $same_folder" claude-seo "$same_folder"
done
refused "ignore an account's folder, the account is named" codex-main "$home/.codex"
rm "$home/link-to-seo"

chmod 000 "$home/.grok/auth.json"   # nothing inside is read
inside="$(snapshot "$home/.grok" 2>/dev/null)"
out="$(kit ignore "$home/.grok")"; ok_exit "ignore ($out)" 0 $?
same "ignore: what it says" "$(hidden_message "$TILDE/.grok")" "$out"
lacks "ignore: nothing inside is read" "ermission denied" "$out"
[ "$inside" = "$(snapshot "$home/.grok" 2>/dev/null)" ] || fail "ignore changed the folder"
chmod 600 "$home/.grok/auth.json"
same "ignore: the hidden list" "$home/.grok" "$(hidden_text)"

apart accounts
same "ignore: accounts no longer names it" \
  "$CONNECTED$NEWLINE$NEWLINE$UNCONNECTED$NEWLINE$(list_line "$TILDE/.claude" "Claude Code")$NEWLINE$CONNECT_HINT" "$err"
same "ignore: the rows stay" "$account_rows" "$out"
apart
has_line "ignore: bare agent-kit no longer names it" "$(not_connected_line "$TILDE/.claude")" "$err"

# The same folder, written other ways: the same answer and no second line.
ln -s "$home/.grok" "$home/link-to-grok"
for same_folder in "$home/.grok" "$home/.grok/" "$TILDE/.grok"; do
  out="$(kit ignore "$same_folder")"; ok_exit "ignore again, $same_folder ($out)" 0 $?
  same "ignore again, $same_folder" "$(hidden_message "$TILDE/.grok")" "$out"
done
out="$(kit ignore "$home/link-to-grok")"; ok_exit "ignore again by a link ($out)" 0 $?
contains "ignore again by a link" "$HIDDEN_WORD" "$out"
same "ignore again: one line" 1 "$(hidden_count)"

# Relative to the current folder, and as ~/... in quotes.
out="$(kit_from "$home" ignore .claude)"; ok_exit "ignore a relative path ($out)" 0 $?
same "ignore a relative path" "$(hidden_message "$TILDE/.claude")" "$out"
same "ignore: one absolute path per line" "$home/.claude$NEWLINE$home/.grok" "$(hidden_text)"

apart accounts
same "all hidden: only the connected part" "$CONNECTED" "$err"
same "all hidden: the rows" "$account_rows" "$out"
apart
lacks "all hidden: bare agent-kit has no line" "$UNCONNECTED" "$err"
lacks "all hidden: bare agent-kit, the old text" "$OLD_TEXT" "$err"

out="$(kit ignore)"; ok_exit "ignore: the list ($out)" 0 $?
contains "ignore: the list" /.claude "$out"
contains "ignore: the list" /.grok "$out"
contains "ignore: the list says how to undo" "$UNDO" "$out"

# --- ignore --undo ---
mkdir -p "$home/.claude-plain"
refused "undo a folder that is not hidden" .claude-plain --undo "$home/.claude-plain"
out="$(kit ignore --undo "$home/link-to-grok")"; ok_exit "undo by a link ($out)" 0 $?
contains "undo says which folder" grok "$out"
same "undo by a link: the other line stays" "$home/.claude" "$(hidden_text)"
apart accounts
has_line "undo: it is named again" "$(list_line "$TILDE/.grok" Grok)" "$err"
refused "undo twice" .grok --undo "$home/.grok"
grep -qi hidden <<<"$(kit ignore --undo "$home/.grok")" || fail "undo twice: does not say that it is not hidden"
out="$(kit ignore --undo "$TILDE/.claude/")"; ok_exit "undo as ~/ with a slash ($out)" 0 $?
contains "undo as ~/ says which folder" /.claude "$out"
same "undo: nothing is hidden" 0 "$(hidden_count)"

# A folder that is gone can still be taken off the list.
mkdir -p "$home/.claude-gone" "$home/.claude-went" "$home/.claude-left"
for name in gone went left; do
  out="$(kit ignore "$home/.claude-$name")"; ok_exit "ignore before it goes, $name ($out)" 0 $?
done
rmdir "$home/.claude-gone" "$home/.claude-went" "$home/.claude-left"
out="$(kit ignore --undo "$home/.claude-gone/")"; ok_exit "undo a folder that is gone ($out)" 0 $?
out="$(kit ignore --undo "$TILDE/.claude-went")"; ok_exit "undo a folder that is gone, as ~/ ($out)" 0 $?
out="$(kit_from "$home" ignore --undo .claude-left)"; ok_exit "undo a folder that is gone, relative ($out)" 0 $?
same "undo of gone folders: nothing is hidden" 0 "$(hidden_count)"

# --- add --folder takes a folder off the list ---
login "$home/.claude-two words/.credentials.json"
out="$(kit ignore "$home/.claude-two words")"; ok_exit "ignore a folder with a space ($out)" 0 $?
out="$(kit ignore "$home/.grok")"; ok_exit "ignore before add ($out)" 0 $?
out="$(kit add claude-seo --folder "$home/.claude-two words" --no-brain)"; ok_exit "add under a taken name ($out)" 1 $?
same "a failed add leaves it hidden" "$home/.claude-two words$NEWLINE$home/.grok" "$(hidden_text)"
ln -s "$home/.claude-two words" "$home/link-to-two"
out="$(kit add claude-back --folder "$home/link-to-two/" --no-brain)"; ok_exit "add a hidden folder by a link ($out)" 0 $?
same "add takes a hidden folder off the list" "$home/.grok" "$(hidden_text)"
out="$(kit add grok-main --folder "$home/.grok" --no-brain)"; ok_exit "add a hidden folder ($out)" 0 $?
has_account "add a hidden folder" grok-main grok "$home/.grok"
same "add a hidden folder: nothing is hidden" 0 "$(hidden_count)"
out="$(kit remove grok-main)"; ok_exit "remove it again ($out)" 0 $?
apart accounts
has_line "removed after being hidden: it is named again" "$(list_line "$TILDE/.grok" Grok)" "$err"

# --- nothing to connect, and no accounts ---
new_home shownone home claude
apart accounts
same "no accounts, no folders: standard output" "$NONE_YET" "$out"
same "no accounts, no folders: standard error" "" "$err"
login "$home/.claude/.credentials.json"
apart accounts
same "no accounts: standard output" "$NONE_YET" "$out"
# Whether a blank line comes first here is left open.
same "no accounts: standard error" \
  "$UNCONNECTED$NEWLINE$(list_line "$TILDE/.claude" "Claude Code")$NEWLINE$CONNECT_HINT" "$(grep . <<<"$err")"
out="$(kit add claude-first --folder "$home/.claude" --no-brain)"; ok_exit "fixture: nothing left ($out)" 0 $?
apart accounts
same "nothing unconnected: standard output" "$(list_line claude-first "Claude Code")" "$out"
same "nothing unconnected: standard error" "$CONNECTED" "$err"

# --- a hidden folder is not offered ---
new_home hidden home claude codex agy
login "$home/.claude/.credentials.json"; login "$home/.claude-off/.credentials.json"
login "$tmp/hidden/elsewhere/.credentials.json"; ln -s "$tmp/hidden/elsewhere" "$home/.claude-linked"
login "$home/.codex/auth.json"; put_file "$home/.gemini/antigravity-cli/settings.json" '{}'
# The first run on this computer, before any account: ignore starts no setup.
for folder in "$home/.claude-off" "$tmp/hidden/elsewhere" "$home/.gemini"; do
  out="$(AGENT_KIT_TOOLS="claude codex antigravity" kit ignore "$folder")"; ok_exit "ignore before setup ($out)" 0 $?
done
[ ! -e "$accounts_file" ] && [ ! -e "$home/.claude/.agent-kit" ] || fail "ignore started the setup"
apart accounts
lacks "hidden before setup" .claude-off "$err"
lacks "hidden by its target" .claude-linked "$err"
lacks "hidden before setup" .gemini "$err"
for run in setup add; do
  out="$(kit "$run")"
  find_command "$out" claude "$home/.claude" || fail "hidden, $run: the other folder is not offered: $out"
  lacks "hidden, $run" .claude-off "$out"
  lacks "hidden by its target, $run" .claude-linked "$out"
  lacks "hidden, $run" .gemini "$out"
done
gemini_before="$(snapshot "$home/.gemini")"
out="$(AGENT_KIT_TOOLS="claude codex antigravity" kit setup)"
same "hidden, AGENT_KIT_TOOLS: the accounts" "claude-main codex-main " "$(account_names)"
[ "$gemini_before" = "$(snapshot "$home/.gemini")" ] || fail "hidden, AGENT_KIT_TOOLS: a hidden folder was changed"
[ ! -e "$home/.claude-off/.agent-kit" ] && [ ! -e "$tmp/hidden/elsewhere/.agent-kit" ] ||
  fail "hidden, AGENT_KIT_TOOLS: the kit is in a hidden folder"

# --- ignore asks nobody ---
unset AGENT_KIT_UPDATE_CHECK
new_home quiet home claude
lanify_stub
out="$(kit add claude-first --no-brain)"; ok_exit "fixture: quiet ($out)" 0 $?
told || fail "fixture: quiet: add did not tell Lanify"
mkdir -p "$home/.claude-other"
asked="$home/.local/state/agent-kit/version-asked"
git -C "$source_dir" remote set-url origin "$tmp/quiet/gone.git"
rm -f "$asked"
for args in "$home/.claude-other" "" "--undo $home/.claude-other"; do
  # shellcheck disable=SC2086  # HOME here has no spaces
  out="$(kit ignore $args)"; ok_exit "ignore asks nobody: ignore $args ($out)" 0 $?
  [ ! -e "$asked" ] || fail "ignore $args asked for a newer version"
  ! told || fail "ignore $args called the Lanify program"
done

finish
