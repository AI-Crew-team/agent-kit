#!/usr/bin/env bash
# tests/install/install.test.sh installs and removes auto-land timers. Run by a person who has a real one, it must leave their
# files as they are and never call their systemctl, crontab or launchctl. The person here is a temp home and recording fakes.
source "$(dirname "$0")/../lib/lib.sh"
readonly LABEL=local.agent-kit.auto-land
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
person="$tmp/person"; calls="$tmp/calls"
units="$person/.config/systemd/user"; wants="$units/timers.target.wants/$LABEL.timer"; plist="$person/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$units/timers.target.wants" "$person/Library/LaunchAgents" "$tmp/bin"
echo service >"$units/$LABEL.service"; echo timer >"$units/$LABEL.timer"; ln -s "$units/$LABEL.timer" "$wants"; echo plist >"$plist"
: >"$calls"
for t in systemctl crontab launchctl; do
  printf '#!/bin/bash\necho "%s $*" >>"%s"\nexit 1\n' "$t" "$calls" >"$tmp/bin/$t"; chmod +x "$tmp/bin/$t"
done

out="$(env -u XDG_CONFIG_HOME -u AGENT_KIT_SYSTEMD_USER_DIR -u AGENT_KIT_LAUNCH_AGENTS_DIR HOME="$person" PATH="$tmp/bin:$PATH" \
  bash "$src/tests/install/install.test.sh" 2>&1)"
rc=$?; check "install.test.sh, run by a person with a timer" 0 "$rc"
[ "$rc" = 0 ] || printf '%s\n' "$out"
for f in "$units/$LABEL.service" "$units/$LABEL.timer" "$plist"; do
  [ -f "$f" ] || { echo "  the person's ${f##*/} was removed"; fails=$((fails+1)); }
done
[ -L "$wants" ] || { echo "  the person's wants link was removed"; fails=$((fails+1)); }
[ ! -s "$calls" ] || { echo "  the person's tools were called: $(sort -u "$calls" | tr '\n' ';')"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "timer-safety: all tests pass"
exit "$fails"
