#!/usr/bin/env bash
# kit/bin/landing/timer-linux.sh: the auto-land timer on Linux, a systemd user timer or else a crontab entry. Nothing here touches the
# real systemd or crontab: fakes are first on a PATH of its own, and the unit folder is a temp folder.
source "$(dirname "$0")/../lib/lib.sh"
readonly LABEL=local.agent-kit.auto-land
readonly INTERVAL=600
readonly SHORT_INTERVAL=5
readonly EXIT_NO_SCHEDULER=2
readonly EXIT_NOT_OK=1
readonly CRON_WORDS=5
readonly ADDED_LINES=2
readonly NO_BREAK='5 4 * * * echo mine'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
export HOME="$tmp/home"; mkdir -p "$HOME"
unset XDG_CONFIG_HOME AGENT_KIT_TIMER_BACKEND
export AGENT_KIT_SYSTEMD_USER_DIR="$tmp/units"
# The folder that says a user manager is running ($AGENT_KIT_SYSTEMD_RUNTIME_DIR/systemd): absent unless a case makes it.
export AGENT_KIT_SYSTEMD_RUNTIME_DIR="$tmp/run-user"
export FAKE_SD_LOG="$tmp/systemctl.log" FAKE_SD_ACTIVE="$tmp/active" FAKE_SD_DOWN="$tmp/down"
export FAKE_CRON="$tmp/crontab.txt" FAKE_CRON_BAD="$tmp/crontab.bad" FAKE_CRON_NOWRITE="$tmp/crontab.nowrite"
UNIT_SERVICE="$AGENT_KIT_SYSTEMD_USER_DIR/$LABEL.service"; UNIT_TIMER="$AGENT_KIT_SYSTEMD_USER_DIR/$LABEL.timer"

mkdir -p "$tmp/fakebin" "$tmp/tools" "$tmp/prog"
for t in bash env dirname basename sed awk cat grep tr cut head tail mkdir id date printf sort rm mktemp uname cp mv wc cmp sh chmod ln; do
  p="$(command -v "$t" 2>/dev/null)" && [ -n "$p" ] && ln -sf "$p" "$tmp/tools/$t"
done
cat >"$tmp/fakebin/systemctl" <<'FAKE_EOF'
#!/bin/bash
echo "$*" >>"$FAKE_SD_LOG"
[ ! -e "$FAKE_SD_DOWN" ] || exit 1
[ "$1" = --user ] || exit 1
shift
case "$1" in
  enable) shift; [ "$1" = --now ] && : >"$FAKE_SD_ACTIVE" && mkdir -p "$AGENT_KIT_SYSTEMD_USER_DIR/timers.target.wants" && ln -sf "$AGENT_KIT_SYSTEMD_USER_DIR/$2" "$AGENT_KIT_SYSTEMD_USER_DIR/timers.target.wants/$2" ;;
  disable) shift; [ "$1" = --now ] && rm -f "$FAKE_SD_ACTIVE" "$AGENT_KIT_SYSTEMD_USER_DIR/timers.target.wants/$2" ;;
  stop) rm -f "$FAKE_SD_ACTIVE" ;;
  is-active) [ -e "$FAKE_SD_ACTIVE" ] ;;
esac
FAKE_EOF
cat >"$tmp/fakebin/crontab" <<'FAKE_EOF'
#!/bin/bash
[ ! -e "$FAKE_CRON_BAD" ] || { echo "crontab: cannot read the spool" >&2; exit 1; }
[ ! -e "$FAKE_CRON_NOWRITE" ] || [ "$1" = -l ] || { echo "crontab: cannot write the spool" >&2; exit 1; }
case "$1" in
  -l) [ -e "$FAKE_CRON" ] || { echo "${FAKE_CRON_NONE:-no crontab for tester}" >&2; exit 1; }; cat "$FAKE_CRON" ;;
  -) cat >"$FAKE_CRON" ;;
  *) cp "$1" "$FAKE_CRON" ;;
