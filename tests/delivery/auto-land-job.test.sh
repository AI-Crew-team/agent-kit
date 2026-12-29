#!/usr/bin/env bash
# kit/bin/landing/auto-land --install-job, --remove-job, --job-status: the launchd timer that runs auto-land. Nothing here touches
# the real launchd or the real ~/Library/LaunchAgents: a fake `launchctl` is first on PATH, the agents folder is a temp folder.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/plutil.sh"
readonly EXIT_USAGE=2
readonly EXIT_NOT_OK=1
readonly LABEL=local.agent-kit.auto-land
readonly DEFAULT_INTERVAL=600
readonly SHORT_INTERVAL=300
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR
export AGENT_KIT_LAUNCH_AGENTS_DIR="$tmp/agents"
export AGENT_KIT_AUTO_LAND_LOG="$tmp/state/auto-land.jsonl"
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt"
export FAKE_LOG="$tmp/launchctl.log" FAKE_LOADED="$tmp/loaded"
PLIST="$AGENT_KIT_LAUNCH_AGENTS_DIR/$LABEL.plist"
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

# A fake launchctl: logs its arguments; `bootstrap` marks the label loaded, `bootout` clears it, `print` answers from the mark.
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
chmod +x "$tmp/fakebin/launchctl"
export PATH="$tmp/fakebin:$PATH"
plutil_stand_in "$tmp/fakebin"

# A profile: its kit-bin is a link to the kit's bin folder, as install makes it.
mkdir -p "$tmp/profile"; ln -s "$src/kit/bin" "$tmp/profile/kit-bin"
AL="$tmp/profile/kit-bin/landing/auto-land"
uid="$(id -u)"
reset() { rm -f "$FAKE_LOG" "$FAKE_LOADED" "$PLIST"; : >"$FAKE_LOG"; }
run() { out="$("$@" 2>&1)"; rc=$?; }

# --- install ---------------------------------------------------------------------------------------------------------
reset; run "$AL" --install-job
check "install: exit" 0 "$rc"
[ -f "$PLIST" ] || { echo "  install: no plist at $PLIST"; fails=$((fails+1)); }
contains "install: prints the file" "$PLIST" "$out"; contains "install: prints loaded" "loaded" "$out"
plutil -lint "$PLIST" >/dev/null 2>&1; check "install: plutil accepts the plist" 0 $?
eq "install: label" "$LABEL" "$(plutil -extract Label raw -o - "$PLIST" 2>/dev/null)"
eq "install: default interval" "$DEFAULT_INTERVAL" "$(plutil -extract StartInterval raw -o - "$PLIST" 2>/dev/null)"
eq "install: the program is the unresolved kit-bin path" "$AL" "$(plutil -extract ProgramArguments.0 raw -o - "$PLIST" 2>/dev/null)"
! /usr/bin/grep -Eq '@[A-Z_]+@' "$PLIST" || { echo "  install: a placeholder is left"; fails=$((fails+1)); }
! /usr/bin/grep -Eq 'RunAtLoad|KeepAlive' "$PLIST" || { echo "  install: RunAtLoad or KeepAlive set"; fails=$((fails+1)); }
contains "install: the log path is beside the script's log" "$tmp/state/auto-land-job.log" "$(/bin/cat "$PLIST")"
eq "install: bootstrap once, no bootout" "bootstrap gui/$uid $PLIST" "$(/usr/bin/grep -v '^print' "$FAKE_LOG")"

# a second call replaces the job: bootout, then bootstrap
: >"$FAKE_LOG"; run "$AL" --install-job
check "reinstall: exit" 0 "$rc"
eq "reinstall: bootout then bootstrap" "bootout gui/$uid/$LABEL
bootstrap gui/$uid $PLIST" "$(/usr/bin/grep -v '^print' "$FAKE_LOG")"

# --interval
reset; run "$AL" --install-job --interval "$SHORT_INTERVAL"
check "interval: exit" 0 "$rc"
eq "interval: StartInterval" "$SHORT_INTERVAL" "$(plutil -extract StartInterval raw -o - "$PLIST" 2>/dev/null)"
readonly BAD_NEGATIVE=-5 BAD_FRACTION=1.5
for bad in abc 0 "$BAD_NEGATIVE" "$BAD_FRACTION" ""; do
  reset; run "$AL" --install-job --interval "$bad"
  check "interval '$bad': exit" "$EXIT_USAGE" "$rc"
  [ ! -e "$PLIST" ] || { echo "  interval '$bad': wrote a plist"; fails=$((fails+1)); }
  eq "interval '$bad': launchctl not called" "" "$(/bin/cat "$FAKE_LOG")"
