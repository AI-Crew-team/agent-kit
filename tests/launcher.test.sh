#!/usr/bin/env bash
# The agent-kit command on a throwaway HOME, against a local remote made from this checkout.
# Usage: bash tests/launcher.test.sh
# shellcheck source=lib/dist.sh
source "$(dirname "$0")/lib/dist.sh"

readonly V1=v9.0.0 V2=v9.0.1 V_TEST=v9.0.2-rc1
readonly T3_FIELD="Config folder" NONE_YET="no accounts yet"
readonly TOKEN=hidden-login-text BRAIN_SECRET=hidden-brain-text RULES_SECRET=hidden-rules-text
readonly JSON_KEYS='["brain","hook","name","profile","t3","tool","version"]' T3_KEYS='["command","field","value"]'
readonly PICK_TITLE="Choose an account" PICK_WAIT_TENTHS=300 KEY_PAUSE=0.5

setup_home
copy_checkout "$tmp/dist"
gitc -C "$tmp/dist" tag "$V1"
git clone -q --bare "$tmp/dist" "$tmp/origin.git"
git -C "$tmp/dist" remote add origin "$tmp/origin.git"
source_dir="$home/.local/share/agent-kit/source"
mkdir -p "$(dirname "$source_dir")"
git clone -q "$tmp/origin.git" "$source_dir"
accounts_file="$home/.config/agent-kit/accounts.tsv"

kit() { (cd "$tmp/proj" && run_bounded bash "$source_dir/agent-kit" "$@" </dev/null 2>&1); }

# --- a fresh machine: looking changes nothing and starts no setup -----------------------------------------------------
before="$(snapshot "$home")"
out="$(kit accounts)"; ok_exit "fresh accounts" 0 $?
contains "fresh accounts" "$NONE_YET" "$out"
out="$(kit inspect codex-main)"; ok_exit "fresh inspect" 0 $?
contains "fresh inspect" "$NONE_YET" "$out"
out="$(kit inspect codex-main --json)"; ok_exit "fresh inspect --json" 0 $?
contains "fresh inspect --json" "$NONE_YET" "$out"
[ "$before" = "$(snapshot "$home")" ] || fail "fresh machine: accounts or inspect changed HOME"
[ ! -e "$accounts_file" ] || fail "fresh machine: setup ran"

# --- add -------------------------------------------------------------------------------------------------------------
mkdir -p "$home/mybrain"; cp -R "$source_dir/brain-template/." "$home/mybrain/"
echo "$BRAIN_SECRET" >>"$home/mybrain/taste.md"
out="$(kit add codex-main --brain "$home/mybrain")"; ok_exit "add codex-main" 0 $?
[ -f "$home/.codex-main/.agent-kit/manifest.json" ] || { fail "add codex-main left no manifest: $out"; finish; }
out="$(kit add claude-main --folder "$home/.claude" --no-brain)"; ok_exit "add claude-main" 0 $?
out="$(kit add claude-work --no-brain)"; ok_exit "add claude-work" 0 $?

out="$(kit accounts)"; ok_exit "accounts" 0 $?
for name in codex-main claude-main claude-work; do contains "accounts" "$name" "$out"; done
contains "accounts" "Claude Code" "$out"

# One folder has one account, however its path is written.
ln -s "$home/.claude-work" "$home/link-to-work"
for same in "$home/./.claude-work" "$home/.claude-work/" "$home/link-to-work"; do
  out="$(kit add claude-again --folder "$same" --no-brain)"; ok_exit "add $same again" 1 $?
  contains "add $same again" "belongs to claude-work" "$out"
done
rm "$home/link-to-work"

# --- inspect ---------------------------------------------------------------------------------------------------------
printf '{"tokens":{"access_token":"%s"}}\n' "$TOKEN" >"$home/.codex-main/auth.json"
printf 'API_KEY=%s\n' "$TOKEN" >>"$home/.codex-main/.env"
printf '%s\n' "$RULES_SECRET" >"$home/.codex-main/AGENTS.own.md"
printf '{"claudeAiOauth":{"accessToken":"%s"}}\n' "$TOKEN" >"$home/.claude-work/.credentials.json"

