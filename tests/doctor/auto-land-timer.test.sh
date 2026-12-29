#!/usr/bin/env bash
# kit/bin/doctor warns when projects are listed for auto-land and its launchd timer is not there. Never reads this machine's
# list file or launchd: the list file is a temp file, `launchctl` is a fake first on PATH, the agents folder is a temp folder.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/plutil.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt"
export AGENT_KIT_AUTO_LAND_LOG="$tmp/state/auto-land.jsonl"
export AGENT_KIT_LAUNCH_AGENTS_DIR="$tmp/agents"
export FAKE_LOG="$tmp/launchctl.log" FAKE_LOADED="$tmp/loaded"
mkdir -p "$tmp/fakebin"
cat >"$tmp/fakebin/launchctl" <<'FAKE_EOF'
#!/bin/bash
echo "$*" >>"$FAKE_LOG"
case "$1" in
  bootstrap) : >"$FAKE_LOADED" ;;
  bootout) rm -f "$FAKE_LOADED" ;;
  print) [ -e "$FAKE_LOADED" ] ;;
esac
FAKE_EOF
chmod +x "$tmp/fakebin/launchctl"; PATH="$tmp/fakebin:$PATH"
plutil_stand_in "$tmp/fakebin"

kit="$tmp/kit"; prof="$tmp/profile"; mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/settings/claude" "$kit/templates" "$prof"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp -R "$src/kit/templates/launchd" "$src/kit/templates/systemd" "$kit/templates/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1 || { echo "  fixture: install failed"; exit 1; }
doc() { out="$("$kit/bin/doctor" --profile "$prof" 2>&1 </dev/null)"; rc=$?; }
timer_lines() { /usr/bin/grep -i 'auto-land' <<<"$out" || true; }
reset() { rm -f "$FAKE_LOADED" "$FAKE_LOG" "$AGENT_KIT_AUTO_LAND_PROJECTS"; rm -rf "$AGENT_KIT_LAUNCH_AGENTS_DIR"; }

reset; doc; check "no list file: exit" 0 "$rc"
[ -z "$(timer_lines)" ] || { echo "  no list file: doctor says something about auto-land: $(timer_lines)"; fails=$((fails+1)); }
: >"$AGENT_KIT_AUTO_LAND_PROJECTS"; doc; check "empty list: exit" 0 "$rc"
[ -z "$(timer_lines)" ] || { echo "  empty list: doctor says something about auto-land"; fails=$((fails+1)); }
printf '# a comment\n\n' >"$AGENT_KIT_AUTO_LAND_PROJECTS"; doc
[ -z "$(timer_lines)" ] || { echo "  comment-only list: doctor says something about auto-land"; fails=$((fails+1)); }

printf '%s\n' "$tmp/some-project" >"$AGENT_KIT_AUTO_LAND_PROJECTS"; doc
check "listed, no timer: exit (a warning, never a failure)" 0 "$rc"
/usr/bin/grep -q "^  warn .*auto-land" <<<"$out" || { echo "  listed, no timer: no warn line about auto-land"; fails=$((fails+1)); }
contains "listed, no timer: names the command" "kit-bin/landing/auto-land --install-job" "$(/usr/bin/grep '^  warn ' <<<"$out")"
lacks "listed, no timer: no FAIL line about it" "FAIL auto-land" "$out"

# the timer is installed (through a kit-bin link, as a profile has it)
mkdir -p "$tmp/p2"; ln -s "$kit/bin" "$tmp/p2/kit-bin"
"$tmp/p2/kit-bin/landing/auto-land" --install-job >/dev/null 2>&1 || { echo "  fixture: install-job failed"; fails=$((fails+1)); }
doc; check "listed, timer there: exit" 0 "$rc"
! /usr/bin/grep '^  warn ' <<<"$out" | /usr/bin/grep -q 'install-job' || { echo "  listed, timer there: still warns"; fails=$((fails+1)); }

# a listed project whose adapter has no auto_merge key: the hourly merge is off there, and doctor says so
mkproj() { local d="$tmp/$1"; git init -q "$d"; mkdir -p "$d/$(dirname "$2")"; printf '%s\n' "$3" >"$d/$2"; printf '%s\n' "$d" >>"$AGENT_KIT_AUTO_LAND_PROJECTS"; }
key_lines() { /usr/bin/grep '^  warn .*no auto_merge key' <<<"$out" || true; }
: >"$AGENT_KIT_AUTO_LAND_PROJECTS"
mkproj nokey agent-kit.json '{"land": "x"}'; mkproj hidden private/agent-kit.json '{"land": "x"}'
mkproj on agent-kit.json '{"auto_merge": {}}'; mkproj off agent-kit.json '{"auto_merge": false}'
AGENT_KIT_PROJECT="$tmp/on/agent-kit.json" doc; check "listed without the key: exit (a warning)" 0 "$rc"
contains "names the project without the key" "$tmp/nokey " "$(key_lines)"
contains "reads the adapter in private/ too" "$tmp/hidden " "$(key_lines)"
lacks "auto_merge {} gives no warning" "$tmp/on " "$(key_lines)"
lacks "auto_merge false gives no warning" "$tmp/off " "$(key_lines)"
contains "says what to add" '"auto_merge": {"after_minutes": ' "$(key_lines)"

[ "$fails" = 0 ] && echo "doctor auto-land timer: all tests pass"
exit "$fails"
