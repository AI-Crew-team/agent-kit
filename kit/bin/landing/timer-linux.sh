# shellcheck shell=bash
# timer-linux.sh: the auto-land timer on Linux. Sourced by kit/bin/landing/auto-land and kit/bin/install; it runs nothing itself.
# The Mac has a LaunchAgent (label local.agent-kit.auto-land); this is the same job, in one of two forms.
#   tl_install PROGRAM SECONDS LOG [PATH]   install the timer, replacing an earlier one of either form. PROGRAM is an absolute
#                                           path, LOG the file the job's stdout and stderr go to, PATH the job's PATH (default below).
#                                           Prints what it wrote; exit 2 when there is no scheduler, 1 on any other failure.
#   tl_remove                               remove the timer of either form; exit 0 also when there is nothing to remove. Exit 1
#                                           when the crontab cannot be read and no unit file was there, and when the unit files are
#                                           gone but the timer may still be loaded (see "A shell with no user bus").
#   tl_status                               prints whether the timer is there, loaded, and whether its program exists;
#                                           exit 0 only when loaded and the program exists, else 1.
#   tl_program                              prints the program path the installed timer runs (nothing when there is none), so that
#                                           uninstall can take out only the timer of its own profile.
# The forms
#   1. A systemd user timer, when `systemctl --user` answers: $AGENT_KIT_SYSTEMD_USER_DIR (default $XDG_CONFIG_HOME/systemd/user,
#      else ~/.config/systemd/user) gets local.agent-kit.auto-land.service and .timer, filled from kit/templates/systemd/. The
#      service runs the program through `/usr/bin/env --`: systemd refuses an executable path with a quote or a backslash and
#      does not expand $ there, but an argument may hold them;
#      then `systemctl --user daemon-reload` and `enable --now`. The first run comes one interval after the timer starts, and
#      later ones one interval after the last run ends, as a LaunchAgent's StartInterval does. AccuracySec is 1 s.
#   2. Otherwise a crontab entry: a comment line `# local.agent-kit.auto-land program=PATH` and the job line after it. Every other
#      line of the crontab stays as it was; the entry is found again by the comment line. The interval is rounded up to whole
#      minutes, and a crontab cannot say "every 7 minutes" across the hour, so then to the next step that divides an hour (1 2
#      3 4 5 6 10 12 15 20 30 60 minutes) or, above an hour, a step that divides a day (1 2 3 4 6 8 12 24 hours); never
#      more than a day. 7 minutes gives 10, 90 minutes gives 2 hours. A crontab that cannot be read is never overwritten. The line
#      after the comment line goes with it only when it is the job line for that PATH (not commented out, and it runs PATH into a
#      log as written here); any other line stays.
#   3. With neither, tl_install exits 2 and says what to install.
#   $AGENT_KIT_TIMER_BACKEND = systemd or cron forces a form; anything else or nothing picks as above. systemctl and crontab are
#   found on PATH, so a test puts fakes first.
# A shell with no user bus
#   From `su`, `sudo -u` or cron `systemctl --user` may not answer while the person's user manager runs on, with the timer loaded.
#   The manager counts as running when $AGENT_KIT_SYSTEMD_RUNTIME_DIR/systemd (default /run/user/<uid>/systemd) exists. Then
#   tl_remove still removes the wants link and the unit files, prints the one command that stops the loaded timer and exits 1,
#   and tl_install, when unit files or the wants link are there, changes nothing and exits 1, so no crontab entry is added
#   beside a running systemd timer. tl_remove also leaves the empty file $TL_LEFT_NAME in that runtime folder, because the unit
#   files are gone and nothing else says that the timer may still run: until it goes, install and remove from such a shell still
#   exit 1. The next install or remove that reaches the manager stops the timer and deletes the file; the system deletes the
#   folder when the person's manager ends, and the timer ends with it.
# Like the Mac job it runs only while the person's session is up. A systemd user timer stops when the last session of the user
# ends; to keep it going while logged out, run `loginctl enable-linger $USER` once. This file never does that. A crontab entry runs
# whenever the cron service runs.
# Paths with spaces, %, quotes, $, backslashes and non-ASCII letters work in both forms; a path with a line break is refused.
# The log is appended to by systemd (version 240 or later) and by the shell in the crontab line.
[ -z "${TL_LOADED:-}" ] || return 0
readonly TL_LOADED=1
readonly TL_LABEL=local.agent-kit.auto-land
TL_TEMPLATE_DIR="$(dirname "${BASH_SOURCE[0]}")/../../templates/systemd"
readonly TL_TEMPLATE_DIR
readonly TL_TEMPLATE_SERVICE=auto-land.service
readonly TL_TEMPLATE_TIMER=auto-land.timer
readonly TL_WANTS_SUBDIR=timers.target.wants   # where `enable` links the timer: the WantedBy= of its template
readonly TL_RUNTIME_VAR=AGENT_KIT_SYSTEMD_RUNTIME_DIR
readonly TL_RUNTIME_ROOT=/run/user
readonly TL_MANAGER_SUBDIR=systemd
readonly TL_LEFT_NAME="$TL_LABEL.left-loaded"
readonly TL_STOP_COMMAND="systemctl --user stop $TL_LABEL.timer"
readonly TL_BACKEND_VAR=AGENT_KIT_TIMER_BACKEND
readonly TL_BACKEND_SYSTEMD=systemd
readonly TL_BACKEND_CRON=cron
readonly TL_EXIT_FAILED=1
readonly TL_EXIT_NO_SCHEDULER=2
readonly TL_EXIT_NOTHING=3
readonly TL_CLEAR_FAILED=2
readonly TL_SECONDS_PER_MINUTE=60
readonly TL_MINUTES_PER_HOUR=60
readonly TL_HOURS_PER_DAY=24
readonly TL_MINUTE_STEPS="1 2 3 4 5 6 10 12 15 20 30 60"
readonly TL_HOUR_STEPS="1 2 3 4 6 8 12 24"
readonly TL_EXEC_PREFIX='ExecStart=/usr/bin/env -- "'
readonly TL_CRON_MARK="# $TL_LABEL program="
readonly TL_CRON_NONE_PATTERN="no crontab"
# What busybox (Alpine) says instead: the file of this user is not there. Any other reason not to open it is a failure.
readonly TL_CRON_NONE_START="crontab: can't open '" TL_CRON_NONE_END="': No such file or directory"
readonly TL_NEWLINE=$'\n'
readonly TL_BACKSLASH='\'
readonly TL_QUOTE="'"
readonly TL_QUOTE_ESCAPED="'\\''"
readonly TL_DOUBLE='"'
readonly TL_DEFAULT_PATH_TAIL=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

