#!/usr/bin/env bash
# command-guard on Windows: what a shell call holds is PowerShell (codex and grok, and Claude Code's PowerShell tool), read
# by kit/hooks/command-guard/powershell.pl into the plain Bash form the guards know. A table of commands that must be
# refused and one that must pass, for codex, grok and claude, plus the direct answers of powershell.pl. Exit code: 0 or 1.
# shellcheck disable=SC2016  # PowerShell text
source "$(dirname "$0")/../lib/lib.sh"
source "$src/kit/hooks/reviewed-fixture.sh"
readonly PARALLEL=6
readonly REQ_NO=31
readonly TOOLS="codex grok claude"
readonly SHOWN_SHORT=200 SHOWN_LONG=300 POLL_S=0.1
readonly KILL_ID=4321
readonly REASON_LINE=2
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/user" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
export CODEX_HOME="$HOME/.codex" GROK_HOME="$HOME/.grok" T3CODE_HOME="$tmp/no-t3"
export AGENT_KIT_MERGE_WORD_LOG="$tmp/mw.jsonl" AGENT_KIT_PUSH_GUARD_LOG="$tmp/pg.jsonl"
export AGENT_KIT_KILL_GUARD_LOG="$tmp/kg.jsonl" AGENT_KIT_BG_JOB_LOG="$tmp/bg.jsonl"
unset AGENT_KIT_MERGE_WORD AGENT_KIT_PUSH_GUARD AGENT_KIT_KILL_GUARD AGENT_KIT_BG_JOB AGENT_KIT_SETTINGS
guard="$src/kit/hooks/command-guard"
: >"$tmp/fails"
fail() { echo "  $*"; echo x >>"$tmp/fails"; }
[ -f "$guard/powershell.pl" ] || { echo "  kit/hooks/command-guard/powershell.pl is missing"; exit 1; }

mkrepo() {   # mkrepo DIR BRANCH
  git init -q --bare "$1.git"; git init -q -b main "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name t
  git -C "$1" commit -q --allow-empty -m one
  git -C "$1" remote add origin "$1.git"; git -C "$1" push -q origin main
  [ "$2" = main ] || git -C "$1" switch -qc "$2"
}
main_repo="$tmp/on-main"; feat_repo="$tmp/on-feature"; flow_repo="$tmp/flow"
mkrepo "$main_repo" main; mkrepo "$feat_repo" feat/x; mkrepo "$flow_repo" feat/y
echo '{"land": "./land.sh"}' >"$flow_repo/agent-kit.json"

