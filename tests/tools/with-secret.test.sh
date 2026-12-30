#!/usr/bin/env bash
# kit/bin/with-secret with a fake `security` first on PATH; never touches the real Keychain.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly EXIT_CMD=7
# What a started command prints. The output also names paths and messages, so no plain word can mean "it ran".
export RAN_MARK='<<the-command-was-started>>'
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
ws="$src/kit/bin/with-secret"
mkdir -p "$tmp/bin"
# Fake Keychain: alpha (no account) and beta@acct exist; anything else is missing (exit 44, like security).
cat >"$tmp/bin/security" <<'EOF'
#!/usr/bin/env bash
s=""; a=""
while [ $# -gt 0 ]; do case "$1" in -s) s="$2"; shift ;; -a) a="$2"; shift ;; esac; shift; done
case "$s/$a" in
  alpha/) echo "ALPHA-VALUE-123" ;;
  beta/acct) echo "BETA-VALUE-456" ;;
  delta/me@example.com) echo "DELTA-VALUE-789" ;;
  empty/) echo "" ;;
  *) echo "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain." >&2; exit 44 ;;
esac
EOF
chmod +x "$tmp/bin/security"
export PATH="$tmp/bin:$PATH"
export AGENT_KIT_SECRETS="$tmp/secrets.txt"
printf '# test list\n#gamma  disabled\nalpha  the alpha API\nbeta@acct   beta host  # trailing comment\ndelta@me@example.com  an account that is an email\nempty\nmissing\n' >"$AGENT_KIT_SECRETS"

run() { "$ws" "$@" 2>&1; }

out="$(run A=alpha -- sh -c 'test "$A" = ALPHA-VALUE-123 && echo got-it')"; check "passes a value" 0 $?; contains "passes a value (child saw it)" "got-it" "$out"
lacks "never prints the value" "ALPHA-VALUE-123" "$out"
out="$(run A=alpha B=beta@acct -- sh -c 'test "$A$B" = ALPHA-VALUE-123BETA-VALUE-456 && echo both')"; check "two items, one with account" 0 $?; contains "two items" "both" "$out"
out="$(run D=delta@me@example.com -- sh -c 'test "$D" = DELTA-VALUE-789 && echo got-delta')"; check "account that is an email address" 0 $?; contains "email account (child saw it)" "got-delta" "$out"
out="$(run A=alpha -- sh -c 'exit '"$EXIT_CMD")"; check "keeps the command's exit code" "$EXIT_CMD" $?

out="$(run A=gamma -- true)"; check "unlisted item" "$EXIT_USAGE" $?; contains "unlisted item (message)" "gamma is not in" "$out"
out="$(run A=beta -- true)"; check "listed only with account" "$EXIT_USAGE" $?
out="$(run A=alp -- true)"; check "prefix of a listed item" "$EXIT_USAGE" $?
out="$(run A=missing -- true)"; check "listed but not in Keychain" "$EXIT_USAGE" $?; contains "missing item (message)" "Keychain has no item missing" "$out"
lacks "missing item hides security's text" "SecKeychainSearchCopyNext" "$out"
out="$(run A=empty -- true)"; check "empty Keychain value" "$EXIT_USAGE" $?
out="$(run A=alpha true)"; check "no --" "$EXIT_USAGE" $?
out="$(run A=alpha --)"; check "no command" "$EXIT_USAGE" $?
out="$(run -- true)"; check "no pair" "$EXIT_USAGE" $?
out="$(run 1A=alpha -- true)"; check "bad variable name" "$EXIT_USAGE" $?
out="$(run Aalpha -- true)"; check "pair without =" "$EXIT_USAGE" $?
out="$(run 'A=the' -- true)"; check "second word of a line is not a name" "$EXIT_USAGE" $?
out="$(run A=comment -- true)"; check "comment text is not a name" "$EXIT_USAGE" $?
out="$(run "A=#gamma" -- true)"; check "commented-out item" "$EXIT_USAGE" $?; contains "commented-out item (message)" "#gamma is not in" "$out"
out="$(AGENT_KIT_SECRETS="$tmp/none.txt" "$ws" A=alpha -- true 2>&1)"; check "no list" "$EXIT_USAGE" $?; contains "no list (message)" "no secrets list" "$out"
# The command runs only when every item resolved.
out="$(run A=alpha B=gamma -- sh -c 'echo "$RAN_MARK"')"; check "one bad item stops all" "$EXIT_USAGE" $?; lacks "nothing ran" "$RAN_MARK" "$out"

