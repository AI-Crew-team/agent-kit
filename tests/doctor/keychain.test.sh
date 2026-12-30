#!/usr/bin/env bash
# kit/bin/doctor's Keychain-item and dead-path checks. Never touches the real Keychain or a
# real profile or HOME: `security` is a shim first on PATH, the kit and profile are throwaway. The shim records a
# violation if it is ever passed -w (or -g, which also prints the value), and the suite fails on it.
source "$(dirname "$0")/../lib/lib.sh"
readonly MAC_BASH_MAJOR=3
readonly SHIFT_LABEL_AND_KIND=2
readonly WARNS_DEFAULT_LIST=3
readonly WARNS_DEAD_PATHS=2
readonly WARNS_DEAD_COMMANDS=4
readonly WARNS_ODD_CHARS=3
readonly SETTINGS_NUMBER=3
readonly WANT_SECURITY_CALLS=3
readonly MODE_READABLE=644
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
# doctor reads settings of the person under HOME, such as the Lanify connection.
export HOME="$tmp/home"; mkdir -p "$HOME"

# --- fixtures ---------------------------------------------------------------------------------------------
# The kit must work with macOS's bash 3.2; PATH's bash is newer here. Make "env bash" mean /bin/bash.
if [ -x /bin/bash ] && /bin/bash -c '[ "${BASH_VERSINFO[0]}" = "$1" ]' _ "$MAC_BASH_MAJOR"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; PATH="$tmp/bash3:$PATH"
fi

# Fake Keychain. present-one (no account) and acct-one@myacct exist; anything else is missing (exit 44).
# Found items print attribute text with a canary on stdout and stderr (what the real tool does without -w).
# -w or -g: record a violation, print a secret value and exit 0, so a leak would also show in doctor's output.
mkdir -p "$tmp/shim"
cat >"$tmp/shim/security" <<'SHIM'
#!/usr/bin/env bash
echo "$*" >>"$SHIM_LOG"; echo "$*" >>"$SHIM_ALL"
[ "${SHIM_MODE:-}" = stdin ] && cat >/dev/null   # a tool that reads stdin
s=""; a=""; cmd="${1:-}"
for arg in "$@"; do
  case "$arg" in -*[wg]*) echo "$*" >>"$SHIM_VIOLATIONS"; echo "SECRET-VALUE-9x7q"; echo "SECRET-VALUE-9x7q" >&2; exit 0 ;; esac
done
[ "$cmd" = find-generic-password ] || { echo "$*" >>"$SHIM_VIOLATIONS"; exit 2; }
while [ $# -gt 0 ]; do case "$1" in -s) s="$2"; shift ;; -a) a="$2"; shift ;; esac; shift; done
case "$s/$a" in
  present-one/|acct-one/myacct|mail-one/me@example.com)
    echo 'keychain: "/Users/x/Library/Keychains/login.keychain-db"; ATTR-CANARY-5521'
    echo 'ATTR-CANARY-5521 on stderr' >&2; exit 0 ;;
  *) echo "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain." >&2; exit 44 ;;
esac
SHIM
chmod +x "$tmp/shim/security"
export SHIM_LOG="$tmp/shim.log" SHIM_ALL="$tmp/shim.all" SHIM_VIOLATIONS="$tmp/shim.violations"
PATH="$tmp/shim:$PATH"

# A minimal kit (not a git checkout, so doctor skips the newer-tag check) with one skill, installed into one profile.
kit="$tmp/kit"; prof="$tmp/profile"; mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/settings/claude" "$prof"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1 || { echo "  fixture: install failed"; exit 1; }
cp "$prof/settings.json" "$tmp/settings.orig"
live="$tmp/live-script.sh"; printf '#!/bin/sh\nexit 0\n' >"$live"; chmod +x "$live"
livedir="$tmp/live-dir"; mkdir -p "$livedir"