esac
FAKE_EOF
chmod +x "$tmp/fakebin/systemctl" "$tmp/fakebin/crontab"
BOTH="$tmp/fakebin:$tmp/tools"; CRON_ONLY="$tmp/fakebin:$tmp/tools"; NEITHER="$tmp/tools"
source "$src/kit/bin/landing/timer-linux.sh"
reset() { rm -rf "$FAKE_SD_LOG" "$FAKE_SD_ACTIVE" "$FAKE_SD_DOWN" "$FAKE_CRON" "$FAKE_CRON_BAD" "$FAKE_CRON_NOWRITE" "$AGENT_KIT_SYSTEMD_USER_DIR" "$AGENT_KIT_SYSTEMD_RUNTIME_DIR"; : >"$FAKE_SD_LOG"; }
# run PATH FUNCTION ARGS...: the function with that PATH; out is its output, rc its exit code
run() { local p="$1"; shift; out="$(PATH="$p" "$@" 2>&1)"; rc=$?; }
down() { : >"$FAKE_SD_DOWN"; }
PROG="$tmp/prog/auto-land"; printf '#!/bin/sh\n' >"$PROG"; chmod +x "$PROG"
LOG="$tmp/state/auto-land-job.log"
JOBPATH="/opt/one:/usr/bin:/bin"

# --- systemd -------------------------------------------------------------------------------------------------------------
reset; run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
check "systemd install: exit" 0 "$rc"
contains "systemd install: prints the file" "$UNIT_TIMER" "$out"; contains "systemd install: prints loaded" "loaded" "$out"
[ -f "$UNIT_SERVICE" ] && [ -f "$UNIT_TIMER" ] || { echo "  systemd install: unit files missing"; fails=$((fails+1)); }
contains "systemd: the service runs the program" "ExecStart=/usr/bin/env -- \"$PROG\"" "$(/bin/cat "$UNIT_SERVICE")"
contains "systemd: the PATH" "Environment=\"PATH=$JOBPATH\"" "$(/bin/cat "$UNIT_SERVICE")"
contains "systemd: the log" "append:$LOG" "$(/bin/cat "$UNIT_SERVICE")"
contains "systemd: the interval" "OnUnitActiveSec=${INTERVAL}s" "$(/bin/cat "$UNIT_TIMER")"
contains "systemd: first run after one interval, as launchd has it" "OnActiveSec=${INTERVAL}s" "$(/bin/cat "$UNIT_TIMER")"
contains "systemd: a short accuracy, or the timer slips by a minute" "AccuracySec=1s" "$(/bin/cat "$UNIT_TIMER")"
! /usr/bin/grep -Eq '@[A-Z_]+@' "$UNIT_SERVICE" "$UNIT_TIMER" || { echo "  systemd: a placeholder is left"; fails=$((fails+1)); }
[ -d "$(dirname "$LOG")" ] || { echo "  systemd: the log folder was not made"; fails=$((fails+1)); }
eq "systemd: calls, in order" "--user show-environment
--user daemon-reload
--user enable --now $LABEL.timer" "$(/usr/bin/grep -v 'is-active' "$FAKE_SD_LOG")"
! /usr/bin/grep -q linger "$FAKE_SD_LOG" || { echo "  systemd: lingering was touched"; fails=$((fails+1)); }
run "$BOTH" tl_program; eq "systemd: program" "$PROG" "$out"
run "$BOTH" tl_status; check "systemd status, loaded: exit" 0 "$rc"
contains "systemd status: the file" "$UNIT_TIMER" "$out"; contains "systemd status: loaded" "systemd: $LABEL.timer active" "$out"
contains "systemd status: the program" "$PROG (exists)" "$out"
rm -f "$FAKE_SD_ACTIVE"; run "$BOTH" tl_status
check "systemd status, not active: exit" "$EXIT_NOT_OK" "$rc"; contains "systemd status, not active" "not active" "$out"
: >"$FAKE_SD_ACTIVE"; rm -f "$PROG"; run "$BOTH" tl_status
check "systemd status, program gone: exit" "$EXIT_NOT_OK" "$rc"; contains "systemd status, program gone" "$PROG (missing)" "$out"
printf '#!/bin/sh\n' >"$PROG"; chmod +x "$PROG"