# No `security` on this machine (not macOS) and no Linux store: say what is needed, not that the item is missing.
mkdir -p "$tmp/nosec"
out="$(PATH="$tmp/nosec" /bin/bash "$ws" A=alpha -- sh -c 'echo "$RAN_MARK"' 2>&1)"; check "no security command" "$EXIT_USAGE" $?
contains "no security command: says the Keychain is needed" "macOS Keychain" "$out"
contains "no store: names secret-tool" "secret-tool" "$out"
contains "no store: names pass" "pass" "$out"
contains "no store: names the package" "libsecret-tools" "$out"
contains "no store: the command to save an item" "secret-tool store --label=" "$out"
contains "no store: the pass way to save an item" "pass insert" "$out"
lacks "no security command: does not blame the item" "Keychain has no item" "$out"
lacks "no security command: the command did not run" "$RAN_MARK" "$out"

printf "pwonly\nlocked\nnope\nmissing@acct\ngitlab\n" >>"$AGENT_KIT_SECRETS"
# The pass store: with-secret reads an entry only when its .gpg file is there; gitlab is a folder, not an entry.
export PASSWORD_STORE_DIR="$tmp/store"
mkdir -p "$PASSWORD_STORE_DIR/beta" "$PASSWORD_STORE_DIR/gitlab"
touch "$PASSWORD_STORE_DIR/alpha.gpg" "$PASSWORD_STORE_DIR/pwonly.gpg" "$PASSWORD_STORE_DIR/locked.gpg" "$PASSWORD_STORE_DIR/beta/acct.gpg" "$PASSWORD_STORE_DIR/gitlab/token.gpg"
# --- Linux: no `security`, so secret-tool (libsecret), then pass. Fakes only; they log what they were asked. ---
readonly SH=/bin/sh FAKE_TIMEOUT_EXPIRED=124
lin="$tmp/lin"; log="$tmp/lin.log"
mklin() {   # mklin STORE...: a PATH folder with only the named fakes (secret-tool, pass, timeout)
  rm -rf "$lin"; mkdir -p "$lin"; : >"$log"
  for t in "$@"; do
    case "$t" in
      secret-tool) cat >"$lin/secret-tool" <<FAKE
#!/bin/sh
echo "secret-tool \$*" >>"$log"
case "\$*" in
  "lookup service alpha") printf 'ST-ALPHA' ;;
  "lookup service beta account acct") printf 'ST-BETA' ;;
  "lookup service delta account me@example.com") printf 'ST-DELTA' ;;
  "lookup service locked"*) echo "Cannot autolaunch D-Bus without X11 \$DISPLAY" >&2; exit 1 ;;
  *) exit 1 ;;
esac
FAKE
        ;;
      pass) cat >"$lin/pass" <<FAKE
#!/bin/sh
echo "pass \$*" >>"$log"
case "\$*" in
  "show alpha") printf 'PASS-ALPHA\nsecond line\n' ;;
  "show pwonly") printf 'PASS-PWONLY\n' ;;
  "show beta/acct") printf 'PASS-BETA\n' ;;
  "show locked") echo "gpg: decryption failed: No secret key" >&2; exit 2 ;;
  "show gitlab") printf 'gitlab\n\342\224\224\342\224\200\342\224\200 token\n' ;;
  "show home-only") printf 'PASS-HOME\n' ;;
  *) echo "Error: \$2 is not in the password store." >&2; exit 1 ;;
esac
FAKE
        ;;
      timeout) printf '#!/bin/sh\necho "timeout $1" >>"%s"\nif [ -n "${FAKE_TIMEOUT_EXPIRE:-}" ]; then exit %s; fi\nshift; exec "$@"\n' "$log" "$FAKE_TIMEOUT_EXPIRED" >"$lin/timeout" ;;
    esac
    chmod +x "$lin/$t"
  done
}
lrun() { PATH="$lin" /bin/bash "$ws" "$@" 2>&1; }
SAY_ST='test "$A" = ST-ALPHA && echo got-it'