before="$(snapshot "$home")"
text="$(kit inspect codex-main)"; ok_exit "inspect" 0 $?
json="$(kit inspect codex-main --json)"; ok_exit "inspect --json" 0 $?
[ "$before" = "$(snapshot "$home")" ] || fail "inspect changed something"
for part in codex-main "$home/.codex-main" "$V1" "$T3_FIELD"; do contains "inspect text" "$part" "$text"; done
grep -qi 'brain.*yes' <<<"$text" || fail "inspect text: no line says the brain is attached: $text"
grep -qi 'hook.*yes' <<<"$text" || fail "inspect text: no line says the hook is registered: $text"
for hidden in "$TOKEN" "$BRAIN_SECRET" "$RULES_SECRET" "$home/mybrain" access_token API_KEY; do
  lacks "inspect text" "$hidden" "$text"
  lacks "inspect --json" "$hidden" "$json"
done
jq -e . >/dev/null 2>&1 <<<"$json" || fail "inspect --json is not JSON: $json"
jsonq() { jq -e --arg v "${2:-}" "$1" >/dev/null 2>&1 <<<"$json" || fail "inspect --json: $1 (${2:-}) is false in $json"; }
jsonq "(keys) == $JSON_KEYS"
jsonq "(.t3 | keys) == $T3_KEYS"
jsonq '.name == $v' codex-main
jsonq '.tool == $v' codex
jsonq '.profile == $v' "$home/.codex-main"
jsonq '.version == $v' "$V1"
jsonq '.brain == true or .brain == "yes"'
jsonq '.hook == true or .hook == "yes"'
jsonq '.t3.field == $v' "$T3_FIELD"
jsonq '.t3.value == $v' "$home/.codex-main"
jsonq '.t3.command == $v' codex

json="$(kit inspect claude-work --json)"; ok_exit "inspect claude-work" 0 $?
jsonq '.tool == $v' claude
jsonq '.brain == false or .brain == "no"'
jsonq '.hook == true or .hook == "yes"'
jsonq '.t3.command == $v' claude
lacks "inspect claude-work" "$TOKEN" "$json"

# A hooks file that holds only the person's own hook is not the kit's hook.
cp "$home/.codex-main/hooks.json" "$tmp/hooks.json"
printf '{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"echo mine"}]}]}}\n' >"$home/.codex-main/hooks.json"
json="$(kit inspect codex-main --json)"
jsonq '.hook == false or .hook == "no"'
cp "$tmp/hooks.json" "$home/.codex-main/hooks.json"

manifest="$home/.codex-main/.agent-kit/manifest.json"
cp "$manifest" "$tmp/manifest.json"
jq 'del(.release)' "$tmp/manifest.json" >"$manifest"
json="$(kit inspect codex-main --json)"
jsonq '.version == $v' unknown
cp "$tmp/manifest.json" "$manifest"

out="$(kit inspect codex-none)"; ok_exit "inspect of an unknown account" 1 $?
contains "inspect of an unknown account" codex-none "$out"

# --- the settings variable -------------------------------------------------------------------------------------------
out="$(kit codex-main --flag)"; ok_exit "start codex-main" 0 $?
contains "start codex-main" "STUB codex CODEX_HOME=$home/.codex-main args=--flag" "$out"
out="$(kit claude-work)"
contains "start claude-work" "STUB claude CLAUDE_CONFIG_DIR=$home/.claude-work" "$out"
out="$(CLAUDE_CONFIG_DIR=/elsewhere kit claude-main)"
contains "start in the usual folder sets no variable" "STUB claude CLAUDE_CONFIG_DIR=unset" "$out"