# replace: the old timer goes first, one timer stays, the new interval counts
: >"$FAKE_SD_LOG"; run "$BOTH" tl_install "$PROG" "$SHORT_INTERVAL" "$LOG" "$JOBPATH"
check "systemd reinstall: exit" 0 "$rc"
contains "systemd reinstall: the new interval" "OnUnitActiveSec=${SHORT_INTERVAL}s" "$(/bin/cat "$UNIT_TIMER")"
eq "systemd reinstall: disable, reload, enable" "--user show-environment
--user disable --now $LABEL.timer
--user daemon-reload
--user enable --now $LABEL.timer" "$(/usr/bin/grep -v 'is-active' "$FAKE_SD_LOG")"

# remove
: >"$FAKE_SD_LOG"; run "$BOTH" tl_remove
check "systemd remove: exit" 0 "$rc"
[ ! -e "$UNIT_SERVICE" ] && [ ! -e "$UNIT_TIMER" ] || { echo "  systemd remove: unit files left"; fails=$((fails+1)); }
[ ! -e "$FAKE_SD_ACTIVE" ] || { echo "  systemd remove: still active"; fails=$((fails+1)); }
contains "systemd remove: says what it did" "removed" "$out"
/usr/bin/grep -q 'daemon-reload' "$FAKE_SD_LOG" || { echo "  systemd remove: no daemon-reload"; fails=$((fails+1)); }
: >"$FAKE_SD_LOG"; run "$BOTH" tl_remove
check "systemd remove, nothing there: exit" 0 "$rc"; contains "systemd remove, nothing: says so" "nothing" "$out"
eq "systemd remove, nothing: no systemctl change" "" "$(/usr/bin/grep -Ev 'show-environment|is-active' "$FAKE_SD_LOG")"
run "$BOTH" tl_program; eq "no timer: no program" "" "$out"
run "$BOTH" tl_status; check "status, nothing: exit" "$EXIT_NOT_OK" "$rc"; contains "status, nothing: missing" "missing" "$out"

# awkward paths: spaces, %, quotes, a dollar, a backslash, non-ASCII letters survive the unit file and come back from tl_program
n=0
for name in "with space" "100% sure" "it's \"quoted\"" 'dollar $HOME $$' 'back\slash\\' "zażółć gęślą" "mix % \" ' \$ \\ é"; do
  n=$((n + 1)); d="$tmp/odd$n/$name"; mkdir -p "$d"; printf '#!/bin/sh\n' >"$d/auto-land"; chmod +x "$d/auto-land"
  reset; run "$BOTH" tl_install "$d/auto-land" "$INTERVAL" "$d/job.log" "$JOBPATH"
  check "odd path $n: install exit" 0 "$rc"
  run "$BOTH" tl_program; eq "odd path $n: program comes back" "$d/auto-land" "$out"
  run "$BOTH" tl_status; check "odd path $n: status" 0 "$rc"
  /usr/bin/grep -q '^ExecStart=/usr/bin/env -- "' "$UNIT_SERVICE" || { echo "  odd path $n: ExecStart is not quoted"; fails=$((fails+1)); }
  # a lone % or $ in a unit file is a specifier or a variable: each must be doubled
  ! sed -n 's/^ExecStart=//p;s/^StandardOutput=//p' "$UNIT_SERVICE" | sed 's/%%//g' | /usr/bin/grep -q '%' || { echo "  odd path $n: a lone % in the unit"; fails=$((fails+1)); }