done

# a path with no kit-bin link: refuses, writes nothing
reset; run "$src/kit/bin/landing/auto-land" --install-job
check "checkout path: exit" "$EXIT_USAGE" "$rc"
contains "checkout path: says what to run" "kit-bin/landing/auto-land --install-job" "$out"
[ ! -e "$PLIST" ] || { echo "  checkout path: wrote a plist"; fails=$((fails+1)); }
eq "checkout path: launchctl not called" "" "$(/bin/cat "$FAKE_LOG")"
mkdir -p "$tmp/real/kit-bin/landing"; cp "$src/kit/bin/landing/auto-land" "$tmp/real/kit-bin/landing/"; cp "$src/kit/bin/landing/owner-record.sh" "$tmp/real/kit-bin/landing/"; cp "$src/kit/bin/lib.sh" "$tmp/real/kit-bin/"
reset; run "$tmp/real/kit-bin/landing/auto-land" --install-job
check "kit-bin that is a folder, not a link: exit" "$EXIT_USAGE" "$rc"
[ ! -e "$PLIST" ] || { echo "  folder kit-bin: wrote a plist"; fails=$((fails+1)); }

# called by a relative path, the file still holds the absolute one
reset; ( cd "$tmp/profile" && run kit-bin/landing/auto-land --install-job; exit "$rc" ); check "relative path: exit" 0 $?
eq "relative path: absolute program" "$AL" "$(plutil -extract ProgramArguments.0 raw -o - "$PLIST" 2>/dev/null)"

# --- status ----------------------------------------------------------------------------------------------------------
reset; run "$AL" --job-status
check "status, nothing: exit" "$EXIT_NOT_OK" "$rc"; contains "status, nothing: file missing" "missing" "$out"; contains "status, nothing: not loaded" "not loaded" "$out"
run "$AL" --install-job; run "$AL" --job-status
check "status, loaded: exit" 0 "$rc"; contains "status, loaded: loaded" "loaded" "$out"; lacks "status, loaded: not 'not loaded'" "not loaded" "$out"
contains "status, loaded: the program" "$AL" "$out"
rm -f "$FAKE_LOADED"; run "$AL" --job-status
check "status, file but not loaded: exit" "$EXIT_NOT_OK" "$rc"; contains "status, file but not loaded" "not loaded" "$out"
: >"$FAKE_LOADED"; mkdir -p "$tmp/gone"; ln -s "$src/kit/bin" "$tmp/gone/kit-bin"
run "$tmp/gone/kit-bin/landing/auto-land" --install-job
rm -f "$tmp/gone/kit-bin"; run "$AL" --job-status
check "status, program gone: exit" "$EXIT_NOT_OK" "$rc"; contains "status, program gone: says missing" "$tmp/gone/kit-bin/landing/auto-land (missing)" "$out"

# --- remove ----------------------------------------------------------------------------------------------------------
reset; run "$AL" --install-job; : >"$FAKE_LOG"; run "$AL" --remove-job
check "remove: exit" 0 "$rc"
[ ! -e "$PLIST" ] || { echo "  remove: the plist is still there"; fails=$((fails+1)); }
eq "remove: bootout, no bootstrap" "bootout gui/$uid/$LABEL" "$(/usr/bin/grep -v '^print' "$FAKE_LOG")"
contains "remove: says what it did" "removed" "$out"
: >"$FAKE_LOG"; run "$AL" --remove-job
check "remove, nothing there: exit" 0 "$rc"; contains "remove, nothing there: says so" "nothing" "$out"
eq "remove, nothing there: no bootout" "" "$(/usr/bin/grep -v '^print' "$FAKE_LOG")"

