#!/usr/bin/env bash
# install, update, rollback and uninstall with AGENT_KIT_OS=windows and the stubs of tests/lib/windows-stubs.sh: each tool's
# hook command form, paths with a space, an apostrophe and a non-ASCII letter, a reinstall that changes nothing, the
# person's own hooks, junctions, the ## Windows section, Antigravity refused.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/windows-stubs.sh"
readonly EXIT_REFUSED=2
readonly GUARD_TIMEOUT_S=60
readonly PS_WORD_COUNT=5
readonly EXTRA_ENTRY='PreToolUse|PowerShell|command-guard|60'
readonly TAIL_LONG=20 TAIL_MID=10 TAIL_SHORT=5 SHOWN=3
readonly BASH_AT=1 RUN_AT=2 SCRIPT_AT=3 TOOL_AT=4
readonly SUB_AT=3 VERB_AT=4
readonly GIT_FILE_MODE=100644
readonly EXEC_ARGS_MIN=2
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
windows_stubs "$tmp/stubs"
fail() { echo "  $*"; fails=$((fails + 1)); }

export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
export USERPROFILE; USERPROFILE="$(winback "$HOME")"
export AGENT_KIT_JQ="$FAKE_JQ" AGENT_KIT_BASH_EXE="$WIN_BASH_EXE" AGENT_KIT_RELEASES="$tmp/releases"
export AGENT_KIT_MERGE_WORD_LOG="$tmp/mw.jsonl" AGENT_KIT_PUSH_GUARD_LOG="$tmp/pg.jsonl"
unset AGENT_KIT_OS AGENT_KIT_KEEP_HOME AGENT_KIT_SETTINGS

# A checkout with a copy of the real kit, two tags and an origin.
repo="$tmp/pack o'neil é"; kit="$repo/kit"; origin="$tmp/origin.git"
mkdir -p "$repo"; cp -R "$src/kit" "$kit"
[ -f "$kit/bin/windows/run" ] || { fail "kit/bin/windows/run is missing"; exit 1; }
git init -q --bare -b main "$origin"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" config core.hooksPath /dev/null
git -C "$repo" remote add origin "$origin"
git -C "$repo" add -A; git -C "$repo" commit -q -m v1; git -C "$repo" tag v1
printf 'fresh\n' >"$kit/docs/zz-v2.md"; git -C "$repo" add -A; git -C "$repo" commit -q -m v2; git -C "$repo" tag v2
git -C "$repo" push -q origin main v1 v2 >/dev/null 2>&1
# As Git for Windows is set up by default.
git -C "$repo" config core.autocrlf true

