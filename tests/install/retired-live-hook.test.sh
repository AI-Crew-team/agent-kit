#!/usr/bin/env bash
# The kit's own live-session hook is gone (the Lanify connector shows sessions now). A profile that an older release installed still
# names it: install and update drop it from a Claude settings.json and from an Antigravity hooks.json, whoever registered it; doctor says
# so while it is there; and the state files the old hook left in ~/.local/state/agent-kit/lanify/ are no reason to fail, and stay.
# Fixtures only: a throwaway HOME, profiles and state folder under one temp folder; the older install is built by hand.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../../kit/bin/lib.sh
source "$src/kit/bin/lib.sh"
readonly OLD_HOOK=hooks/lanify-live/run.sh
readonly OLD_TIMEOUT=5
readonly EDIT_ARGS=2
readonly OLD_EVENTS="UserPromptSubmit PreToolUse PermissionRequest PostToolUse PostToolUseFailure Stop StopFailure SubagentStop Interrupt SessionEnd"
readonly RETIRED_LINE="(retired hooks)"
readonly LEFT_ALONE="left alone"
readonly OWNER_HOOK="echo owner-hook"
readonly AGY_GROUP=agent-kit-live
readonly T3_PROVIDER_PATH=providers/antigravity
readonly T3_FOLDER_A=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef T3_FOLDER_B=fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210
readonly DOCTOR_WORD="retired hook is still registered"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR
state="$HOME/.local/state/agent-kit/lanify"
mkdir -p "$state/attached" "$state/sessions/abc" "$state/failed"
echo '{"key": "x"}' >"$state/attached/claude-old-session.json"; echo '{}' >"$state/sessions/abc/want.json"; echo 'old' >"$state/failed/one.txt"
state_before="$(find "$state" -type f | LC_ALL=C sort | xargs shasum)"
brain="$tmp/brain"; mkdir -p "$brain"; echo '# brain index' >"$brain/index.md"
kit="$tmp/kit"; cp -R "$src/kit" "$kit"; rm -f "$kit"/hooks/*/test.sh   # doctor runs each hook suite: not what this test is about
inst() { "$kit/bin/install" "$@" 2>&1; }
doc() { "$kit/bin/doctor" "$@" 2>&1; }
edit_json() { local f="$1" filter="$2"; shift "$EDIT_ARGS"; jq "$@" "$filter" "$f" >"$f.edit" && mv "$f.edit" "$f"; }
old_hooks_json() {   # the hooks object the old release merged into settings.json
  local c="bash $tmp/old-kit/$OLD_HOOK claude" e out='{}'
  for e in $OLD_EVENTS; do out="$(jq --arg e "$e" --arg c "$c" --argjson t "$OLD_TIMEOUT" '.[$e] = [{hooks: [{type: "command", command: $c, timeout: $t}]}]' <<<"$out")"; done
  echo "$out"
}
hasnt() { ! grep -qF -- "$2" "$1" || { echo "  $3: $(basename "$1") has '$2'"; fails=$((fails+1)); }; }

# --- Claude: owned by the manifest, and not owned ------------------------------------------------------------------------------
for mode in owned unowned; do
  prof="$tmp/claude-$mode"; mkdir -p "$prof"; s="$prof/settings.json"; m="$prof/.agent-kit/manifest.json"
  out="$(inst --profile "$prof" --brain "$brain" --no-projects)"; check "$mode: base install" 0 $?
  edit_json "$s" '.hooks += $old | .hooks.PreToolUse += [{matcher: "Bash", hooks: [{type: "command", command: $o}]}]' --argjson old "$(old_hooks_json)" --arg o "$OWNER_HOOK"
  if [ "$mode" = owned ]; then
    edit_json "$m" '.settings += [$e | to_entries[] | {path: ["hooks", .key], item: .value[0], file: "settings.json"}] | .file_hashes["settings.json"] = $sh' \
      --argjson e "$(old_hooks_json)" --arg sh "$(file_hash "$s")"
  fi
  grep -qF "$OLD_HOOK" "$s" || { echo "  $mode: the fixture did not put the old hook in"; fails=$((fails+1)); }
  out="$(doc --profile "$prof")"; contains "$mode: doctor says the hook is still there" "$DOCTOR_WORD" "$out"
  out="$(inst --profile "$prof")"; check "$mode: install over the old hook, with state files left" 0 $?
  contains "$mode: install says it dropped the hook" "$OLD_HOOK $RETIRED_LINE" "$out"
  lacks "$mode: nothing is reported as changed by hand" "$LEFT_ALONE" "$out"
  hasnt "$s" "$OLD_HOOK" "$mode"
  [ "$(jq -r --arg o "$OWNER_HOOK" '[.hooks.PreToolUse[].hooks[].command] | index($o) != null' "$s")" = true ] || { echo "  $mode: the owner's own hook was lost"; fails=$((fails+1)); }
  grep -q 'hooks/round-limit/run.sh' "$s" || { echo "  $mode: another kit hook was lost"; fails=$((fails+1)); }
  out="$(inst --profile "$prof")"; check "$mode: a second install" 0 $?; lacks "$mode: a second install drops nothing" "$RETIRED_LINE" "$out"
  out="$(doc --profile "$prof")"; lacks "$mode: doctor is quiet about it now" "$DOCTOR_WORD" "$out"
done
[ "$state_before" = "$(find "$state" -type f | LC_ALL=C sort | xargs shasum)" ] || { echo "  the old state files were touched"; fails=$((fails+1)); }

# --- a hook that update would meet in a profile whose kit copy is gone ---------------------------------------------------------------
prof="$tmp/claude-gone"; mkdir -p "$prof"; s="$prof/settings.json"
echo '{}' >"$s"; edit_json "$s" '.hooks = $old' --argjson old "$(old_hooks_json)"
out="$(inst --profile "$prof" --brain "$brain" --no-projects)"; check "an old hook whose kit copy is gone: install" 0 $?
hasnt "$s" "$OLD_HOOK" "gone kit copy"

# --- Antigravity -------------------------------------------------------------------------------------------------------------------------
home="$tmp/gemini"; mkdir -p "$home/config" "$home/antigravity-cli"; hooks="$home/config/hooks.json"
echo '{}' >"$home/config/config.json"
out="$(inst --target antigravity --profile "$home" --brain "$brain" --no-projects)"; check "antigravity: base install" 0 $?
edit_json "$hooks" '.[$g] = {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $c, timeout: $t}]}], Stop: [{type: "command", command: $c, timeout: $t}]} | .theirs = {PreToolUse: [{matcher: "run_command", hooks: [{type: "command", command: "true"}]}]}' \
  --argjson t "$OLD_TIMEOUT" --arg g "$AGY_GROUP" --arg c "bash '$tmp/old-kit/$OLD_HOOK' antigravity"
out="$(doc --profile "$home")"; contains "antigravity: doctor says the hook is still there" "$DOCTOR_WORD" "$out"
out="$(inst --target antigravity --profile "$home")"; check "antigravity: install over the old hook" 0 $?
contains "antigravity: install says it dropped the hook" "$OLD_HOOK $RETIRED_LINE" "$out"
hasnt "$hooks" "$OLD_HOOK" "antigravity"
[ "$(jq -r 'has("theirs") and has("agent-kit-guard") and (has("agent-kit-live") | not)' "$hooks")" = true ] || { echo "  antigravity: the groups are wrong: $(jq -c 'keys' "$hooks")"; fails=$((fails+1)); }
out="$(doc --profile "$home")"; lacks "antigravity: doctor is quiet about it now" "$DOCTOR_WORD" "$out"
[ "$state_before" = "$(find "$state" -type f | LC_ALL=C sort | xargs shasum)" ] || { echo "  antigravity: the old state files were touched"; fails=$((fails+1)); }

# --- the T3 Code folders of the Antigravity home, and uninstall ---------------------------------------------------------------------------
# With the home ~/.gemini install also fills each T3 Code folder, so the old hook can sit there too. HOME and T3CODE_HOME are temporary.
mkdir -p "$HOME/.gemini/config" "$HOME/.gemini/antigravity-cli"; echo '{}' >"$HOME/.gemini/config/config.json"
export T3CODE_HOME="$tmp/t3"
t3a="$T3CODE_HOME/userdata/$T3_PROVIDER_PATH/$T3_FOLDER_A"; t3b="$T3CODE_HOME/dev/$T3_PROVIDER_PATH/$T3_FOLDER_B"
mkdir -p "$t3a/config" "$t3b/config"; echo '{}' >"$t3a/config/config.json"; echo '{}' >"$t3b/config/config.json"
out="$(inst --target antigravity --profile "$HOME/.gemini" --brain "$brain" --no-projects)"; check "t3: base install" 0 $?
for f in "$HOME/.gemini/config/hooks.json" "$t3a/config/hooks.json" "$t3b/config/hooks.json"; do
  [ -f "$f" ] || { echo "  t3: install made no $f"; fails=$((fails+1)); continue; }
  edit_json "$f" '.[$g] = {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $c, timeout: $t}]}]} | .theirs = {PreToolUse: [{matcher: "run_command", hooks: [{type: "command", command: "true"}]}]}' \
    --argjson t "$OLD_TIMEOUT" --arg g "$AGY_GROUP" --arg c "bash '$tmp/old-kit/$OLD_HOOK' antigravity"
done
out="$(doc --profile "$HOME/.gemini")"; contains "t3: doctor names the first T3 folder" "$t3a/config/hooks.json: a $DOCTOR_WORD" "$out"
contains "t3: doctor names the second T3 folder" "$t3b/config/hooks.json: a $DOCTOR_WORD" "$out"
out="$(inst --target antigravity --profile "$HOME/.gemini")"; check "t3: install over the old hook" 0 $?
for f in "$HOME/.gemini/config/hooks.json" "$t3a/config/hooks.json" "$t3b/config/hooks.json"; do
  hasnt "$f" "$OLD_HOOK" "t3 ${f#"$tmp"/}"
  [ "$(jq -r 'has("theirs") and has("agent-kit-guard") and (has("agent-kit-live") | not)' "$f")" = true ] || { echo "  t3 ${f#"$tmp"/}: the groups are wrong: $(jq -c 'keys' "$f")"; fails=$((fails+1)); }
done
out="$(doc --profile "$HOME/.gemini")"; lacks "t3: doctor is quiet about it now" "$DOCTOR_WORD" "$out"
# uninstall with the old hook back in a file: it must not fail, and the owner's own group stays
edit_json "$t3a/config/hooks.json" '.[$g] = {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $c, timeout: $t}]}]}' \
  --argjson t "$OLD_TIMEOUT" --arg g "$AGY_GROUP" --arg c "bash '$tmp/old-kit/$OLD_HOOK' antigravity"
out="$(inst --target antigravity --profile "$HOME/.gemini" --uninstall)"; check "t3: uninstall" 0 $?
for f in "$HOME/.gemini/config/hooks.json" "$t3a/config/hooks.json" "$t3b/config/hooks.json"; do
  [ "$(jq -r 'has("theirs") and (has("agent-kit-guard") | not)' "$f")" = true ] || { echo "  uninstall ${f#"$tmp"/}: the groups are wrong: $(jq -c 'keys' "$f")"; fails=$((fails+1)); }
done
for mode in claude-owned claude-unowned; do
  prof="$tmp/un-$mode"; mkdir -p "$prof"; s="$prof/settings.json"
  out="$(inst --profile "$prof" --brain "$brain" --no-projects)"; check "$mode: install before uninstall" 0 $?
  edit_json "$s" '.hooks += $old' --argjson old "$(old_hooks_json)"
  out="$(inst --profile "$prof" --uninstall)"; check "$mode: uninstall with the old hook in settings.json" 0 $?
  jq -e . "$s" >/dev/null 2>&1 || { echo "  $mode: settings.json is no JSON after uninstall"; fails=$((fails+1)); }
done
[ "$state_before" = "$(find "$state" -type f | LC_ALL=C sort | xargs shasum)" ] || { echo "  t3: the old state files were touched"; fails=$((fails+1)); }

exit "$fails"