done
reset; nl="$tmp/new
line"; run "$BOTH" tl_install "$nl" "$INTERVAL" "$LOG" "$JOBPATH"
[ "$rc" -ne 0 ] && [ ! -e "$UNIT_TIMER" ] || { echo "  newline in the path: accepted (exit $rc)"; fails=$((fails+1)); }

# --- cron: systemd is there but gives no answer, or is not installed -----------------------------------------------------
OTHER_LINES="# my jobs
  15   3 * * 0 /usr/local/bin/backup --to 'a b' 100%
MAILTO=me@example.invalid
	0 * * * *	echo tab	separated
* * * * * echo zażółć
"
printf '%s' "$OTHER_LINES" >"$tmp/other"
reset; printf '%s' "$OTHER_LINES" >"$FAKE_CRON"; down
run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
check "cron install: exit" 0 "$rc"
[ ! -e "$UNIT_TIMER" ] || { echo "  cron install: wrote a unit although systemd gave no answer"; fails=$((fails+1)); }
eq "cron: the other lines, byte for byte, in front" "$(/bin/cat "$tmp/other")" "$(head -n "$(wc -l <"$tmp/other")" "$FAKE_CRON")"
cmp -s "$tmp/other" <(head -c "$(wc -c <"$tmp/other")" "$FAKE_CRON") || { echo "  cron: the other lines changed"; fails=$((fails+1)); }
eq "cron: a marker line and a job line were added" "$ADDED_LINES" "$(( $(wc -l <"$FAKE_CRON") - $(wc -l <"$tmp/other") ))"
job="$(tail -n 1 "$FAKE_CRON")"
case "$job" in "*/10 * * * * "*) ;; *) echo "  cron: the job line does not start with */10 * * * *: $job"; fails=$((fails+1)) ;; esac
contains "cron: the log" "$LOG" "$job"
run "$CRON_ONLY" tl_program; eq "cron: program" "$PROG" "$out"
run "$CRON_ONLY" tl_status; check "cron status: exit" 0 "$rc"; contains "cron status: says cron" "cron" "$out"
# a second install replaces the entry, and the other lines stay
run "$CRON_ONLY" tl_install "$PROG" "$SHORT_INTERVAL" "$LOG" "$JOBPATH"; check "cron reinstall: exit" 0 "$rc"
eq "cron reinstall: one job line only" 1 "$(/usr/bin/grep -c "$LABEL" "$FAKE_CRON")"
cmp -s "$tmp/other" <(head -c "$(wc -c <"$tmp/other")" "$FAKE_CRON") || { echo "  cron reinstall: the other lines changed"; fails=$((fails+1)); }
run "$CRON_ONLY" tl_remove; check "cron remove: exit" 0 "$rc"
cmp -s "$tmp/other" "$FAKE_CRON" || { echo "  cron remove: the crontab is not the one before the install"; fails=$((fails+1)); }
run "$CRON_ONLY" tl_remove; check "cron remove, nothing there: exit" 0 "$rc"; contains "cron remove, nothing: says so" "nothing" "$out"
cmp -s "$tmp/other" "$FAKE_CRON" || { echo "  cron remove twice: the crontab changed"; fails=$((fails+1)); }
run "$CRON_ONLY" tl_status; check "cron status, removed: exit" "$EXIT_NOT_OK" "$rc"
# no crontab yet: one is made, and removing it leaves an empty crontab with nothing of ours
reset; down; run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"; check "cron, no crontab yet: exit" 0 "$rc"
eq "cron, no crontab yet: two lines" "$ADDED_LINES" "$(wc -l <"$FAKE_CRON" | tr -d ' ')"
run "$CRON_ONLY" tl_remove; eq "cron, no crontab yet: nothing of ours is left" 0 "$(/usr/bin/grep -c "$LABEL" "$FAKE_CRON")"
# busybox (Alpine) says it in other words. Not being allowed to open the file is no "none", and nothing is written then
reset; down; FAKE_CRON_NONE="crontab: can't open 'tester': No such file or directory" run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
check "cron, no crontab yet, busybox: exit" 0 "$rc"; eq "cron, no crontab yet, busybox: two lines" "$ADDED_LINES" "$(wc -l <"$FAKE_CRON" | tr -d ' ')"
reset; down; FAKE_CRON_NONE="crontab: can't open 'tester': Permission denied" run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
[ "$rc" -ne 0 ] && [ ! -e "$FAKE_CRON" ] || { echo "  cron, crontab not allowed, busybox: exit $rc, or it wrote one"; fails=$((fails+1)); }
# a crontab whose last line has no line break keeps that line whole
reset; down; printf '%s' "$NO_BREAK" >"$FAKE_CRON"; run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
eq "cron, no last line break: the person's line is as it was" "$NO_BREAK" "$(head -n 1 "$FAKE_CRON")"
eq "cron, no last line break: the comment line stands alone" 1 "$(/usr/bin/grep -c "^# $LABEL" "$FAKE_CRON")"
# a crontab that cannot be read is never overwritten
reset; down; : >"$FAKE_CRON_BAD"; run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
[ "$rc" -ne 0 ] && [ ! -e "$FAKE_CRON" ] || { echo "  cron, unreadable crontab: exit $rc, or it wrote one"; fails=$((fails+1)); }
# intervals: minutes rounded up to a step that divides the hour, then hours that divide the day, at most a day
while IFS=: read -r secs want; do
  reset; down; run "$CRON_ONLY" tl_install "$PROG" "$secs" "$LOG" "$JOBPATH"
  got="$(tail -n 1 "$FAKE_CRON" | awk '{ print $1, $2, $3, $4, $5 }')"
  eq "cron interval $secs s" "$want" "$got"