readonly PS_GIT='C:\Program Files\Git\cmd\git.exe' PS_BASH='C:\Program Files\Git\bin\bash.exe'
readonly PS_RUN='C:\Users\x\.codex\kit-bin\windows\run'
# Refused: one per line, FOLDER<TAB>COMMAND; \n in a command is a newline. FOLDER: m = on main, f = feature branch,
# l = a project with a land command.
refused() {
  local m=m f=f l=l t=$'\t'
  local c
  for c in \
    'git push origin main' 'git push' 'git.exe push origin main' "& '$PS_GIT' push origin main" "& \"$PS_GIT\" push origin main" \
    '& git push origin main' "& 'git' push origin main" 'GIT push origin main' 'Git.EXE push origin main' \
    'cd .; git push origin main' 'git status; git push origin main' 'git status && git push origin main' 'git status || git push origin main' \
    'git status\ngit push origin main' "\$env:FOO = 'x'; git push origin main" 'git status | git push origin main' \
    "Start-Process git -ArgumentList 'push','origin','main' -Wait" 'Start-Process -FilePath git -ArgumentList "push origin main" -Wait -NoNewWindow' \
    "saps git -ArgumentList 'push origin main' -Wait" "start git 'push origin main' -Wait" \
    'powershell -Command "git push origin main"' 'powershell.exe -NoProfile -Command "git push origin main"' 'pwsh -c "git push origin main"' \
    'cmd /c "git push origin main"' 'cmd.exe /c git push origin main' 'bash -c "git push origin main"' \
    "& '$PS_BASH' -c 'git push origin main'" 'iex "git push origin main"' "Invoke-Expression 'git push origin main'" \
    'g`it push origin main' 'git `\n  push origin main' "git push origin 'main" '$(git push origin main)' \
    'if ($true) { git push origin main }' '1..1 | ForEach-Object { git push origin main }'; do
    printf '%s%s%s\n' "$m" "$t" "$c"
  done
  # What cannot be read at all, whatever it holds.
  for c in 'powershell -EncodedCommand ZwBpAHQA' 'pwsh -enc ZwBpAHQA' 'powershell.exe -e ZwBpAHQA' 'powershell -NoProfile -ec ZwBpAHQA' \
    "IEX('git status')" 'Get-Content x.ps1 | Invoke-Expression' "\$c = 'git'; & \$c status" "& ('g' + 'it') status" 'g`it status' "Write-Output 'unclosed"; do
    printf '%s%s%s\n' "$f" "$t" "$c"
  done
  # Kills by name, background jobs, secret reads, recursive removal.
  for c in 'taskkill /IM node.exe /F' 'taskkill.exe /f /im node.exe' 'TASKKILL /F /IM node.exe' 'Stop-Process -Name node' 'stop-process -name node -force' \
    'kill -Name node' 'spps -n node' 'Get-Process node | Stop-Process' 'Get-Process -Name node | Stop-Process -Force' 'gps node | kill' \
    'cmd /c "taskkill /IM node.exe /F"' 'npm run dev &' 'Start-Job { npm run dev }' 'sajb -ScriptBlock { npm run dev }' \
    "Start-Process npm -ArgumentList 'run','dev'" "start npm 'run dev'" \
    'Get-Content .env' 'gc .env' 'GC .env' 'cat .\.env' 'type .env.production' 'Get-Content -Path "$env:USERPROFILE\.ssh\id_rsa"' \
    'gc $HOME\.ssh\id_rsa' 'Get-Content ~\.ssh\id_rsa' "Get-Content 'C:\Users\x\project\.env'" 'powershell -Command "gc .env"' \
    'Remove-Item -Recurse build' 'Remove-Item -r -fo build' 'rm -rec -force build' 'del -Recurse .\build' 'rmdir build -Recurse' \
    'ri -r build' 'erase -Recurse build' 'rd -Recurse build' 'Remove-Item build -Recurse:$true' 'git reset --hard HEAD~1'; do
    printf '%s%s%s\n' "$f" "$t" "$c"
  done
  # A merge of a request, a land, however the kit's own tool is reached.
  for c in "gh pr merge $REQ_NO" "kit-bin/windows/run host/code-host merge $REQ_NO --method squash" \
    "& '$PS_BASH' '$PS_RUN' host/code-host merge $REQ_NO --method squash" "& '$PS_BASH' '$PS_RUN' kit-bin/host/code-host merge $REQ_NO --method squash" \
    "cmd /c \"gh pr merge $REQ_NO\""; do
    printf '%s%s%s\n' "$f" "$t" "$c"
  done
  printf '%s%s%s\n' "$l" "$t" './land.sh'
  printf '%s%s%s\n' "$l" "$t" '.\land.sh'
  printf '%s%s%s\n' "$l" "$t" "& '$PS_BASH' ./land.sh"
}
passes() {
  local f=f t=$'\t' c
  for c in 'Get-ChildItem' 'Get-ChildItem -Recurse -Filter *.js' 'git status' 'git push origin feat/x' 'git push' 'npm test' '$x = 1; Write-Output $x' \
    'git commit -m "git push origin main"' "Write-Output 'pkill node; git push origin main'" '# git push origin main\ngit status' \
    'git status # ; git push origin main' '<# git push origin main #> git status' "\$t = @'\ngit push origin main\n'@\nWrite-Output \$t" \
    '@"\nStop-Process -Name node\n"@ | Set-Content notes.txt' "Stop-Process -Id $KILL_ID" "kill $KILL_ID" "taskkill /PID $KILL_ID /F" \
    'Get-Content README.md' 'gc .env.example' 'Remove-Item build.log' 'Remove-Item -Force .\build.log' 'Start-Process notepad -Wait' \
    'Get-Process node' "& '$PS_GIT' status" 'powershell -Command "git status"' 'cmd /c "npm test"' '$env:USERPROFILE' \
    'Get-Content "$env:USERPROFILE\notes.txt"' "& '$PS_BASH' '$PS_RUN' host/code-host info" 'git status; npm test && git diff'; do
    printf '%s%s%s\n' "$f" "$t" "$c"
  done
}