mklin secret-tool pass
out="$(lrun A=alpha -- $SH -c "$SAY_ST")"; check "linux: secret-tool value" 0 $?; contains "linux: secret-tool value (child saw it)" "got-it" "$out"
lacks "linux: secret-tool first, pass not asked" "pass" "$(cat "$log")"
lacks "linux: value never printed" "ST-ALPHA" "$out"
out="$(lrun A=pwonly -- $SH -c 'test "$A" = PASS-PWONLY && echo got-pass')"; check "linux: falls through to pass" 0 $?; contains "linux: pass value (child saw it)" "got-pass" "$out"
contains "linux: both stores asked in order" "secret-tool lookup service pwonly
pass show pwonly" "$(cat "$log")"
out="$(lrun A=alpha B=pwonly -- $SH -c 'test "$A$B" = ST-ALPHAPASS-PWONLY && echo mixed')"; contains "linux: one item per store" "mixed" "$out"
mklin pass
out="$(lrun A=alpha -- $SH -c 'test "$A" = PASS-ALPHA && echo first-line')"; check "linux: pass only" 0 $?; contains "linux: pass gives the first line only" "first-line" "$out"
mklin secret-tool pass
out="$(lrun B=beta@acct -- $SH -c 'test "$B" = ST-BETA && echo acct')"; check "linux: secret-tool with an account" 0 $?; contains "linux: account (child saw it)" "acct" "$out"
contains "linux: account goes as a secret-tool attribute" "lookup service beta account acct" "$(cat "$log")"
out="$(lrun D=delta@me@example.com -- $SH -c 'test "$D" = ST-DELTA && echo mail')"; contains "linux: account that is an email address" "mail" "$out"
mklin pass
out="$(lrun B=beta@acct -- $SH -c 'test "$B" = PASS-BETA && echo pass-acct')"; check "linux: pass with an account" 0 $?; contains "linux: pass asked ITEM/ACCOUNT" "pass-acct" "$out"
mklin secret-tool pass
out="$(lrun A=locked -- $SH -c 'echo "$RAN_MARK"')"; check "linux: both stores cannot answer" "$EXIT_USAGE" $?
contains "linux: names the item" "locked" "$out"; contains "linux: names the stores asked" "secret-tool pass" "$out"
contains "linux: gives the save command" "secret-tool store --label=locked service locked" "$out"
lacks "linux: store errors are not echoed" "gpg:" "$out"; lacks "linux: stop before the command" "$RAN_MARK" "$out"
out="$(lrun B=missing@acct -- $SH -c 'echo "$RAN_MARK"')"; contains "linux: save command with an account" "secret-tool store --label=missing service missing account acct" "$out"
contains "linux: pass save command with an account" "pass insert missing/acct" "$out"
mklin secret-tool
out="$(lrun A=locked -- $SH -c 'echo "$RAN_MARK"')"; check "linux: one store, no item" "$EXIT_USAGE" $?; lacks "linux: only the store that is there is named" "secret-tool pass" "$out"
mklin secret-tool pass
out="$(lrun A=pwonly B=nope -- $SH -c 'echo "$RAN_MARK"')"; check "linux: one bad item stops all" "$EXIT_USAGE" $?; lacks "linux: nothing ran" "$RAN_MARK" "$out"
out="$(lrun A=comment -- $SH -c 'echo "$RAN_MARK"')"; contains "linux: the names list still applies" "is not in" "$out"
lacks "linux: no value in any argument" "ALPHA" "$(cat "$log")"
# `pass show` of a folder prints its tree and exits 0: the folder name must never become the value.
mklin pass
out="$(lrun A=gitlab -- $SH -c 'echo "$RAN_MARK with $A"')"; check "linux: a pass folder is not an item" "$EXIT_USAGE" $?
lacks "linux: a pass folder: the command did not run" "$RAN_MARK" "$out"; contains "linux: a pass folder counts as missing" "no item gitlab" "$out"
lacks "linux: a pass folder: pass is not asked" "show gitlab" "$(cat "$log")"
# Without PASSWORD_STORE_DIR the store is ~/.password-store.
printf 'home-only\n' >>"$AGENT_KIT_SECRETS"; mkdir -p "$tmp/home/.password-store"; touch "$tmp/home/.password-store/home-only.gpg"
out="$(unset PASSWORD_STORE_DIR; HOME="$tmp/home" lrun A=home-only -- $SH -c 'test "$A" = PASS-HOME && echo from-home')"; contains "linux: the default pass store" "from-home" "$out"
# The time limit: used where timeout exists; an expired one hands over to the next store.
mklin secret-tool pass timeout
out="$(lrun A=alpha -- $SH -c "$SAY_ST")"; check "linux: with timeout" 0 $?
[ -n "$(sed -n '/^timeout [0-9][0-9]*$/p' "$log" | head -1)" ] || { echo "  linux: lookups do not run under a time limit in seconds"; fails=$((fails+1)); }
out="$(FAKE_TIMEOUT_EXPIRE=1 lrun A=alpha -- $SH -c 'echo "$RAN_MARK"')"; check "linux: every lookup times out" "$EXIT_USAGE" $?; lacks "linux: timed out, no command" "$RAN_MARK" "$out"
# macOS (security present) never asks the Linux stores.
mklin secret-tool pass; cp "$tmp/bin/security" "$lin/security"
out="$(PATH="$lin:$PATH" /bin/bash "$ws" A=alpha -- $SH -c 'test "$A" = ALPHA-VALUE-123 && echo mac' 2>&1)"; check "keychain wins when security exists" 0 $?; contains "keychain wins (child saw it)" "mac" "$out"
[ ! -s "$log" ] || { echo "  keychain wins: a Linux store was asked"; fails=$((fails+1)); }

exit $((fails > 0))