tl_say() { echo "timer: $*" >&2; }
tl_have() { command -v "$1" >/dev/null 2>&1; }
tl_dir() { echo "${AGENT_KIT_SYSTEMD_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user}"; }
tl_timer_file() { echo "$(tl_dir)/$TL_LABEL.timer"; }
tl_service_file() { echo "$(tl_dir)/$TL_LABEL.service"; }
tl_systemd_up() { tl_have systemctl && systemctl --user show-environment >/dev/null 2>&1; }
tl_default_path() { echo "$HOME/.local/bin:$TL_DEFAULT_PATH_TAIL"; }
tl_wants_link() { echo "$(tl_dir)/$TL_WANTS_SUBDIR/$TL_LABEL.timer"; }
tl_units_here() { [ -e "$(tl_timer_file)" ] || [ -e "$(tl_service_file)" ] || [ -L "$(tl_wants_link)" ]; }
# tl_manager_out_of_reach: a user manager runs that this shell cannot talk to.
tl_manager_out_of_reach() { [ -d "$(tl_runtime_dir)/$TL_MANAGER_SUBDIR" ] && ! tl_systemd_up; }
tl_runtime_dir() { echo "${!TL_RUNTIME_VAR:-$TL_RUNTIME_ROOT/$(id -u)}"; }
tl_left_file() { echo "$(tl_runtime_dir)/$TL_LEFT_NAME"; }
# tl_left_loaded: an earlier tl_remove took the unit files and could not stop the timer.
tl_left_loaded() { [ -e "$(tl_left_file)" ]; }
# tl_left_clear: stops the timer such a remove left loaded, when the manager can be reached, and forgets it.
tl_left_clear() {
  tl_left_loaded || return 0
  if tl_systemd_up; then systemctl --user stop "$TL_LABEL.timer" >/dev/null 2>&1 || true; fi
  rm -f "$(tl_left_file)"
}