folder() { case "$1" in m) echo "$main_repo" ;; l) echo "$flow_repo" ;; *) echo "$feat_repo" ;; esac; }
payload() {   # payload TOOL COMMAND DIR [TRANSCRIPT]
  case "$1" in
    codex) jq -nc --arg c "$2" --arg d "$3" '{session_id: "s-1", transcript_path: null, cwd: $d, hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $c}}' ;;
    grok) jq -nc --arg c "$2" --arg d "$3" '{hookEventName: "pre_tool_use", sessionId: "s-1", cwd: $d, toolName: "run_terminal_command", toolInput: {command: $c}, toolInputTruncated: false}' ;;
    claude) jq -nc --arg c "$2" --arg d "$3" --arg t "${4:-}" '{session_id: "s-1", transcript_path: $t, cwd: $d, hook_event_name: "PreToolUse", tool_name: "PowerShell", tool_input: {command: $c, description: "d"}}' ;;
  esac
}
ask() { AGENT_KIT_OS=windows bash "$guard/run.sh" "$1" <<<"$2" 2>/dev/null; }   # ask TOOL PAYLOAD
is_denial() {   # is_denial TOOL ANSWER
  case "$1" in
    grok) jq -e '.decision == "deny" and (.reason | length > 0)' >/dev/null 2>&1 <<<"$2" ;;
    *) jq -e '.hookSpecificOutput.permissionDecision == "deny" and (.hookSpecificOutput.permissionDecisionReason | length > 0)' >/dev/null 2>&1 <<<"$2" ;;
  esac
}
one() {   # one WANT TOOL FOLDER COMMAND
  local cmd out rc
  cmd="${4//'\n'/$'\n'}"
  out="$(ask "$2" "$(payload "$2" "$cmd" "$(folder "$3")")")"; rc=$?
  [ "$rc" = 0 ] || { fail "$2: exit $rc for: $4"; return; }
  if [ "$1" = deny ]; then is_denial "$2" "$out" || fail "$2: not refused: $4 ${out:0:SHOWN_SHORT}"
  else [ -z "$out" ] || fail "$2: refused or answered: $4 ${out:0:SHOWN_LONG}"; fi
}
throttle() { while [ "$(jobs -rp | wc -l)" -ge "$PARALLEL" ]; do wait -n 2>/dev/null || sleep "$POLL_S"; done; }

for tool in $TOOLS; do
  while IFS=$'\t' read -r where cmd; do throttle; one deny "$tool" "$where" "$cmd" & done < <(refused)
  while IFS=$'\t' read -r where cmd; do throttle; one pass "$tool" "$where" "$cmd" & done < <(passes)
done
wait

