#!/usr/bin/env bash
# kit/bin/doctor on a machine without the macOS `security` tool: listed items are looked up in secret-tool, then pass, and no
# value is ever shown; a machine that can show no notification gets a warning. PATH holds only what doctor needs and fakes;
# profile, home and store are throwaway.
source "$(dirname "$0")/../lib/lib.sh"
readonly CANARY=SECRET-VALUE-4m2k
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; prof="$tmp/profile"; mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/settings/claude" "$prof" "$tmp/bin" "$tmp/home"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1 || { echo "  fixture: install failed"; exit 1; }

# Every command but the password and notification tools.
for d in $(tr ':' ' ' <<<"$PATH") /usr/bin /bin /usr/sbin /sbin; do
  for f in "$d"/*; do
    case "${f##*/}" in security|secret-tool|pass|osascript|notify-send) ;; *) [ ! -x "$f" ] || [ -e "$tmp/bin/${f##*/}" ] || ln -s "$f" "$tmp/bin/${f##*/}" ;; esac
  done
done
[ -e "$tmp/bin/timeout" ] || { printf '#!/bin/bash\nshift\nexec "$@"\n' >"$tmp/bin/timeout"; chmod +x "$tmp/bin/timeout"; }   # macOS has none
fake_keyring() {   # knows ring-one, and ring-acct with an account; prints the value as the real one does
  cat >"$tmp/bin/secret-tool" <<SHIM
#!/bin/bash
case "\$*" in "lookup service ring-one"|"lookup service ring-acct account me@example.com") echo "$CANARY"; echo "$CANARY" >&2 ;; *) exit 1 ;; esac
SHIM
  chmod +x "$tmp/bin/secret-tool"
}
export AGENT_KIT_SECRETS="$tmp/secrets.txt"
doc() { HOME="$tmp/home" PATH="$tmp/bin" "$kit/bin/doctor" --profile "$prof" 2>&1 </dev/null; }

echo "ring-one" >"$AGENT_KIT_SECRETS"
contains "no store" "no password store on this machine" "$(doc)"
fake_keyring; printf 'ring-one\nring-acct@me@example.com\n' >"$AGENT_KIT_SECRETS"; out="$(doc)"
contains "keyring" "2 listed items present" "$out"; lacks "keyring: no value" "$CANARY" "$out"
printf 'ring-one\npass-one\npass-acct@me\nnowhere\n' >"$AGENT_KIT_SECRETS"
mkdir -p "$tmp/home/.password-store/pass-acct"; touch "$tmp/home/.password-store/pass-one.gpg" "$tmp/home/.password-store/pass-acct/me.gpg"
printf '#!/bin/bash\necho %s\n' "$CANARY" >"$tmp/bin/pass"; chmod +x "$tmp/bin/pass"; out="$(doc)"
contains "in no store" "item nowhere is not in the Linux password store" "$out"
for i in ring-one pass-one pass-acct; do lacks "found: $i" "item $i" "$out"; done
lacks "pass: no value" "$CANARY" "$out"

# A missing notify-send is named with its package: a warning, never a failure (a server has no desktop).
warn_lines() { /usr/bin/grep '^  warn .*notify-send' <<<"$out" || true; }
out="$(doc)"; rc=$?; check "no notify-send: exit" 0 "$rc"
contains "no notify-send: a warning with the Debian package" "libnotify-bin" "$(warn_lines)"
contains "no notify-send: the Fedora package" "libnotify on Fedora" "$(warn_lines)"
printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/notify-send"; chmod +x "$tmp/bin/notify-send"; out="$(doc)"
[ -z "$(warn_lines)" ] || { echo "  notify-send is there: still warns"; fails=$((fails+1)); }
exit "$fails"