# tl_replace TEXT KEY VALUE: TEXT with every KEY replaced by VALUE, as plain text (an `&` in VALUE stays an `&`).
tl_replace() {
  local text="$1" key="$2" value="$3" out=""
  while [[ "$text" == *"$key"* ]]; do out="$out${text%%"$key"*}$value"; text="${text#*"$key"}"; done
  printf '%s' "$out$text"
}
# tl_unit_quote VALUE EXPAND: VALUE as a unit file reads it between double quotes: \ and " escaped, % doubled (a specifier),
# and, when EXPAND is 1, $ doubled (an Exec line expands variables).
tl_unit_quote() {
  local v="$1"
  v="$(tl_replace "$v" "$TL_BACKSLASH" "$TL_BACKSLASH$TL_BACKSLASH")"
  v="$(tl_replace "$v" "$TL_DOUBLE" "$TL_BACKSLASH$TL_DOUBLE")"
  v="$(tl_replace "$v" % %%)"
  [ "${2:-0}" -eq 0 ] || v="$(tl_replace "$v" '$' '$$')"
  printf '%s' "$v"
}
# tl_unit_unquote VALUE: the reverse of tl_unit_quote for an Exec line.
tl_unit_unquote() {
  local s="$1" out="" c next i=0
  while [ "$i" -lt "${#s}" ]; do
    c="${s:i:1}"; next="${s:i+1:1}"
    case "$c$next" in
      "$TL_BACKSLASH$TL_BACKSLASH" | "$TL_BACKSLASH$TL_DOUBLE" | %% | '$$') out="$out$next"; i=$((i + 1)) ;;
      *) out="$out$c" ;;
    esac
    i=$((i + 1))
  done
  printf '%s' "$out"
}
# tl_shell_quote VALUE: VALUE as one word for sh, in single quotes.
tl_shell_quote() { printf "'%s'" "$(tl_replace "$1" "$TL_QUOTE" "$TL_QUOTE_ESCAPED")"; }

# tl_cron_spec SECONDS: the five time fields of the crontab line (see "The forms").
tl_cron_spec() {
  local minutes step
  minutes=$((($1 + TL_SECONDS_PER_MINUTE - 1) / TL_SECONDS_PER_MINUTE))
  if [ "$minutes" -le "$TL_MINUTES_PER_HOUR" ]; then
    for step in $TL_MINUTE_STEPS; do [ "$step" -ge "$minutes" ] && break; done
    case "$step" in 1) echo "* * * * *" ;; "$TL_MINUTES_PER_HOUR") echo "0 * * * *" ;; *) echo "*/$step * * * *" ;; esac
    return 0
  fi
  minutes=$((($minutes + TL_MINUTES_PER_HOUR - 1) / TL_MINUTES_PER_HOUR))
  [ "$minutes" -le "$TL_HOURS_PER_DAY" ] || minutes="$TL_HOURS_PER_DAY"
  for step in $TL_HOUR_STEPS; do [ "$step" -ge "$minutes" ] && break; done
  if [ "$step" -eq "$TL_HOURS_PER_DAY" ]; then echo "0 0 * * *"; else echo "0 */$step * * *"; fi
}