# --- the list picker -------------------------------------------------------------------------------------------------
# script(1) gives the command a terminal. The two flavours take different arguments.
pty() {   # pty SCRIPT-FILE
  if script --version 2>/dev/null | grep -q util-linux; then script -qec "bash '$1'" /dev/null
  else script -q /dev/null bash "$1"; fi
}
# pick_with WAIT-TEXT KEYS ARGS...: starts the command on a terminal, sends KEYS once WAIT-TEXT shows. Sets picked.
pick_with() {
  local wait_for="$1" keys="$2" pid i; shift 2
  { printf 'cd %q\n' "$tmp/proj"; printf 'bash %q' "$source_dir/agent-kit"; [ $# -eq 0 ] || printf ' %q' "$@"
    printf '\necho PICK-EXIT=$?\n'; } >"$tmp/pick.sh"
  rm -f "$tmp/keys"; mkfifo "$tmp/keys"; : >"$tmp/pick.out"
  pty "$tmp/pick.sh" <"$tmp/keys" >"$tmp/pick.out" 2>&1 &
  pid=$!
  exec 3>"$tmp/keys"
  for ((i = 0; i < PICK_WAIT_TENTHS; i++)); do
    ! grep -q -- "$wait_for" "$tmp/pick.out" || break
    sleep 0.1
  done
  sleep "$KEY_PAUSE"   # the list is drawn before the terminal is in key mode on a slow machine
  printf '%b' "$keys" >&3 2>/dev/null
  for ((i = 0; i < PICK_WAIT_TENTHS; i++)); do
    ! grep -q 'PICK-EXIT=' "$tmp/pick.out" || break
    sleep 0.1
  done
  grep -q 'PICK-EXIT=' "$tmp/pick.out" || { fail "picker did not end after keys '$keys'"; kill "$pid" 2>/dev/null; }
  exec 3>&-
  wait "$pid" 2>/dev/null
  picked="$(tr -d '\r' <"$tmp/pick.out")"
}

printf 'if { : </dev/tty; } 2>/dev/null; then echo PTY-OK; fi\n' >"$tmp/probe.sh"
if command -v script >/dev/null 2>&1 && pty "$tmp/probe.sh" </dev/null 2>/dev/null | grep -q PTY-OK; then
  kit claude-work >/dev/null   # the last one used here
  pick_with "$PICK_TITLE" '\r'
  contains "picker: enter starts the last used account" "STUB claude CLAUDE_CONFIG_DIR=$home/.claude-work" "$picked"
  pick_with "$PICK_TITLE" 'j\r'
  contains "picker: j moves on, round to the first" "STUB codex CODEX_HOME=$home/.codex-main" "$picked"
  pick_with "$PICK_TITLE" 'work\r'
  contains "picker: typing filters" "STUB claude CLAUDE_CONFIG_DIR=$home/.claude-work" "$picked"
  pick_with "$PICK_TITLE" '\r' claude
  contains "picker: agent-kit claude offers the claude accounts" "STUB claude" "$picked"
  lacks "picker: agent-kit claude lists no codex account" codex-main "$picked"
  pick_with "$PICK_TITLE" '\033'
  lacks "picker: esc starts nothing" "STUB " "$picked"
  lacks "picker: esc is not success" "PICK-EXIT=0" "$picked"
else
  echo "  SKIP the list picker: no script(1) that gives a terminal here"
fi

# --- update ----------------------------------------------------------------------------------------------------------
echo second >"$tmp/dist/kit/second.txt"
git -C "$tmp/dist" add -A; gitc -C "$tmp/dist" commit -qm second; gitc -C "$tmp/dist" tag "$V2"
echo third >"$tmp/dist/kit/third.txt"
git -C "$tmp/dist" add -A; gitc -C "$tmp/dist" commit -qm third; gitc -C "$tmp/dist" tag "$V_TEST"
git -C "$tmp/dist" push -q origin main "$V2" "$V_TEST"
out="$(kit update)"; ok_exit "update" 0 $?
for name in codex-main claude-work; do
  contains "update" "$name: $V2" "$out"
  [ "$(jq -r .release "$home/.$name/.agent-kit/manifest.json")" = "$V2" ] || fail "update: $name is not on $V2"
done
json="$(kit inspect codex-main --json)"
jsonq '.version == $v' "$V2"

# --- remove ----------------------------------------------------------------------------------------------------------
out="$(kit remove claude-work)"; ok_exit "remove one" 0 $?
out="$(kit accounts)"
lacks "remove one" claude-work "$out"
contains "remove one keeps the others" codex-main "$out"
[ ! -e "$home/.claude-work/.agent-kit/manifest.json" ] || fail "remove one: the manifest stays"
[ -f "$home/.claude-work/.credentials.json" ] || fail "remove one: the login file is gone"
[ -f "$home/.codex-main/.agent-kit/manifest.json" ] || fail "remove one: it took another account too"

out="$(kit remove)"; ok_exit "remove all" 0 $?
for folder in .codex-main .claude; do
  [ ! -e "$home/$folder/.agent-kit/manifest.json" ] || fail "remove all: $folder keeps its manifest"
done
[ -f "$home/.codex-main/auth.json" ] || fail "remove all: the login file is gone"
[ -f "$home/mybrain/taste.md" ] || fail "remove all: the brain is gone"
before="$(snapshot "$home")"
out="$(kit accounts)"; ok_exit "accounts after remove all" 0 $?
contains "accounts after remove all" "$NONE_YET" "$out"
[ "$before" = "$(snapshot "$home")" ] || fail "accounts after remove all set something up again"

finish
