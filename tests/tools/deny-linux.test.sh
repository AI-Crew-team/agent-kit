#!/usr/bin/env bash
# The Linux counterparts of the Keychain and pbcopy refusals in kit/settings/claude/deny.json: saved passwords (libsecret,
# pass, their files) and the clipboard tools. Checks the entries, their Codex and Antigravity renderings and the command-guard hook.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
deny="$src/kit/settings/claude/deny.json"
export HOME="$tmp/user"; mkdir -p "$HOME"

# entry-in-deny.json | Codex pattern | Antigravity rule
readonly CASES='Bash(secret-tool lookup*)|["secret-tool", "lookup"]|command(secret-tool lookup)
Bash(secret-tool search*)|["secret-tool", "search"]|command(secret-tool search)
Bash(/usr/bin/secret-tool lookup*)|["/usr/bin/secret-tool", "lookup"]|command(/usr/bin/secret-tool lookup)
Bash(pass show*)|["pass", "show"]|command(pass show)
Bash(pass -c*)|["pass", "-c"]|command(pass -c)
Bash(pass --clip*)|["pass", "--clip"]|command(pass --clip)
Bash(pass otp*)|["pass", "otp"]|command(pass otp)
Bash(pass grep*)|["pass", "grep"]|command(pass grep)
Bash(pass ls *)|["pass", "ls"]|command(pass ls)
Bash(pass list *)|["pass", "list"]|command(pass list)
Bash(pass generate*)|["pass", "generate"]|command(pass generate)
Bash(pass edit*)|["pass", "edit"]|command(pass edit)
Bash(pass git*)|["pass", "git"]|command(pass git)
Bash(pass -q*)|["pass", "-q"]|command(pass -q)
Bash(pass --qrcode*)|["pass", "--qrcode"]|command(pass --qrcode)
Bash(/usr/bin/pass ls *)|["/usr/bin/pass", "ls"]|command(/usr/bin/pass ls)
Bash(/usr/bin/pass list *)|["/usr/bin/pass", "list"]|command(/usr/bin/pass list)
Bash(/usr/bin/pass generate*)|["/usr/bin/pass", "generate"]|command(/usr/bin/pass generate)
Bash(/usr/bin/pass edit*)|["/usr/bin/pass", "edit"]|command(/usr/bin/pass edit)
Bash(/usr/bin/pass git*)|["/usr/bin/pass", "git"]|command(/usr/bin/pass git)
Bash(/usr/bin/pass -q*)|["/usr/bin/pass", "-q"]|command(/usr/bin/pass -q)
Bash(/usr/bin/pass --qrcode*)|["/usr/bin/pass", "--qrcode"]|command(/usr/bin/pass --qrcode)
Bash(/usr/bin/pass show*)|["/usr/bin/pass", "show"]|command(/usr/bin/pass show)
Bash(wl-copy*)|["wl-copy"]|command(wl-copy)
Bash(wl-paste*)|["wl-paste"]|command(wl-paste)
Bash(xclip*)|["xclip"]|command(xclip)
Bash(xsel*)|["xsel"]|command(xsel)
Bash(/usr/bin/wl-copy*)|["/usr/bin/wl-copy"]|command(/usr/bin/wl-copy)
Bash(/usr/bin/wl-paste*)|["/usr/bin/wl-paste"]|command(/usr/bin/wl-paste)
Bash(/usr/bin/xclip*)|["/usr/bin/xclip"]|command(/usr/bin/xclip)
Bash(/usr/bin/xsel*)|["/usr/bin/xsel"]|command(/usr/bin/xsel)
Read(~/.password-store/**)||read_file(HOME/.password-store)
Read(~/.local/share/keyrings/**)||read_file(HOME/.local/share/keyrings)'

codex="$(source "$src/kit/bin/lib.sh" && render_codex_rules "$deny")"
agy="$(source "$src/kit/bin/lib.sh" && render_antigravity_deny "$deny")"
unmapped="$(source "$src/kit/bin/lib.sh" && antigravity_unmapped "$deny")"
while IFS='|' read -r entry pattern rule; do
  jq -e --arg e "$entry" '.permissions.deny | index($e) != null' "$deny" >/dev/null || { echo "  deny.json lacks $entry"; fails=$((fails+1)); continue; }
  [ -z "$pattern" ] || contains "codex rule for $entry" "pattern = [${pattern#[}" "$codex"
  contains "antigravity rule for $entry" "\"${rule/HOME/$HOME}\"" "$agy"
  lacks "$entry is mapped for antigravity" "$entry" "$unmapped"
done <<<"$CASES"

# Clipboard and file entries have a command() or read_file() rule, like pbcopy and ~/.ssh, and need no hook.
# command-guard holds the saved-password entries with the hook too: through env, $( ), bash -c and a pipe.
guard="$src/kit/hooks/command-guard/run.sh"
verdict() {   # verdict COMMAND: deny or silent
  local out
  out="$(jq -nc --arg c "$1" --arg d "$tmp" '{toolCall: {id: "t", name: "run_command", args: {CommandLine: $c}}, cwd: $d, workspacePaths: [$d], hookEventName: "PreToolUse"}' | bash "$guard" antigravity)"
  case "$out" in *'"decision":"deny"'*) echo deny ;; '') echo silent ;; *) echo "other: $out" ;; esac
}
for c in 'secret-tool lookup service none' 'secret-tool search --all service none' '/usr/bin/secret-tool lookup service none' \
  'echo "$(secret-tool lookup service none)"' 'bash -c "secret-tool lookup service none"' 'env secret-tool lookup service none' \
  'X=$(secret-tool lookup service none account me)' 'true && secret-tool lookup service none | head -1' \
  'pass show work/none' 'pass -c work/none' 'pass --clip work/none' 'pass otp work/none' 'pass grep none' '/usr/bin/pass show none' \
  'echo "$(pass show none)"' 'bash -c "pass show none"' 'sudo -u me pass show none' \
  'pass ls work/none' 'pass list work/none' 'pass ls -c work/none' '/usr/bin/pass ls none' '/usr/bin/pass list none' \
  'pass generate work/none' 'pass generate -c work/none' 'pass generate --no-symbols work/none' 'pass edit work/none' 'EDITOR=cat pass edit none' \
  'pass git log -p' 'pass git show HEAD' 'pass git diff' 'pass -q work/none' 'pass --qrcode work/none' '/usr/bin/pass generate none'; do
  [ "$(verdict "$c")" = deny ] || { echo "  not denied: $c"; fails=$((fails+1)); }
done
for c in 'pass ls' 'pass list' 'pass find none' 'pass insert work/none' 'pass' 'pass init key' 'secret-tool --version' 'grep -w pass notes.txt' 'echo password' 'ls ~/.password-store'; do
  [ "$(verdict "$c")" = silent ] || { echo "  refused though harmless: $c"; fails=$((fails+1)); }
done

exit $((fails > 0))