# --- a machine without launchctl (Linux): a systemd user timer, else a crontab entry ----------------------------------------------------
# PATH holds only plain tools and, per case, fake systemctl and crontab. The unit folder is a temp folder. Nothing real is touched.
readonly UNIT_LABEL=local.agent-kit.auto-land
mkdir -p "$tmp/tools" "$tmp/lin-sd" "$tmp/lin-cron"
for t in bash env dirname basename sed awk cat grep tr cut head tail mkdir id date jq git printf sort rm mktemp uname readlink cp mv wc ps perl; do
  p="$(PATH="${PATH#"$tmp/fakebin:"}" command -v "$t" 2>/dev/null)" && [ -n "$p" ] && ln -sf "$p" "$tmp/tools/$t"
done
export AGENT_KIT_SYSTEMD_USER_DIR="$tmp/units" FAKE_SD_ACTIVE="$tmp/sd-active" FAKE_CRON="$tmp/crontab.txt"
export AGENT_KIT_SYSTEMD_RUNTIME_DIR="$tmp/run-user" FAKE_SD_DOWN="$tmp/sd-down"
cat >"$tmp/lin-sd/systemctl" <<'FAKE_EOF'
#!/bin/bash
echo "$*" >>"$FAKE_LOG"
[ ! -e "$FAKE_SD_DOWN" ] || exit 1
shift
case "$1" in
  enable) : >"$FAKE_SD_ACTIVE" ;;
  disable) rm -f "$FAKE_SD_ACTIVE" ;;
  is-active) [ -e "$FAKE_SD_ACTIVE" ] ;;
esac
FAKE_EOF
cat >"$tmp/lin-cron/crontab" <<'FAKE_EOF'
#!/bin/bash
case "$1" in
  -l) [ -e "$FAKE_CRON" ] || { echo "no crontab for tester" >&2; exit 1; }; cat "$FAKE_CRON" ;;
  *) cp "$1" "$FAKE_CRON" ;;
esac
FAKE_EOF
chmod +x "$tmp/lin-sd/systemctl" "$tmp/lin-cron/crontab"
lin() { local p="$1"; shift; reset; rm -rf "$AGENT_KIT_SYSTEMD_USER_DIR" "$FAKE_SD_ACTIVE" "$FAKE_CRON"; out="$(PATH="$p" /bin/bash "$AL" "$@" 2>&1)"; rc=$?; }
linmore() { local p="$1"; shift; out="$(PATH="$p" /bin/bash "$AL" "$@" 2>&1)"; rc=$?; }
UNIT_TIMER="$AGENT_KIT_SYSTEMD_USER_DIR/$UNIT_LABEL.timer"; UNIT_SERVICE="$AGENT_KIT_SYSTEMD_USER_DIR/$UNIT_LABEL.service"
NEITHER="$tmp/tools"; WITH_SD="$tmp/lin-sd:$tmp/tools"; WITH_CRON="$tmp/lin-cron:$tmp/tools"

# neither systemd nor cron: install says what to install and writes nothing; remove is quiet; status says no
lin "$NEITHER" --install-job
check "linux, neither: install exit" "$EXIT_USAGE" "$rc"; contains "linux, neither: says what to install" "cron" "$out"
lin "$NEITHER" --remove-job; check "linux, neither: remove exit" 0 "$rc"
lin "$NEITHER" --job-status; check "linux, neither: status exit" "$EXIT_NOT_OK" "$rc"