# win SCRIPT ARGS...: a kit script as Windows runs it.
win() { bash "$kit/bin/windows/run" "$@" 2>&1; }
snap() { [ ! -d "$1" ] || (cd "$1" && find . -path ./.agent-kit -prune -o -print | LC_ALL=C sort | while IFS= read -r p; do
  if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"; elif [ -d "$p" ]; then echo "D $p"; else echo "F $p $(shasum "$p" | cut -d' ' -f1)"; fi; done); }
quiet() {   # quiet LABEL OUTPUT: no planned change
  ! grep -qE '^  [+~-] ' <<<"$2" || fail "$1: a change was planned: $(grep -E '^  [+~-] ' <<<"$2" | head -n "$TAIL_SHORT")"
}

# kit_entries FILE: one line per kit hook: event|matcher|hook name|timeout. A hook is the kit's when its command or an
# argument names hooks/<name>/run.sh, with either slash.
kit_entries() {
  jq -r '.hooks // {} | to_entries[] | .key as $e | .value[] | (.matcher // "") as $m | .hooks[]
    | ([.command, (.args // [])[]] | map(tostring | gsub("\\\\"; "/")) | join(" ")) as $t
    | select($t | test("hooks/[a-z-]+/run\\.sh"))
    | [$e, $m, ($t | capture("hooks/(?<n>[a-z-]+)/run\\.sh").n), (.timeout | tostring)] | join("|")' "$1" | LC_ALL=C sort
}
# The person's own hooks: every hook whose command starts with "mine ", with its event and matcher.
mine_entries() {
  jq -cS '[.hooks // {} | to_entries[] | .key as $e | .value[] | (.matcher // "") as $m | .hooks[] | select((.command // "") | startswith("mine ")) | [$e, $m, .]] | sort' "$1"
}
seed_claude() {
  cat >"$1/settings.json" <<'J'
{"model": "m", "hooks": {
  "PreToolUse": [
    {"matcher": "Bash", "hooks": [{"type": "command", "command": "mine bash-check"}]},
    {"matcher": "PowerShell", "hooks": [{"type": "command", "command": "mine ps-check", "timeout": 7}]},
    {"matcher": "Write", "hooks": [{"type": "command", "command": "mine exec", "args": ["a b", "it's"]}]}
  ],
  "SessionStart": [{"hooks": [{"type": "command", "command": "mine start"}]}]
}}
J
}

main_repo="$tmp/on main"; git init -q -b main "$main_repo"
git -C "$main_repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m one
guard_payload() {   # guard_payload TOOL_NAME COMMAND
  jq -nc --arg n "$1" --arg c "$2" --arg d "$main_repo" \
    '{session_id: "s-1", transcript_path: "", cwd: $d, hook_event_name: "PreToolUse", tool_name: $n, tool_input: {command: $c}}'
}
denies() { jq -e '(.hookSpecificOutput.permissionDecision // .decision) == "deny"' >/dev/null 2>&1 <<<"$1"; }
readonly PUSH_MAIN="& 'C:\\Program Files\\Git\\cmd\\git.exe' push origin main"

# --- claude -----------------------------------------------------------------
claude="$tmp/Profiles O'Brien é/claude"; mkdir -p "$claude"; seed_claude "$claude"
mine_before="$(mine_entries "$claude/settings.json")"
# What the kit registers elsewhere, to compare with.
unix="$tmp/unix"; mkdir -p "$unix"
AGENT_KIT_OS=linux bash "$kit/bin/install" --profile "$unix" >/dev/null 2>&1 || fail "fixture: unix install failed"
! jq -e '[.hooks.PreToolUse[] | select(.matcher == "PowerShell")] | length > 0' "$unix/settings.json" >/dev/null || fail "unix: a PowerShell matcher was added"
! grep -qx '## Windows' "$unix/AGENTS.md" || fail "unix: AGENTS.md has a Windows section"

: >"$MKLINK_LOG"
out="$(win install --profile "$claude")"; rc=$?
check "claude install" 0 "$rc"; [ "$rc" = 0 ] || { sed 's/^/    /' <<<"$out" | tail -n "$TAIL_LONG"; exit 1; }
settings="$claude/settings.json"
want="$( { kit_entries "$unix/settings.json"; echo "$EXTRA_ENTRY"; } | LC_ALL=C sort)"
got="$(kit_entries "$settings")"
[ "$got" = "$want" ] || { fail "claude hooks differ from the unix set plus the PowerShell guard:"; diff <(echo "$want") <(echo "$got") | sed 's/^/    /' | head -n "$TAIL_MID"; }
[ "$(mine_entries "$settings")" = "$mine_before" ] || fail "claude: the person's hooks changed: $(mine_entries "$settings")"
forms="$(jq -r --arg bash "$WIN_BASH_EXE" --argjson min "$EXEC_ARGS_MIN" '
  [.hooks[][].hooks[] | select((.command // "") | startswith("mine ") | not)
   | (.command | gsub("\\\\"; "/")) as $c | ((.args // []) | map(gsub("\\\\"; "/"))) as $a
   | select((.type == "command" and $c == $bash and ($a | length) >= $min and ($a[0] | test("^C:.*/bin/windows/run$"))
             and ($a[1] | test("^C:.*hooks/[a-z-]+/run\\.sh$"))) | not)] | .[] | tojson' "$settings")"
[ -z "$forms" ] || fail "claude: not the exec form: $(head -n "$SHOWN" <<<"$forms")"
while IFS= read -r p; do
  [ -f "$(posix_of "$p")" ] || fail "claude: a hook names a file that is not there: $p"
done < <(jq -r '.hooks[][].hooks[] | select((.command // "") | startswith("mine ") | not) | .args[0], .args[1]' "$settings")
jq -e '.hooks.PreToolUse[] | select(.matcher == "PowerShell") | .hooks[] | select((.args // []) | length > 0) | .args | .[-1] == "claude"' "$settings" >/dev/null ||
  fail "claude: the PowerShell guard does not get the argument claude"

# The rendered hooks run: the PowerShell guard and push-guard both refuse a push of main.
run_exec() {   # run_exec FILTER PAYLOAD
  local words=() w
  while IFS= read -r w; do words+=("$(posix_of "$w")"); done < <(jq -r "[.hooks.PreToolUse[] | $1] | .[0] | .args[]" "$settings")
  [ "${#words[@]}" -gt 0 ] || return 1
  AGENT_KIT_OS=windows bash "${words[0]}" "${words[@]:1}" <<<"$2" 2>/dev/null
}
ans="$(run_exec 'select(.matcher == "PowerShell") | .hooks[] | select(.args)' "$(guard_payload PowerShell "$PUSH_MAIN")")"
denies "$ans" || fail "claude: the rendered PowerShell guard did not refuse a push of main: $ans"
ans="$(run_exec 'select(.matcher == "PowerShell") | .hooks[] | select(.args)' "$(guard_payload PowerShell 'git status')")"
[ -z "$ans" ] || fail "claude: the rendered PowerShell guard answered git status: $ans"
ans="$(run_exec '.hooks[] | select((.args // [])[1] // "" | test("push-guard"))' "$(guard_payload Bash 'git push origin main')")"
denies "$ans" || fail "claude: the rendered push-guard did not refuse a push of main: $ans"

# Junctions, made by mklink /J.
for l in kit-bin kit-docs; do
  [ -L "$claude/$l" ] || fail "claude: $l is not a link"
  grep -qF "$(winback "$claude/$l")"$'\t' "$MKLINK_LOG" || fail "claude: $l was not made with mklink /J"
done
links="$(find "$claude/skills" -mindepth 1 -maxdepth 1 -type l | wc -l | tr -d ' ')"
[ "$links" -gt 0 ] && [ "$(grep -cF "$(winback "$claude/skills")\\" "$MKLINK_LOG")" = "$links" ] || fail "claude: the $links skill links were not all made with mklink /J"

# The ## Windows section, with the command that runs a kit-bin tool from PowerShell.
windows_section() {   # windows_section AGENTS.md PROFILE
  local section line words=()
  grep -qx '## Windows' "$1" || { fail "$2: no ## Windows section"; return; }
  section="$(sed -n '/^## Windows$/,$p' "$1")"
  line="$(grep -F 'host/code-host info' <<<"$section" | head -1)"
  [ -n "$line" ] || { fail "$2: the section lacks the kit-bin command"; return; }
  line="${line#*\& }"; line="& ${line%%info*}info"
  while IFS= read -r w; do words+=("$(slashed "$w")"); done < <(ps_words "$line")
  [ "${words[BASH_AT]:-}" = "$WIN_BASH_EXE" ] && [ "${words[RUN_AT]:-}" = "$(win_of "$2/kit-bin/windows/run")" ] && [ "${words[SUB_AT]:-}" = host/code-host ] && [ "${words[VERB_AT]:-}" = info ] ||
    fail "$2: the command in ## Windows is wrong: $line"
}
windows_section "$claude/AGENTS.md" "$claude"

# Reinstall changes nothing.
before="$(snap "$claude")"
out="$(win install --profile "$claude")"; check "claude reinstall" 0 $?
quiet "claude reinstall" "$out"
[ "$before" = "$(snap "$claude")" ] || fail "claude: reinstall changed the profile"

# doctor: clean on the fresh install, and it notices a hook that names a bash.exe that is not the machine's.
findings() { win doctor --profile "$claude" | grep -E '^ *(FAIL|warn) ' | LC_ALL=C sort; }
healthy="$(findings)"
! grep -iE '^ *FAIL .*(junction|jq|bash\.exe|hook command)' <<<"$healthy" || fail "doctor: a finding on a fresh Windows install"
cp "$settings" "$tmp/settings.keep"
jq --argjson min "$EXEC_ARGS_MIN" '(.hooks.PreToolUse[].hooks[] | select((.args // []) | length >= $min)) |= {type: "command", command: ("bash " + (.args[1]))}' "$tmp/settings.keep" >"$settings"
[ "$(findings)" != "$healthy" ] || fail "doctor: says nothing about hook commands in the unix form"
cp "$tmp/settings.keep" "$settings"

# --- update and rollback ------------------------------------------------------
in_release() {   # in_release LABEL TAG: every kit hook runs from that release copy
  local stray
  stray="$(jq -r --arg r "$(win_of "$AGENT_KIT_RELEASES/$2/kit/")" --argjson paths "$EXEC_ARGS_MIN" '.hooks[][].hooks[] | select((.command // "") | startswith("mine ") | not)
    | (.args // [])[0:$paths][] | gsub("\\\\"; "/") | select(startswith($r) | not)' "$settings")"
  [ -z "$stray" ] || fail "$1: a hook path is not in $2: $(head -n "$SHOWN" <<<"$stray")"
  [ "$(kit_entries "$settings")" = "$want" ] || fail "$1: the set of kit hooks changed"
  [ "$(mine_entries "$settings")" = "$mine_before" ] || fail "$1: the person's hooks changed"
  [ "$(readlink "$claude/kit-bin")" = "$AGENT_KIT_RELEASES/$2/kit/bin" ] || fail "$1: kit-bin does not point into $2: $(readlink "$claude/kit-bin")"
}
for tag in v1 v2; do
  out="$(win update --profile "$claude" --tag "$tag")"; check "update to $tag" 0 $? || true
  in_release "update to $tag" "$tag"
  crlf="$(grep -rlI $'\r' "$AGENT_KIT_RELEASES/$tag/kit/bin" "$AGENT_KIT_RELEASES/$tag/kit/hooks" 2>/dev/null | head -n "$SHOWN")"
  [ -d "$AGENT_KIT_RELEASES/$tag" ] && [ -z "$crlf" ] || fail "release $tag holds CRLF files or is missing: $crlf"
done
out="$(win update --profile "$claude" --rollback)"; check "rollback" 0 $?
in_release "rollback" v1

# Two names that differ only by case cannot both be checked out on Windows: update stops and changes nothing.
printf 'a\n' >"$kit/docs/zz-Case.md"; git -C "$repo" add "kit/docs/zz-Case.md" 2>/dev/null
blob="$(printf 'b\n' | git -C "$repo" hash-object -w --stdin)"
git -C "$repo" update-index --add --cacheinfo "$GIT_FILE_MODE,$blob,kit/docs/zz-case.md"
git -C "$repo" commit -q -m v3; git -C "$repo" tag v3; git -C "$repo" push -q origin v3 >/dev/null 2>&1
before="$(snap "$claude")"
out="$(win update --profile "$claude" --tag v3)"; rc=$?
[ "$rc" != 0 ] && grep -qi 'zz-case' <<<"$out" || fail "a case collision in a release did not stop update with its name: rc=$rc $(tail -n "$SHOWN" <<<"$out")"
[ "$before" = "$(snap "$claude")" ] || fail "the refused update changed the profile"

# --- uninstall -----------------------------------------------------------------
out="$(win install --profile "$claude" --uninstall)"; check "claude uninstall" 0 $?
[ -z "$(kit_entries "$settings")" ] || fail "uninstall left kit hooks: $(kit_entries "$settings")"
[ "$(mine_entries "$settings")" = "$mine_before" ] || fail "uninstall changed the person's hooks"
[ ! -e "$claude/kit-bin" ] && [ ! -L "$claude/kit-bin" ] && [ ! -L "$claude/kit-docs" ] || fail "uninstall left a junction"
[ -z "$(find "$claude/skills" -type l 2>/dev/null)" ] || fail "uninstall left skill links"
[ ! -e "$claude/AGENTS.md" ] || fail "uninstall left AGENTS.md"
[ -f "$kit/bin/install" ] && [ -f "$AGENT_KIT_RELEASES/v1/kit/bin/install" ] || fail "uninstall removed files through a junction"

# --- codex and grok --------------------------------------------------------------
# ps_hook TOOL FILE KEY: the hook command is `& 'BASH' 'RUN' 'SCRIPT' TOOL`, and run as PowerShell would it guards.
ps_hook() {
  local tool="$1" file="$2" key="$3" cmd words=() w ans
  cmd="$(jq -r '[.hooks.PreToolUse[].hooks[] | select(.command | test("command-guard"))] | if length == 1 then .[0].command else "COUNT \(length)" end' "$file")"
  jq -e --arg k "$key" --argjson t "$GUARD_TIMEOUT_S" 'any(.hooks.PreToolUse[].hooks[]; (.command | test("command-guard")) and .timeout == $t
    and (if $k == "onFailure" then .onFailure == "block" else .failClosed == true end))' "$file" >/dev/null || fail "$tool: timeout or $key lost"
  while IFS= read -r w; do words+=("$w"); done < <(ps_words "$cmd")
  if [ "${#words[@]}" != "$PS_WORD_COUNT" ] || [ "${words[0]}" != '&' ] || [ "$(slashed "${words[BASH_AT]}")" != "$WIN_BASH_EXE" ] || [ "${words[TOOL_AT]}" != "$tool" ]; then
    fail "$tool: not the PowerShell form: $cmd"; return
  fi
  # Codex trusts a hook by its command text, so its RUN goes through the profile's kit-bin and survives updates.
  local run_dir=bin; [ "$tool" != codex ] || run_dir="kit-bin"
  case "$(slashed "${words[RUN_AT]}")" in C:*/"$run_dir"/windows/run) ;; *) fail "$tool: RUN is ${words[RUN_AT]}" ;; esac
  case "$(slashed "${words[SCRIPT_AT]}")" in C:*hooks/command-guard/run.sh) ;; *) fail "$tool: SCRIPT is ${words[SCRIPT_AT]}" ;; esac
  # the quote in a variable: bash 3.2 keeps the backslash of an escaped one inside "${...}"
  local quote="'"
  for w in "${words[@]}"; do
    [[ "$w" != *\'* ]] || [[ "$cmd" == *"${w//$quote/$quote$quote}"* ]] || fail "$tool: an apostrophe in a path is not doubled: $cmd"
  done
  local name=Bash; [ "$tool" != grok ] || name=run_terminal_command
  ans="$(AGENT_KIT_OS=windows bash "$(posix_of "${words[RUN_AT]}")" "$(posix_of "${words[SCRIPT_AT]}")" "$tool" <<<"$(guard_payload "$name" "$PUSH_MAIN")" 2>/dev/null)"
  denies "$ans" || fail "$tool: the rendered hook did not refuse a push of main: $ans"
  ans="$(AGENT_KIT_OS=windows bash "$(posix_of "${words[RUN_AT]}")" "$(posix_of "${words[SCRIPT_AT]}")" "$tool" <<<"$(guard_payload "$name" 'git status')" 2>/dev/null)"
  [ -z "$ans" ] || fail "$tool: the rendered hook answered git status: $ans"
}
for tool in codex grok; do
  home="$tmp/Profiles O'Brien é/$tool"; mkdir -p "$home"
  case "$tool" in codex) file="$home/hooks.json"; key=onFailure ;; grok) file="$home/hooks/agent-kit.json"; key=failClosed; mkdir -p "$home/hooks" ;; esac
  if [ "$tool" = codex ]; then echo '{"hooks": {"PreToolUse": [{"hooks": [{"type": "command", "command": "mine codex"}]}]}}' >"$file"; fi
  out="$(win install --target "$tool" --profile "$home")"; rc=$?
  check "$tool install" 0 "$rc"; [ "$rc" = 0 ] || { tail -n "$TAIL_MID" <<<"$out"; continue; }
  ps_hook "$tool" "$file" "$key"
  if [ "$tool" = codex ]; then
    grep -qF 'kit-bin' <<<"$(jq -r '.hooks.PreToolUse[].hooks[].command' "$file")" || fail "codex: the hook lost the PROFILE/kit-bin form"
  fi
  [ -L "$home/kit-bin" ] || fail "$tool: kit-bin is not a junction"
  windows_section "$home/AGENTS.md" "$home"
  before="$(snap "$home")"
  out="$(win install --target "$tool" --profile "$home")"; check "$tool reinstall" 0 $?
  quiet "$tool reinstall" "$out"
  [ "$before" = "$(snap "$home")" ] || fail "$tool: reinstall changed the home"
  for step in "--tag v1" "--tag v2" "--rollback"; do
    # shellcheck disable=SC2086  # two words
    out="$(win update --profile "$home" $step)"; check "$tool update $step" 0 $?
    ps_hook "$tool" "$file" "$key"
  done
  [ "$(readlink "$home/kit-bin")" = "$AGENT_KIT_RELEASES/v1/kit/bin" ] || fail "$tool: kit-bin after rollback: $(readlink "$home/kit-bin")"
  out="$(win install --target "$tool" --profile "$home" --uninstall)"; check "$tool uninstall" 0 $?
  [ -z "$(jq -r '.. | .command? // empty | select(test("command-guard"))' "$file" 2>/dev/null)" ] || fail "$tool: uninstall left the guard"
  [ "$tool" != codex ] || jq -e 'any(.hooks.PreToolUse[].hooks[]; .command == "mine codex")' "$file" >/dev/null || fail "codex: uninstall removed the person's hook"
  [ ! -L "$home/kit-bin" ] || fail "$tool: uninstall left the junction"
done

# --- the brain path ----------------------------------------------------------
# Agents on Windows read it in C:/ form, which PowerShell opens too; elsewhere it stays as it is.
brain="$tmp/my brain é"; mkdir -p "$brain"; echo '# index' >"$brain/index.md"
brain_paths() {   # brain_paths LABEL TOOL PROFILE WANT
  grep -qxF "Read \`$4/index.md\` at the start of every session." "$3/AGENTS.md" || fail "$1 $2: AGENTS.md does not name $4: $(grep -F index.md "$3/AGENTS.md")"
  case "$2" in
    claude) jq -e --arg b "$4" '.env.BRAIN_DIR == $b' "$3/settings.json" >/dev/null || fail "$1 claude: env.BRAIN_DIR is $(jq -r .env.BRAIN_DIR "$3/settings.json")" ;;
    codex) grep -qxF "BRAIN_DIR='$4'" "$3/.env" || fail "$1 codex: .env holds $(cat "$3/.env" 2>&1)" ;;
    grok) grep -qE "^[[:space:]]*(env\.)?BRAIN_DIR[[:space:]]*=" "$3/config.toml" && grep -F BRAIN_DIR "$3/config.toml" | grep -qF "\"$4\"" ||
      fail "$1 grok: config.toml holds $(grep -F BRAIN_DIR "$3/config.toml" 2>&1)" ;;
  esac
}
for tool in claude codex grok; do
  home="$tmp/with brain/$tool"; mkdir -p "$home"
  out="$(win install --target "$tool" --profile "$home" --brain "$brain")"; rc=$?
  check "$tool install with a brain" 0 "$rc"; [ "$rc" = 0 ] || { tail -n "$TAIL_MID" <<<"$out"; continue; }
  brain_paths windows "$tool" "$home" "$(win_of "$brain")"
  out="$(win install --target "$tool" --profile "$home")"; check "$tool reinstall with a brain" 0 $?
  quiet "$tool reinstall with a brain" "$out"
  home="$tmp/with brain/unix-$tool"; mkdir -p "$home"
  # From the real kit: the unix Grok form cannot quote the apostrophe in the copy's path.
  out="$(AGENT_KIT_OS=linux bash "$src/kit/bin/install" --target "$tool" --profile "$home" --brain "$brain" 2>&1)" ||
    fail "unix $tool install with a brain failed: $(tail -n "$TAIL_MID" <<<"$out")"
  brain_paths unix "$tool" "$home" "$brain"
done

# --- antigravity -------------------------------------------------------------------
gemini="$tmp/Profiles O'Brien é/gemini"; mkdir -p "$gemini/config"; echo '{}' >"$gemini/config/hooks.json"
before="$(cd "$gemini" && find . | LC_ALL=C sort)"; : >"$MKLINK_LOG"
out="$(win install --target antigravity --profile "$gemini")"; check "antigravity is refused" "$EXIT_REFUSED" $?
grep -qi 'windows' <<<"$out" || fail "antigravity: the refusal does not say Windows: $out"
[ "$before" = "$(cd "$gemini" && find . | LC_ALL=C sort)" ] && [ "$(cat "$gemini/config/hooks.json")" = '{}' ] && [ ! -s "$MKLINK_LOG" ] || fail "antigravity: something was written"
exit "$((fails > 0))"