# tl_cron_read FILE: the user's crontab into FILE (empty when there is none); exit 1 when it cannot be read.
tl_cron_read() {
  local err rc
  err="$(LC_ALL=C crontab -l 2>&1 >"$1")"; rc=$?
  [ "$rc" -eq 0 ] && return 0
  case "$err" in *"$TL_CRON_NONE_PATTERN"*|"$TL_CRON_NONE_START"*"$TL_CRON_NONE_END") : >"$1"; return 0 ;; esac
  tl_say "cannot read the crontab: ${err%%"$TL_NEWLINE"*}"
  return 1
}
# tl_cron_job_part PROGRAM: the text that the job line of PROGRAM holds, as tl_install_cron writes it.
tl_cron_job_part() { tl_replace "$(tl_shell_quote "$1") >>" % "$TL_BACKSLASH%"; }
# tl_cron_is_job LINE PART: LINE is a job line of this file that holds PART.
tl_cron_is_job() {
  local body="${1#"${1%%[![:space:]]*}"}"   # cron skips leading blanks, so a `#` after them still comments the line out
  case "$body" in '#'*) return 1 ;; *" PATH='"*" $2"*) return 0 ;; esac
  return 1
}
# tl_cron_strip: stdin without each marker line and, when it follows one, the job line of that marker's program; every other
# byte as it was. Exit 1 when a line could not be written.
tl_cron_strip() {
  local line end part="" mine
  while :; do
    end="$TL_NEWLINE"
    if ! IFS= read -r line; then [ -n "$line" ] || break; end=""; fi
    mine="$part"; part=""
    [ -z "$mine" ] || ! tl_cron_is_job "$line" "$mine" || continue
    case "$line" in "$TL_CRON_MARK"*) part="$(tl_cron_job_part "${line#"$TL_CRON_MARK"}")"; continue ;; esac
    printf '%s%s' "$line" "$end" || return 1
  done
}
# tl_cron_runs: the crontab holds a marker line with its job line after it.
tl_cron_runs() {
  local line part="" mine
  while IFS= read -r line || [ -n "$line" ]; do
    mine="$part"; part=""
    [ -z "$mine" ] || ! tl_cron_is_job "$line" "$mine" || return 0
    case "$line" in "$TL_CRON_MARK"*) part="$(tl_cron_job_part "${line#"$TL_CRON_MARK"}")" ;; esac
  done < <(crontab -l 2>/dev/null)
  return 1
}
# tl_cron_has: the crontab holds the marker line (exit 0), a missing or unreadable crontab holds none.
tl_cron_has() {
  tl_have crontab || return 1
  crontab -l 2>/dev/null | M="$TL_CRON_MARK" awk 'index($0, ENVIRON["M"]) == 1 { found = 1 } END { exit !found }'
}
# tl_cron_clear: takes our entry out of the crontab; exit 0 when there was one, 1 when not, TL_CLEAR_FAILED when the crontab could not be written.
tl_cron_clear() {
  local cur new
  tl_cron_has || return 1
  cur="$(mktemp)" && new="$(mktemp)" || return "$TL_CLEAR_FAILED"
  if tl_cron_read "$cur" && tl_cron_strip <"$cur" >"$new" && crontab "$new"; then rm -f "$cur" "$new"; return 0; fi
  rm -f "$cur" "$new"; return "$TL_CLEAR_FAILED"
}
# tl_units_clear: stops and removes the unit files and the wants link; exit 0 when there were any, 3 when there were none, 1
# when one could not be removed. Failures to stop are not reported here: the files go anyway, and tl_remove says what is left.
tl_units_clear() {
  local found="$TL_EXIT_NOTHING" f
  if tl_units_here && tl_have systemctl; then systemctl --user disable --now "$TL_LABEL.timer" >/dev/null 2>&1 || true; found=0; fi
  for f in "$(tl_wants_link)" "$(tl_timer_file)" "$(tl_service_file)"; do
    if [ -e "$f" ] || [ -L "$f" ]; then rm -f "$f" || return "$TL_EXIT_FAILED"; found=0; fi
  done
  return "$found"
}

# tl_backend: prints the form to install: systemd or cron; exit 2 with a message when there is none.
tl_backend() {
  local want="${!TL_BACKEND_VAR:-}"
  if [ "$want" != "$TL_BACKEND_CRON" ] && tl_systemd_up; then echo "$TL_BACKEND_SYSTEMD"; return 0; fi
  if [ "$want" != "$TL_BACKEND_SYSTEMD" ] && tl_have crontab; then echo "$TL_BACKEND_CRON"; return 0; fi
  tl_say "no scheduler found: neither a systemd user session (systemctl --user) nor crontab. Install cron (apt install cron, dnf install cronie) or start a systemd user session, then run this again."
  return "$TL_EXIT_NO_SCHEDULER"
}