done <<'INTERVALS_EOF'
1:* * * * *
60:* * * * *
61:*/2 * * * *
420:*/10 * * * *
600:*/10 * * * *
3600:0 * * * *
3601:0 */2 * * *
5400:0 */2 * * *
18000:0 */6 * * *
43200:0 */12 * * *
86400:0 0 * * *
259200:0 0 * * *
INTERVALS_EOF
# the job line, run the way cron runs it, starts the program with the PATH; a program path with %, quotes and spaces works
d="$tmp/run it/100% 'q' é"; mkdir -p "$d"
printf '#!/bin/sh\necho "ran with PATH=$PATH" >>"%s/ran.txt"\n' "$d" >"$d/auto-land"; chmod +x "$d/auto-land"
reset; down; run "$CRON_ONLY" tl_install "$d/auto-land" "$INTERVAL" "$d/job.log" "$JOBPATH"; check "cron odd path: install" 0 "$rc"
job="$(tail -n 1 "$FAKE_CRON")"
cmd="$(printf '%s' "$job" | cut -d ' ' -f "$((CRON_WORDS + 1))-")"
# cron turns an unescaped % into a newline and drops the backslash of \%
lone="$(printf '%s' "$cmd" | sed 's/\\%//g' | /usr/bin/grep -c '%' || true)"; eq "cron odd path: every % is escaped" 0 "$lone"
cmd="$(printf '%s' "$cmd" | sed 's/\\%/%/g')"
( cd "$tmp" && env -i /bin/sh -c "$cmd" ); check "cron odd path: the line runs" 0 $?
eq "cron odd path: the program ran with the PATH" "ran with PATH=$JOBPATH" "$(/bin/cat "$d/ran.txt" 2>/dev/null)"
run "$CRON_ONLY" tl_program; eq "cron odd path: program comes back" "$d/auto-land" "$out"
d2="$tmp/run it/line
two"; reset; down; run "$CRON_ONLY" tl_install "$d2/auto-land" "$INTERVAL" "$LOG" "$JOBPATH"
[ "$rc" -ne 0 ] && [ ! -e "$FAKE_CRON" ] || { echo "  cron newline in the path: accepted"; fails=$((fails+1)); }
# only crontab present (no systemctl at all)
mkdir -p "$tmp/cronbin"; ln -sf "$tmp/fakebin/crontab" "$tmp/cronbin/crontab"
reset; run "$tmp/cronbin:$tmp/tools" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"; check "no systemctl, crontab: install" 0 "$rc"
contains "no systemctl, crontab: cron entry" "$LABEL" "$(/bin/cat "$FAKE_CRON")"
# the other backend's leftover goes: systemd timer installed first, then cron-only install removes it ... and the reverse
reset; run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"; down
run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
[ ! -e "$UNIT_TIMER" ] && /usr/bin/grep -q "$LABEL" "$FAKE_CRON" || { echo "  switch to cron: the unit stays or no cron entry"; fails=$((fails+1)); }
rm -f "$FAKE_SD_DOWN"; run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
[ -f "$UNIT_TIMER" ] && ! /usr/bin/grep -q "$LABEL" "$FAKE_CRON" || { echo "  switch to systemd: the cron entry stays"; fails=$((fails+1)); }
# the backend can be named
reset; AGENT_KIT_TIMER_BACKEND=cron run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
[ ! -e "$UNIT_TIMER" ] && [ -e "$FAKE_CRON" ] || { echo "  AGENT_KIT_TIMER_BACKEND=cron: not used"; fails=$((fails+1)); }