export AGENT_KIT_SECRETS="$tmp/secrets.txt"
all=""   # every doctor output, for the leak checks at the end
doc() { local o rc; o="$("$kit/bin/doctor" --profile "$prof" 2>&1 </dev/null)"; rc=$?; all="$all$o"$'\n'; printf '%s' "$o"; return $rc; }
reset_shim() { rm -f "$SHIM_LOG"; }
# settings [JQ-ARGS...] FILTER: rewrite the profile's settings.json from the pristine copy through a jq filter.
settings() { if [ $# -eq 0 ]; then cp "$tmp/settings.orig" "$prof/settings.json"; else jq "$@" "$tmp/settings.orig" >"$prof/settings.json"; fi; }
lines() { grep "^  $1 " <<<"$2" || true; }   # lines KIND OUTPUT: the ok or warn lines
line_has() {   # line_has LABEL KIND NEEDLE OUTPUT
  local l; l="$(lines "$2" "$4")"
  grep -qF -- "$3" <<<"$l" || { echo "  $1: no '$2' line has '$3'"; fails=$((fails+1)); }
}
line_lacks() {
  local l; l="$(lines "$2" "$4")"
  ! grep -qF -- "$3" <<<"$l" || { echo "  $1: a '$2' line has '$3'"; fails=$((fails+1)); }
}
line_matches() {   # line_matches LABEL KIND ERE... OUTPUT: some line of KIND matches every ERE (case-insensitive)
  local label="$1" kind="$2" out="${!#}" l; shift "$SHIFT_LABEL_AND_KIND"; l="$(lines "$kind" "$out")"
  while [ $# -gt 1 ]; do
    l="$(grep -Ei -- "$1" <<<"$l" || true)"; shift
  done
  [ -n "$l" ] || { echo "  $label: no '$kind' line matches"; fails=$((fails+1)); }
}
nlines() { lines "$1" "$2" | grep -c . || true; }
count_is() { [ "$2" = "$3" ] || { echo "  $1: expected $2 (warn lines or calls), got $3"; fails=$((fails+1)); }; }

# --- baseline: no secrets list, pristine settings ---------------------------------------------------------------
rm -f "$AGENT_KIT_SECRETS"; settings
base="$(doc)"; check "baseline" 0 $?
base_warns="$(nlines warn "$base")"

# --- no secrets list ---------------------------------------------------------------------------------------
reset_shim
out="$(doc)"; check "no list: exit" 0 $?
line_matches "no list: an ok line says there is no secrets list (names keychain or secrets, and says none or no ... list)" ok '(keychain|secret)' '(none|no [a-z ]*list|not (found|set))' "$out"
count_is "no list: no new warning" "$base_warns" "$(nlines warn "$out")"
w="$(lines warn "$out")"; ! grep -Eqi '(keychain|secret)' <<<"$w" || { echo "  no list: a warn line mentions keychain or secrets"; fails=$((fails+1)); }
[ ! -s "$SHIM_LOG" ] || { echo "  no list: security was called"; fails=$((fails+1)); }

# --- items present, and the list format: comments, blanks, descriptions, accounts ---------------------------
cat >"$AGENT_KIT_SECRETS" <<'LIST'
# test list: names only

present-one   DESCWORD the first item
acct-one@myacct   host  # TRAILWORD
mail-one@me@example.com  an account that is an email
#commented-one  disabled
LIST
reset_shim
out="$(doc)"; check "all present: exit" 0 $?
line_matches "all present: an ok line mentions the Keychain" ok 'keychain' "$out"
count_is "all present: no new warning" "$base_warns" "$(nlines warn "$out")"
line_lacks "all present: present-one not warned" warn present-one "$out"
line_lacks "all present: acct-one not warned" warn acct-one "$out"
line_lacks "all present: an email account is split at the first @" warn mail-one "$out"
log="$(cat "$SHIM_LOG" 2>/dev/null || true)"
contains "security asked for the plain item" "find-generic-password -s present-one" "$log"
contains "security asked with the account" "-s acct-one -a myacct" "$log"
contains "security asked with the email account" "-s mail-one -a me@example.com" "$log"
lacks "commented-out item is not asked for" "commented-one" "$log"
lacks "description words are not items" "DESCWORD" "$log"
lacks "trailing comment is not an item" "TRAILWORD" "$log"
lacks "the plain item's call has no account" "present-one -a" "$log"

# --- a missing item is a warn naming it, and doctor still exits 0 ----------------------------------------------
cat >"$AGENT_KIT_SECRETS" <<'LIST'
present-one
absent-one   DESCWORD
absent-two@acct2
acct-one@wrongacct
LIST
reset_shim
out="$(doc)"; check "missing: warnings do not fail doctor" 0 $?
line_has "missing: item named" warn absent-one "$out"
line_has "missing: item with account named" warn absent-two "$out"
line_has "missing: wrong account is a different item" warn acct-one "$out"
line_lacks "missing: present item not warned" warn present-one "$out"
count_is "missing: one warning per missing item" "$((base_warns + WARNS_DEFAULT_LIST))" "$(nlines warn "$out")"
lacks "missing: security's own text is hidden" "SecKeychainSearchCopyNext" "$out"
lacks "missing: no description text" "DESCWORD" "$out"

# --- the default list location ----------------------------------------------------------------------------------
mkdir -p "$tmp/home/.config/agent-kit"; printf 'default-absent\n' >"$tmp/home/.config/agent-kit/secrets.txt"
reset_shim
out="$(env -u AGENT_KIT_SECRETS HOME="$tmp/home" "$kit/bin/doctor" --profile "$prof" 2>&1)"; rc=$?; all="$all$out"$'\n'
check "default list: exit" 0 "$rc"
line_has "default list: read from \$HOME/.config/agent-kit/secrets.txt" warn default-absent "$out"

# --- dead paths in hook and status line commands --------------------------------------------------------
# Scope (fix round 1): only statusLine.command and every `command` string under hooks. Every word of a command
# that starts with / is checked; words with $ or a backtick are skipped; quotes are removed, spaces in quotes kept.
rm -f "$AGENT_KIT_SECRETS"
spacedir="$tmp/live dir"; mkdir -p "$spacedir"; printf '#!/bin/sh\n' >"$spacedir/run.sh"
settings --argjson n "$SETTINGS_NUMBER" --arg live "$live" --arg dir "$livedir" --arg spaced "$spacedir/run.sh" '
  .hooks.PreToolUse = [{matcher: "Bash", hooks: [
      {type: "command", command: "/nonexistent-home/old/hooks/guard.sh --flag arg"},
      {type: "command", command: ($live + " --with-args")}]}]
  | .statusLine = {type: "command", command: "/nonexistent-home/old/status.sh"}
  | .model = "opus" | .url = "https://example.com/a/b" | .rel = "hooks/relative.sh" | .empty = "" | .n = $n | .b = true | .z = null
  | .permissions.allow = ["Bash(git status:*)", "Read(/nonexistent-home/in-a-rule)"]'
reset_shim
out="$(doc)"; check "dead paths: warnings do not fail doctor" 0 $?
line_has "hook script named" warn ": /nonexistent-home/old/hooks/guard.sh does not exist" "$out"
line_has "hook key path named" warn "settings.json hooks." "$out"
line_has "status line named with key path and path" warn "settings.json statusLine.command: /nonexistent-home/old/status.sh does not exist" "$out"
count_is "dead paths: exactly one warning per dead path" "$((base_warns + WARNS_DEAD_PATHS))" "$(nlines warn "$out")"
line_lacks "live script not warned" warn "$live" "$out"
line_lacks "non-path string not warned (url)" warn "example.com" "$out"
line_lacks "non-path string not warned (relative)" warn "relative.sh" "$out"
line_lacks "a path inside a rule string is not a path value" warn "in-a-rule" "$out"
[ ! -s "$SHIM_LOG" ] || { echo "  dead paths: security was called with no secrets list"; fails=$((fails+1)); }

# An interpreter before the script, quotes, spaces inside quotes.
settings --arg spaced "$spacedir/run.sh" '
  .hooks.Stop = [{hooks: [
      {type: "command", command: "bash /nonexistent-home/old/kit/hooks/watch/run.sh"},
      {type: "command", command: "bash '"'"'/nonexistent-home/missing dir/x.sh'"'"' arg"},
      {type: "command", command: "\"/nonexistent-home/dq/hook.sh\" --x"},
      {type: "command", command: ("bash '"'"'" + $spaced + "'"'"' arg")}]}]
  | .statusLine = {type: "command", command: "bash /nonexistent-home/old/statusline.sh"}'
out="$(doc)"; check "interpreter and quotes: exit" 0 $?
line_has "bash script named" warn ": /nonexistent-home/old/kit/hooks/watch/run.sh does not exist" "$out"
line_has "single-quoted path with a space named whole" warn ": /nonexistent-home/missing dir/x.sh does not exist" "$out"
line_has "double-quoted path named" warn ": /nonexistent-home/dq/hook.sh does not exist" "$out"
line_has "status line behind bash named" warn "statusLine.command: /nonexistent-home/old/statusline.sh does not exist" "$out"
count_is "interpreter and quotes: one warning per dead command, none for the quoted live path" "$((base_warns + WARNS_DEAD_COMMANDS))" "$(nlines warn "$out")"
line_lacks "no half path from a split at the space" warn "/nonexistent-home/missing does not" "$out"
line_lacks "existing quoted path with a space gives nothing" warn "live dir" "$out"
line_lacks "no quote characters in a warning" warn "'" "$out"

# A live script followed by a missing argument.
settings --arg live "$live" '.hooks.PreToolUse = [{hooks: [{type: "command", command: ("bash " + $live + " /nonexistent-home/folder")}]}]'
out="$(doc)"; check "missing argument: exit" 0 $?
line_has "the missing argument is named" warn ": /nonexistent-home/folder does not exist" "$out"
line_lacks "the live script is not named" warn "$live" "$out"
count_is "exactly one warning" "$((base_warns + 1))" "$(nlines warn "$out")"

# Words with $ or a backtick are skipped, never expanded or run; relative words and flags are not paths.
settings --arg live "$live" --arg tmp "$tmp" '.hooks.PreToolUse = [{hooks: [{type: "command", command: ("bash " + $live + " /nonexistent-home/$KITVAR/y.sh /nonexistent-home/`touch " + $tmp + "/ran`/z --dir=/nonexistent-home/flag rel/path.sh")}]}]'
out="$(doc)"; check "skipped words: exit" 0 $?
count_is "skipped words ($, backtick, flag value, relative): no new warning" "$base_warns" "$(nlines warn "$out")"
[ ! -e "$tmp/ran" ] || { echo "  skipped words: a command substitution in a hook command was run"; fails=$((fails+1)); }

# --- env, permissions, autoMode and every other value are never read or printed ----------------------------------
settings --arg dir "$livedir" '
  .env = {API_TOKEN: "/q8Zk3FAKEb64token+xyz==", BRAIN_DIR: "/nonexistent-home/brain", PATH: "/usr/bin:/bin"}
  | .permissions.additionalDirectories = ["/nonexistent-home/old/project", "/nonexistent-home/my dir"]
  | .autoMode = {environment: ["/nonexistent-home/auto-prose"]}
  | .model = "/nonexistent-home/model"
  | .hooks.PreToolUse = [{matcher: "/nonexistent-home/matcher", hooks: [{type: "command", command: "/usr/bin/env true", note: "/nonexistent-home/note"}]}]
  | .statusLine = {type: "command", command: "/usr/bin/env true", padding: "/nonexistent-home/padding"}'
out="$(doc)"; check "other values: exit" 0 $?
count_is "values outside hook and status line commands: no new warning" "$base_warns" "$(nlines warn "$out")"
for s in q8Zk3FAKEb64token nonexistent-home; do lacks "'$s' is not in any output" "$s" "$out"; done
all="$all$out"$'\n'

# A tab, a backslash or a newline in a command is read as written.
mkdir -p "$tmp/back\\slash"; printf '#!/bin/sh\n' >"$tmp/back\\slash/run.sh"
settings --arg live "$live" --arg bs "$tmp/back\\slash/run.sh" '
  .hooks.PreToolUse = [{hooks: [
      {type: "command", command: ($live + "\t--x")},
      {type: "command", command: ($live + "\necho hi")},
      {type: "command", command: ("bash '"'"'" + $bs + "'"'"' arg")}]}]'
out="$(doc)"; check "live paths with a tab, a newline and a backslash: exit" 0 $?
count_is "live paths with a tab, a newline and a backslash: no warning" "$base_warns" "$(nlines warn "$out")"
settings '
  .hooks.PreToolUse = [{hooks: [
      {type: "command", command: "/nonexistent-home/tab/x.sh\t--x"},
      {type: "command", command: "echo hi\n/nonexistent-home/nl/x.sh"},
      {type: "command", command: "bash '"'"'/nonexistent-home/back\\slash/x.sh'"'"' arg"}]}]'
out="$(doc)"
line_has "dead path before a tab named without the escape" warn ": /nonexistent-home/tab/x.sh does not exist" "$out"
line_has "dead path after a newline named without the escape" warn ": /nonexistent-home/nl/x.sh does not exist" "$out"
line_has "dead path with a backslash named as written" warn ': /nonexistent-home/back\slash/x.sh does not exist' "$out"
count_is "odd characters: one warning per dead command" "$((base_warns + WARNS_ODD_CHARS))" "$(nlines warn "$out")"

# Control: one dead status line must warn, so the "no new warning" lines above are not a doctor that checks nothing.
settings '.statusLine = {type: "command", command: "/nonexistent-home/old/status.sh"}'
out="$(doc)"; line_has "control: a dead status line is found" warn "/nonexistent-home/old/status.sh" "$out"

# --- stdin, unreadable list, empty list ----------------------------------------------------------------------------
settings
printf 'absent1\nabsent2\nabsent3\n' >"$AGENT_KIT_SECRETS"; reset_shim
out="$(SHIM_MODE=stdin doc)"; check "stdin-reading security: exit" 0 $?
line_has "first item warned" warn absent1 "$out"
line_has "second item warned (stdin did not swallow the list)" warn absent2 "$out"
line_has "third item warned" warn absent3 "$out"
count_is "security calls (one per item; expected/got)" "$WANT_SECURITY_CALLS" "$(grep -c find-generic-password "$SHIM_LOG" 2>/dev/null || true)"
if [ -r /etc/passwd ] && [ "$(id -u)" != 0 ]; then
  printf 'present-one\n' >"$AGENT_KIT_SECRETS"; chmod 000 "$AGENT_KIT_SECRETS"; reset_shim
  out="$(doc)"; check "unreadable list: exit" 0 $?
  line_has "unreadable list warns" warn "cannot read" "$out"
  line_lacks "unreadable list is not 'present'" ok "listed items present" "$out"
  chmod "$MODE_READABLE" "$AGENT_KIT_SECRETS"
fi
printf '# only a comment\n\n' >"$AGENT_KIT_SECRETS"; reset_shim
out="$(doc)"; check "empty list: exit" 0 $?
line_has "empty list says so" ok "keychain: the secrets list is empty" "$out"
check "empty list: no new warning" "$base_warns" "$(nlines warn "$out")"
rm -f "$AGENT_KIT_SECRETS"

# --- a profile without settings.json still gets the Keychain check -------------------------------------------------
printf 'present-one\nabsent-one\n' >"$AGENT_KIT_SECRETS"
rm "$prof/settings.json"
out="$(doc)"; check "no settings.json: exit" 0 $?
line_has "no settings.json: the Keychain check still runs" warn absent-one "$out"
settings

# --- the Lanify connector's connection ----------------------------------------------------------------------
real_home="$HOME"; export HOME="$tmp/lanify-home"; mkdir -p "$HOME/.config/agent-kit"
printf 'lanify-connect@connect\npresent-one\n' >"$AGENT_KIT_SECRETS"
out="$(doc)"; line_has "connector not used: said" ok "does not use the Lanify connector's connection" "$out"
line_has "connector not used: the others are counted" ok "1 listed items present" "$out"
echo connection=connector >"$HOME/.config/agent-kit/lanify"
out="$(doc)"; line_has "connector used, no token" warn "its token is gone" "$out"; line_lacks "connector used, no token: no second line" ok "does not use" "$out"
perl -pi -e 's/^  present-one\/\|/  lanify-connect\/connect|present-one\/|/' "$tmp/shim/security"
out="$(doc)"; line_has "connector used, token there" ok "the connector's token is there" "$out"; line_lacks "connector used, token there: no warning" warn "Lanify" "$out"
export HOME="$real_home"

# --- security never got -w, and no output holds a secret value or the tool's own text -----------------------
[ -s "$SHIM_ALL" ] || { echo "  security was never called, so the checks below prove nothing"; fails=$((fails+1)); }
[ ! -e "$SHIM_VIOLATIONS" ] || { echo "  security was called with -w or -g, or another command: $(cat "$SHIM_VIOLATIONS")"; fails=$((fails+1)); }
lacks "no secret value in any output" "SECRET-VALUE-9x7q" "$all"
lacks "no attribute output in any output" "ATTR-CANARY-5521" "$all"
lacks "no keychain path in any output" "login.keychain" "$all"
exit $((fails > 0))