tl_install_systemd() {
  local prog="$1" interval="$2" log="$3" jobpath="$4" dir svc timer
  dir="$(tl_dir)"
  svc="$(/bin/cat "$TL_TEMPLATE_DIR/$TL_TEMPLATE_SERVICE")" && timer="$(/bin/cat "$TL_TEMPLATE_DIR/$TL_TEMPLATE_TIMER")" || { tl_say "cannot read the unit templates in $TL_TEMPLATE_DIR"; return "$TL_EXIT_FAILED"; }
  svc="$(tl_replace "$svc" '"@PROGRAM@"' "\"$(tl_unit_quote "$prog" 1)\"")"
  svc="$(tl_replace "$svc" '"PATH=@PATH@"' "\"PATH=$(tl_unit_quote "$jobpath" 0)\"")"
  svc="$(tl_replace "$svc" @LOG@ "$(tl_replace "$log" % %%)")"
  timer="$(tl_replace "$timer" @INTERVAL@ "$interval")"
  mkdir -p "$dir" "$(dirname "$log")" || { tl_say "cannot make the folders for the timer"; return "$TL_EXIT_FAILED"; }
  printf '%s\n' "$svc" >"$(tl_service_file)" && printf '%s\n' "$timer" >"$(tl_timer_file)" || { tl_say "cannot write the unit files in $dir"; return "$TL_EXIT_FAILED"; }
  systemctl --user daemon-reload || { tl_say "systemctl --user daemon-reload failed"; return "$TL_EXIT_FAILED"; }
  systemctl --user enable --now "$TL_LABEL.timer" || { tl_say "systemctl --user enable --now $TL_LABEL.timer failed"; return "$TL_EXIT_FAILED"; }
  echo "wrote $(tl_service_file)"; echo "wrote $(tl_timer_file)"; echo "loaded"
}
# tl_end_line FILE: ends the last line of FILE with a line break when it has none.
tl_end_line() { [ -z "$(tail -c 1 "$1")" ] || echo >>"$1"; }
tl_install_cron() {
  local prog="$1" interval="$2" log="$3" jobpath="$4" cur new line
  mkdir -p "$(dirname "$log")" || { tl_say "cannot make the folder for the log"; return "$TL_EXIT_FAILED"; }
  cur="$(mktemp)" && new="$(mktemp)" || { tl_say "cannot make a temp file"; return "$TL_EXIT_FAILED"; }
  line="$(tl_cron_spec "$interval") PATH=$(tl_shell_quote "$jobpath") $(tl_shell_quote "$prog") >>$(tl_shell_quote "$log") 2>&1"
  # in a crontab line an unescaped % ends the command
  line="$(tl_replace "$line" % "$TL_BACKSLASH%")"
  if tl_cron_read "$cur" && tl_cron_strip <"$cur" >"$new" && tl_end_line "$new" && printf '%s%s\n%s\n' "$TL_CRON_MARK" "$prog" "$line" >>"$new" && crontab "$new"; then
    rm -f "$cur" "$new"; echo "wrote a crontab entry: $line"; echo "loaded"; return 0
  fi
  rm -f "$cur" "$new"; tl_say "the crontab was not changed"; return "$TL_EXIT_FAILED"
}
tl_install() {
  local prog="$1" interval="$2" log="$3" jobpath="${4:-$(tl_default_path)}" backend rc
  case "$prog" in /*) ;; *) tl_say "the program must be an absolute path, not '$prog'"; return "$TL_EXIT_FAILED" ;; esac
  case "$interval" in '' | *[!0-9]* | 0 | 0[0-9]*) tl_say "the interval needs a positive whole number of seconds, not '$interval'"; return "$TL_EXIT_FAILED" ;; esac
  case "$prog$log$jobpath" in *"$TL_NEWLINE"*) tl_say "a path with a line break cannot go in a timer"; return "$TL_EXIT_FAILED" ;; esac
  if { tl_units_here || tl_left_loaded; } && tl_manager_out_of_reach; then
    tl_say "a systemd timer of $TL_LABEL is here or may still be loaded, and systemctl --user cannot be reached from this shell, so nothing was changed. Run this again from your own login."
    return "$TL_EXIT_FAILED"
  fi
  backend="$(tl_backend)" || { rc=$?; [ -z "$backend" ] || echo "$backend"; return "$rc"; }
  tl_left_clear
  tl_units_clear; [ $? -ne "$TL_EXIT_FAILED" ] || { tl_say "cannot remove the earlier unit files"; return "$TL_EXIT_FAILED"; }
  if tl_have crontab; then
    tl_cron_clear; [ $? -ne "$TL_CLEAR_FAILED" ] || { tl_say "cannot take the earlier crontab entry out"; return "$TL_EXIT_FAILED"; }
  fi
  if [ "$backend" = "$TL_BACKEND_SYSTEMD" ]; then tl_install_systemd "$prog" "$interval" "$log" "$jobpath"
  else tl_install_cron "$prog" "$interval" "$log" "$jobpath"; fi
}

tl_remove() {
  local did=0 rc loaded=0 cur
  if { tl_units_here || tl_left_loaded; } && tl_manager_out_of_reach; then loaded=1; fi
  if tl_units_here; then
    tl_units_clear; [ $? -ne "$TL_EXIT_FAILED" ] || { tl_say "cannot remove the unit files"; return "$TL_EXIT_FAILED"; }
    echo "removed $(tl_timer_file)"; did=1
    if tl_have systemctl; then systemctl --user daemon-reload >/dev/null 2>&1 || true; fi
  fi
  if [ "$loaded" -eq 1 ]; then   # said before the crontab part, so that a failure there cannot swallow it
    { : >"$(tl_left_file)"; } 2>/dev/null || true
    tl_say "the timer may still be loaded: systemctl --user cannot be reached from this shell. Run this from your own login: $TL_STOP_COMMAND"
  elif tl_left_loaded; then
    tl_left_clear; echo "stopped the timer that an earlier removal left loaded"; did=1
  fi
  if tl_have crontab; then
    tl_cron_clear; rc=$?
    case "$rc" in 0) echo "removed the crontab entry of $TL_LABEL"; did=1 ;; "$TL_CLEAR_FAILED") tl_say "cannot take the crontab entry out"; return "$TL_EXIT_FAILED" ;; esac
    if [ "$did" -eq 0 ]; then   # "nothing to remove" may be said only of a crontab that was read
      cur="$(mktemp)" || { tl_say "cannot make a temp file"; return "$TL_EXIT_FAILED"; }
      tl_cron_read "$cur"; rc=$?; rm -f "$cur"
      [ "$rc" -eq 0 ] || return "$TL_EXIT_FAILED"
    fi
  fi
  [ "$did" -eq 1 ] || [ "$loaded" -eq 1 ] || echo "nothing to remove: no unit file for $TL_LABEL and no crontab entry"
  [ "$loaded" -eq 0 ] || return "$TL_EXIT_FAILED"
  return 0
}

# tl_program: the program the installed timer runs.
tl_program() {
  local line
  if [ -f "$(tl_service_file)" ]; then
    while IFS= read -r line; do
      case "$line" in "$TL_EXEC_PREFIX"*'"') line="${line#"$TL_EXEC_PREFIX"}"; tl_unit_unquote "${line%\"}"; return 0 ;; esac
    done <"$(tl_service_file)"
    return 0
  fi
  tl_have crontab || return 0
  crontab -l 2>/dev/null | while IFS= read -r line; do
    case "$line" in "$TL_CRON_MARK"*) printf '%s' "${line#"$TL_CRON_MARK"}"; break ;; esac
  done
}

tl_status() {
  local prog ok=1 where
  if [ -e "$(tl_timer_file)" ]; then where=systemd; elif tl_cron_has; then where=cron; else where=none; fi
  case "$where" in
    systemd) echo "job file: $(tl_timer_file) (exists)" ;;
    cron) echo "job file: crontab entry of $TL_LABEL (exists)" ;;
    *) echo "job file: $(tl_timer_file) (missing)" ;;
  esac
  prog="$(tl_program)"
  if [ -n "$prog" ] && [ -e "$prog" ]; then echo "program: $prog (exists)"; else echo "program: ${prog:-none} (missing)"; ok=0; fi
  case "$where" in
    systemd) if tl_have systemctl && systemctl --user is-active --quiet "$TL_LABEL.timer" 2>/dev/null; then echo "systemd: $TL_LABEL.timer active"
      else echo "systemd: $TL_LABEL.timer not active"; ok=0; fi ;;
    cron) if tl_cron_runs; then echo "cron: the entry of $TL_LABEL is in the crontab"
      else echo "cron: the crontab has the comment line of $TL_LABEL and no job line"; ok=0; fi ;;
    *) echo "systemd: $TL_LABEL.timer not active; cron: no entry"; ok=0 ;;
  esac
  [ "$ok" -eq 1 ]
}