# --- the line after the marker: only the job line written for the marker's program is ours -----------------------------
MARK="# $LABEL program=$PROG"
FOREIGN="30 2 * * * /usr/local/bin/backup"
after_marker() { reset; down; printf '%s\n%s\n%s\n' "$MARK" "$1" "$FOREIGN" >"$FAKE_CRON"; }   # after_marker LINE
for kept in "15 4 * * * /usr/local/bin/mine" "" "MAILTO=me@example.invalid" \
  "*/10 * * * * PATH='$JOBPATH' '$tmp/other/auto-land' >>'$LOG' 2>&1" "# */10 * * * * PATH='$JOBPATH' '$PROG' >>'$LOG' 2>&1" \
  "  # */10 * * * * PATH='$JOBPATH' '$PROG' >>'$LOG' 2>&1"; do
  after_marker "$kept"; run "$CRON_ONLY" tl_remove; check "marker, then '$kept': remove exit" 0 "$rc"
  eq "marker, then '$kept': only the marker goes" "$kept
$FOREIGN" "$(/bin/cat "$FAKE_CRON")"
  after_marker "$kept"; run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"; check "marker, then '$kept': reinstall exit" 0 "$rc"
  eq "marker, then '$kept': reinstall keeps the line" "$kept
$FOREIGN" "$(head -n "$ADDED_LINES" "$FAKE_CRON")"
  eq "marker, then '$kept': one marker after it" 1 "$(/usr/bin/grep -c "^# $LABEL " "$FAKE_CRON")"
done
after_marker "15 4 * * * /usr/local/bin/mine"; run "$CRON_ONLY" tl_status; check "marker without its job line: status exit" "$EXIT_NOT_OK" "$rc"
contains "marker without its job line: says so" "no job line" "$out"
after_marker "17 3 * * * PATH='/elsewhere' '$PROG' >>'$LOG' 2>&1"; run "$CRON_ONLY" tl_remove
eq "a job line whose time and PATH the person changed is still ours" "$FOREIGN" "$(/bin/cat "$FAKE_CRON")"
reset; down; printf '%s\n%s' "$FOREIGN" "$MARK" >"$FAKE_CRON"; run "$CRON_ONLY" tl_remove
printf '%s\n' "$FOREIGN" >"$tmp/other"; cmp -s "$tmp/other" "$FAKE_CRON" || { echo "  marker as the last line: $(/bin/cat "$FAKE_CRON")"; fails=$((fails+1)); }
# a crontab that cannot be read is left as it is, and remove does not say there was nothing
reset; down; printf '%s\n' "$FOREIGN" >"$FAKE_CRON"; : >"$FAKE_CRON_BAD"
run "$CRON_ONLY" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"; [ "$rc" -ne 0 ] || { echo "  unreadable crontab: install exit 0"; fails=$((fails+1)); }
run "$CRON_ONLY" tl_remove; check "unreadable crontab: remove exit" "$EXIT_NOT_OK" "$rc"; contains "unreadable crontab: says so" "cannot read the crontab" "$out"
eq "unreadable crontab: unchanged" "$FOREIGN" "$(/bin/cat "$FAKE_CRON")"