# systemd
lin "$WITH_SD" --install-job
check "linux systemd: install exit" 0 "$rc"
[ -f "$UNIT_TIMER" ] && [ -f "$UNIT_SERVICE" ] || { echo "  linux systemd: unit files missing"; fails=$((fails+1)); }
contains "linux systemd: the unit runs the kit-bin path" "$AL" "$(/bin/cat "$UNIT_SERVICE" 2>/dev/null)"
contains "linux systemd: the log is beside the script's log" "$tmp/state/auto-land-job.log" "$(/bin/cat "$UNIT_SERVICE" 2>/dev/null)"
contains "linux systemd: default interval" "OnUnitActiveSec=${DEFAULT_INTERVAL}s" "$(/bin/cat "$UNIT_TIMER" 2>/dev/null)"
linmore "$WITH_SD" --job-status; check "linux systemd: status exit" 0 "$rc"; contains "linux systemd: status names the program" "$AL" "$out"
linmore "$WITH_SD" --install-job --interval "$SHORT_INTERVAL"; check "linux systemd: reinstall exit" 0 "$rc"
contains "linux systemd: the new interval" "OnUnitActiveSec=${SHORT_INTERVAL}s" "$(/bin/cat "$UNIT_TIMER" 2>/dev/null)"
rm -f "$FAKE_SD_ACTIVE"; linmore "$WITH_SD" --job-status; check "linux systemd: not active, status exit" "$EXIT_NOT_OK" "$rc"
linmore "$WITH_SD" --remove-job; check "linux systemd: remove exit" 0 "$rc"
[ ! -e "$UNIT_TIMER" ] && [ ! -e "$UNIT_SERVICE" ] || { echo "  linux systemd: unit files left"; fails=$((fails+1)); }
for bad in abc 0 "$BAD_NEGATIVE" ""; do
  lin "$WITH_SD" --install-job --interval "$bad"
  check "linux interval '$bad': exit" "$EXIT_USAGE" "$rc"; [ ! -e "$UNIT_TIMER" ] || { echo "  linux interval '$bad': wrote a unit"; fails=$((fails+1)); }
done
# a path with no kit-bin link is refused on Linux too, and nothing is written
# Without ps nothing shows that no agent runs it: refused, and it says why.
mkdir -p "$tmp/no-ps"; cp -P "$tmp/tools/"* "$tmp/no-ps/"; rm "$tmp/no-ps/ps"
lin "$tmp/lin-sd:$tmp/no-ps" --install-job; check "linux, no ps: exit" 1 "$rc"; contains "linux, no ps: says why" "needs ps and perl" "$out"
reset; out="$(PATH="$WITH_SD" /bin/bash "$src/kit/bin/landing/auto-land" --install-job 2>&1)"; rc=$?
check "linux checkout path: exit" "$EXIT_USAGE" "$rc"; [ ! -e "$UNIT_TIMER" ] || { echo "  linux checkout path: wrote a unit"; fails=$((fails+1)); }

# a shell with no user bus while the user manager runs: remove takes the files and fails, naming the command to run
lin "$WITH_SD" --install-job; : >"$FAKE_SD_DOWN"; mkdir -p "$AGENT_KIT_SYSTEMD_RUNTIME_DIR/systemd"
linmore "$WITH_SD" --remove-job; check "linux, no user bus: remove exit" "$EXIT_NOT_OK" "$rc"
contains "linux, no user bus: the command to run" "systemctl --user stop $UNIT_LABEL.timer" "$out"
[ ! -e "$UNIT_TIMER" ] && [ ! -e "$UNIT_SERVICE" ] || { echo "  linux, no user bus: unit files left"; fails=$((fails+1)); }
rm -rf "$FAKE_SD_DOWN" "$AGENT_KIT_SYSTEMD_RUNTIME_DIR"

# cron
lin "$WITH_CRON" --install-job
check "linux cron: install exit" 0 "$rc"
contains "linux cron: every ten minutes" "*/10 * * * * " "$(/bin/cat "$FAKE_CRON" 2>/dev/null)"
contains "linux cron: the kit-bin path" "$AL" "$(/bin/cat "$FAKE_CRON" 2>/dev/null)"
[ ! -e "$UNIT_TIMER" ] || { echo "  linux cron: wrote a unit"; fails=$((fails+1)); }
linmore "$WITH_CRON" --job-status; check "linux cron: status exit" 0 "$rc"
linmore "$WITH_CRON" --remove-job; check "linux cron: remove exit" 0 "$rc"
eq "linux cron: nothing of ours is left" 0 "$(/usr/bin/grep -c "$UNIT_LABEL" "$FAKE_CRON")"
linmore "$WITH_CRON" --remove-job; check "linux cron: remove, nothing there, exit" 0 "$rc"; contains "linux cron: remove, nothing there" "nothing" "$out"

# --- the header names all three ---------------------------------------------------------------------------------------
help_out="$("$AL" --help 2>&1)"
for w in --install-job --remove-job --job-status; do contains "--help names $w" "$w" "$help_out"; done
/usr/bin/grep -Eq '^(set |here=|source |readonly )' <<<"$help_out" && { echo "  --help prints code"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "auto-land-job: all tests pass"
exit "$fails"
