#!/usr/bin/env bash
# agent-kit finds the settings folders a person already has, on throwaway HOMEs: some rows, a failure among them, and later runs.
# Through agent-kit it runs kit/bin/install and kit/bin/update.
# reads: kit/bin/host/lanify kit/bin/host/lanify-folders
# shellcheck source=tests/setup/accounts.sh
source "$(dirname "$0")/setup/accounts.sh"
PICK_END_TENTHS=$ADD_END_TENTHS   # a command that installs the kit takes longer than a list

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
expect_unconnected "5 accounts" "$out" "$TILDE/.claude" "Claude Code" "$TILDE/.claude-seo" "Claude Code" "$TILDE/.codex" Codex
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
  contains "5 bare agent-kit names the 3 folders" \
    "$(not_connected_line "$TILDE/.claude" "$TILDE/.claude-seo" "$TILDE/.codex")" "$picked"
  lacks "5 bare agent-kit: the old text" "$OLD_TEXT" "$picked"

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
expect_unconnected "5 accounts, one new folder" "$(kit accounts)" "$TILDE/.claude-late" "Claude Code"
rm -rf "$home/.claude-late"
out="$(kit accounts)"; lacks "5 no line when all are connected" "$HINT" "$out"
lacks "5 no part when all are connected" "$UNCONNECTED" "$out"

# --- accounts before any setup (5) -----------------------------------------------------------------------------------
new_home looking home claude codex
login "$home/.claude/.credentials.json"; login "$home/.codex/auth.json"
before="$(home_state)"
out="$(kit accounts)"; ok_exit "5 accounts before setup" 0 $?
contains "5 accounts before setup" "$NONE_YET" "$out"
expect_unconnected "5 accounts before setup" "$out" "$TILDE/.claude" "Claude Code" "$TILDE/.codex" Codex
lacks "5 accounts before setup: nothing is connected" "$CONNECTED" "$out"
[ "$before" = "$(home_state)" ] || fail "5 accounts before setup changed HOME"

finish