# --- a shell with no user bus, while a user manager may still run the timer ----------------------------------------------
STOP="systemctl --user stop $LABEL.timer"
WANTS="$AGENT_KIT_SYSTEMD_USER_DIR/timers.target.wants/$LABEL.timer"
installed() { reset; run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"; [ -L "$WANTS" ] || { echo "  fixture: no wants link"; fails=$((fails+1)); }; }
manager() { mkdir -p "$AGENT_KIT_SYSTEMD_RUNTIME_DIR/systemd"; }
gone() { [ ! -e "$UNIT_TIMER" ] && [ ! -e "$UNIT_SERVICE" ] && [ ! -L "$WANTS" ] || { echo "  $1: a unit file or the wants link is left"; fails=$((fails+1)); }; }
installed; down; manager; run "$BOTH" tl_remove
check "no bus, manager running: remove exit" "$EXIT_NOT_OK" "$rc"; gone "no bus, manager running"
contains "no bus, manager running: the command to run" "$STOP" "$out"
installed; down; manager; run "$tmp/cronbin_none:$tmp/tools" tl_remove
check "no systemctl on PATH, manager running: remove exit" "$EXIT_NOT_OK" "$rc"; gone "no systemctl, manager running"
installed; down; run "$BOTH" tl_remove
check "no bus, no manager: remove exit" 0 "$rc"; gone "no bus, no manager"; lacks "no bus, no manager: nothing to run" "$STOP" "$out"
installed; run "$BOTH" tl_remove; check "bus and manager: remove exit" 0 "$rc"; gone "bus and manager"
# the command is named also when the crontab entry beside the units cannot be taken out
installed; down; manager; printf '# %s program=%s\n' "$LABEL" "$PROG" >"$FAKE_CRON"; : >"$FAKE_CRON_NOWRITE"; run "$BOTH" tl_remove
check "no bus, crontab not writable: remove exit" "$EXIT_NOT_OK" "$rc"; gone "no bus, crontab not writable"
contains "no bus, crontab not writable: the command to run" "$STOP" "$out"; contains "no bus, crontab not writable: says the entry stays" "cannot take the crontab entry out" "$out"
# a wants link left alone is removed too
reset; mkdir -p "$(dirname "$WANTS")"; ln -s "$UNIT_TIMER" "$WANTS"; run "$BOTH" tl_remove; check "a wants link alone: remove exit" 0 "$rc"; gone "a wants link alone"
# install from such a shell: no cron entry beside the systemd timer, and nothing changes
installed; down; manager; before="$(/bin/cat "$UNIT_TIMER")"
run "$BOTH" tl_install "$PROG" "$SHORT_INTERVAL" "$LOG" "$JOBPATH"
[ "$rc" -ne 0 ] || { echo "  install with no bus beside a timer: exit 0"; fails=$((fails+1)); }
[ ! -e "$FAKE_CRON" ] || { echo "  install with no bus: added a cron entry beside the systemd timer"; fails=$((fails+1)); }
eq "install with no bus: the timer file is as it was" "$before" "$(/bin/cat "$UNIT_TIMER" 2>/dev/null)"
contains "install with no bus: says to use their own login" "own login" "$out"
AGENT_KIT_TIMER_BACKEND=cron run "$BOTH" tl_install "$PROG" "$SHORT_INTERVAL" "$LOG" "$JOBPATH"
[ "$rc" -ne 0 ] && [ ! -e "$FAKE_CRON" ] || { echo "  install with no bus, cron forced: added a cron entry"; fails=$((fails+1)); }
# after such a removal the unit files are gone and the timer may still be loaded: the same shell remembers it
LEFT="may still be loaded"
left_loaded() { installed; down; manager; run "$BOTH" tl_remove; }
left_loaded; run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
[ "$rc" -ne 0 ] && [ ! -e "$FAKE_CRON" ] || { echo "  install after a removal with no bus: exit $rc, or a cron entry beside the loaded timer"; fails=$((fails+1)); }
contains "install after a removal with no bus: says to use their own login" "own login" "$out"
run "$BOTH" tl_remove; check "second remove with no bus: exit" "$EXIT_NOT_OK" "$rc"
contains "second remove with no bus: the command to run" "$STOP" "$out"; lacks "second remove with no bus: not 'nothing'" "nothing to remove" "$out"
# from their own login the next remove or install stops that timer, and then it is forgotten
rm -f "$FAKE_SD_DOWN"; run "$BOTH" tl_remove; check "remove from their own login: exit" 0 "$rc"
[ ! -e "$FAKE_SD_ACTIVE" ] || { echo "  remove from their own login: the timer is still active"; fails=$((fails+1)); }
down; run "$BOTH" tl_remove; check "remove once it is stopped: exit" 0 "$rc"; lacks "remove once it is stopped: no command to run" "$LEFT" "$out"
left_loaded; rm -f "$FAKE_SD_DOWN"; : >"$FAKE_SD_LOG"; run "$BOTH" tl_install "$PROG" "$SHORT_INTERVAL" "$LOG" "$JOBPATH"
check "install from their own login: exit" 0 "$rc"
eq "install from their own login: the old timer is stopped before the new one starts" "--user stop $LABEL.timer
--user daemon-reload
--user enable --now $LABEL.timer" "$(/usr/bin/grep -v show-environment "$FAKE_SD_LOG")"
# the user manager ended, and the timer with it
left_loaded; rm -rf "$AGENT_KIT_SYSTEMD_RUNTIME_DIR/systemd"; run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
check "install after the manager ended: cron" 0 "$rc"; contains "install after the manager ended: the entry" "$LABEL" "$(/bin/cat "$FAKE_CRON")"
# with no systemd timer there, a running manager changes nothing: cron installs and removes
reset; down; manager; run "$BOTH" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"; check "no timer file, manager running: cron install" 0 "$rc"
run "$BOTH" tl_remove; check "no timer file, manager running: cron remove" 0 "$rc"

# --- neither -------------------------------------------------------------------------------------------------------------
reset; run "$NEITHER" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
check "neither: install exit" "$EXIT_NO_SCHEDULER" "$rc"; contains "neither: says what to install" "cron" "$out"; contains "neither: systemd too" "systemd" "$out"
run "$NEITHER" tl_remove; check "neither: remove exit" 0 "$rc"
run "$NEITHER" tl_status; check "neither: status exit" "$EXIT_NOT_OK" "$rc"
run "$NEITHER" tl_program; eq "neither: no program" "" "$out"
# systemd present but giving no answer, and no crontab
reset
mkdir -p "$tmp/sdonly"; ln -sf "$tmp/fakebin/systemctl" "$tmp/sdonly/systemctl"; down
run "$tmp/sdonly:$tmp/tools" tl_install "$PROG" "$INTERVAL" "$LOG" "$JOBPATH"
check "systemd without a session, no crontab: exit" "$EXIT_NO_SCHEDULER" "$rc"; contains "systemd without a session: says what to do" "cron" "$out"

[ "$fails" = 0 ] && echo "timer-linux: all tests pass"
exit "$fails"