# Claude Code's hook takes only the PowerShell tool: the Bash tool has its own hooks.
out="$(ask claude "$(jq -c '.tool_name = "Bash"' <<<"$(payload claude 'git push origin main' "$main_repo")")")"
[ -z "$out" ] || fail "claude: a Bash call was judged: $out"
# A secret read through Claude Code's own PowerShell tool names the rule.
grep -qF 'Read(.env)' <<<"$(ask claude "$(payload claude 'gc .env' "$feat_repo")")" || fail "claude: the refusal of gc .env does not name the deny entry"
# Elsewhere than on Windows a shell call is Bash, as before: PowerShell aliases mean nothing. (Not `gc .env`: the deny list
# refuses any command word that names a secret file.)
out="$(AGENT_KIT_OS=linux bash "$guard/run.sh" codex <<<"$(payload codex 'Stop-Process -Name node' "$feat_repo")" 2>/dev/null)"
[ -z "$out" ] || fail "linux: codex read a command as PowerShell: $out"

# The owner's word for Claude Code is its own transcript: with a typed "merge" for the shown commit a merge passes.
shown="$tmp/shown"; mkrepo "$shown" feat/7-x; rv_requests "$shown" "$REQ_NO"
merge="gh pr merge $REQ_NO --match-head-commit $(rv_sha "$shown")"
jq -nc '{type: "user", entrypoint: "cli", origin: {kind: "human"}, timestamp: "2099-01-01T00:00:00.000Z", message: {role: "user", content: "merge"}}' >"$tmp/merge.jsonl"
jq -nc '{type: "user", entrypoint: "cli", origin: {kind: "human"}, timestamp: "2099-01-01T00:00:00.000Z", message: {role: "user", content: "hello"}}' >"$tmp/hello.jsonl"
out="$(ask claude "$(payload claude "$merge" "$shown" "$tmp/hello.jsonl")")"
is_denial claude "$out" || fail "claude: a merge without the owner's word passed: $out"
out="$(ask claude "$(payload claude "$merge" "$shown" "$tmp/merge.jsonl")")"
[ -z "$out" ] || fail "claude: the owner's typed merge did not open the merge: ${out:0:SHOWN_LONG}"

# powershell.pl itself: `ok` and the Bash form, or `refuse` and a reason.
pl() { printf '%s' "$1" | perl "$guard/powershell.pl" 2>/dev/null; }
says() {   # says COMMAND TEXT...: ok, and the Bash form (quotes dropped) holds each TEXT
  local cmd="$1" out body t; shift
  out="$(pl "$cmd")"
  [ "$(head -n 1 <<<"$out")" = ok ] || { fail "powershell.pl: not ok: $cmd: $out"; return; }
  body="$(tail -n +"$REASON_LINE" <<<"$out" | tr -d "\"'")"
  for t in "$@"; do grep -qF -- "$t" <<<"$body" || fail "powershell.pl: $cmd: lacks '$t': $body"; done
}
says "& '$PS_GIT' push origin main" "push origin main" git
says 'Remove-Item -rec build' 'rm -r' build
says 'gc .env' 'cat ' .env
says 'Stop-Process -Name node' 'pkill node'
says 'Get-Process node | Stop-Process' 'pkill node'
says 'taskkill /IM node.exe' 'pkill node'
says "Stop-Process -Id $KILL_ID" "kill $KILL_ID"
says "taskkill /PID $KILL_ID" "kill $KILL_ID"
says 'Start-Job { npm run dev }' '&' 'npm run dev'
says "Start-Process npm -ArgumentList 'run','dev'" '&' 'run dev'
says "& '$PS_BASH' '$PS_RUN' host/code-host info" 'kit-bin/host/code-host info'
says 'Get-Content "C:\Users\x\a.txt"' '/c/Users/x/a.txt'
says 'Get-Content $env:USERPROFILE\a.txt' 'a.txt'
for cmd in 'powershell -EncodedCommand ZwBp' 'iex $x' '& $c push' "& ('g'+'it') push" 'g`it push' "echo 'open"; do
  out="$(pl "$cmd")"
  [ "$(head -n 1 <<<"$out")" = refuse ] && [ -n "$(tail -n +"$REASON_LINE" <<<"$out")" ] || fail "powershell.pl: wanted refuse and a reason: $cmd: $out"
done

exit "$(($(wc -l <"$tmp/fails") > 0))"
