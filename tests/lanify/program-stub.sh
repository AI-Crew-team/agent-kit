# shellcheck shell=bash
# shellcheck disable=SC2034  # the constants and lp_state are read by the suites that source this file
# A stand-in for the Lanify connector's program (~/.local/bin/lanify) and for curl, for the suites of the session question and
# its reminder. Source it after lib.sh, with HOME set to a temp folder. No server, and never the real program.
#   lanify_program_start DIR       DIR holds this stand-in's state; its curl is put first on PATH.
#   lanify_program_install MODE    writes $HOME/.local/bin/lanify, playing MODE.
#   lanify_program_mode MODE       changes what the installed program plays.
# Modes: off (v0.5.0, the folder is off, and `on` exits 0 and leaves it off), links (v0.5.0, off until `on KEY`), other (on for
# another project), renamed (off until `on KEY`, then on under the project's present key),
# noproject (on, no project), unreadable (the folder list cannot be read), garbage (no JSON), old (a connector
# before v0.5.0: only a bare `on`), hang (answers nothing).
# $lp_state/calls has one line for each call: the folder, a tab, the arguments. $lp_state/curl.log has one line for each curl.
# While $lp_state/curl-fails is there, curl fails.
readonly LP_PROGRAM_REL=.local/bin/lanify
readonly LP_CONNECT_ARGS="-fsSL https://lanify.app/connect.sh"
readonly LP_CURL_SAYS="Connected to Lanify."
readonly LP_MS_PER_SECOND=1000
readonly LP_WARM_UP=warm-up   # with this argument the stand-in ends at once and logs nothing

lanify_program_start() {
  lp_state="$1"; mkdir -p "$lp_state/bin"; : >"$lp_state/calls"; : >"$lp_state/curl.log"; : >"$lp_state/linked"
  { printf '#!/bin/sh\n[ "${1-}" != %s ] || exit 0\nstate="%s"\n' "$LP_WARM_UP" "$lp_state"
    cat <<'PROGRAM'
here="$(pwd -P)"
printf '%s\t%s\n' "$here" "$*" >>"$state/calls"
mode="$(cat "$state/mode")"
usage() { echo 'Usage: lanify on | off | status' >&2; exit 2; }
case "$mode" in
  hang) sleep 30; exit 0 ;;
  old) case "$*" in on) echo 'Lanify is on for this folder.'; exit 0 ;; *) usage ;; esac ;;
esac
case "$*" in
  'folder --json')
    case "$mode" in
      unreadable) echo 'Lanify cannot read its folder list.' >&2; exit 1 ;;
      garbage) echo 'not the answer' ;;
      other) echo '{"on":true,"project":{"id":"project-2","key":"OTH"}}' ;;
      noproject) echo '{"on":true,"project":null}' ;;
      *) key=LAN; [ "$mode" != renamed ] || key=NEW
         if grep -qxF "$here" "$state/linked"; then echo '{"on":true,"project":{"id":"project-1","key":"'"$key"'"}}'
         else echo '{"on":false,"project":null}'; fi ;;
    esac ;;
  on | 'on '*)
    if [ "$mode" = links ] || [ "$mode" = renamed ]; then echo "$here" >>"$state/linked"; echo 'Lanify is on for this folder.'
    else echo 'Lanify has no token yet. Run the connect command from Lanify again on this computer.'; fi ;;
  *) usage ;;
esac
PROGRAM
  } >"$lp_state/program"
  { printf '#!/bin/sh\nstate="%s"\nsays="%s"\n' "$lp_state" "$LP_CURL_SAYS"
    cat <<'CURL'
printf '%s\n' "$*" >>"$state/curl.log"
[ ! -e "$state/curl-fails" ] || exit 22
printf 'mkdir -p "$HOME/.local/bin" && cp "%s" "$HOME/.local/bin/lanify" && chmod +x "$HOME/.local/bin/lanify"\n' "$state/program"
printf 'echo "%s"\n' "$says"
CURL
  } >"$lp_state/bin/curl"
  chmod +x "$lp_state/program" "$lp_state/bin/curl"
  export PATH="$lp_state/bin:$PATH"
}

lanify_program_mode() { printf '%s\n' "$1" >"$lp_state/mode"; }

lanify_program_install() {
  lanify_program_mode "$1"
  mkdir -p "$(dirname "$HOME/$LP_PROGRAM_REL")"; cp "$lp_state/program" "$HOME/$LP_PROGRAM_REL"; chmod +x "$HOME/$LP_PROGRAM_REL"
  # macOS checks a new program at its first start, which can take longer than the second the kit waits for an answer.
  "$HOME/$LP_PROGRAM_REL" "$LP_WARM_UP"
}

lanify_program_remove() { rm -f "$HOME/$LP_PROGRAM_REL"; }

# lanify_program_count ARGUMENTS: how many calls had exactly these arguments
lanify_program_count() { awk -F '\t' -v a="$1" '$2 == a { n++ } END { print n + 0 }' "$lp_state/calls"; }
# every call that turns a folder on, with a key or without, one per line
lanify_program_ons() { awk -F '\t' '$2 == "on" || $2 ~ /^on / { print $2 }' "$lp_state/calls"; }
lanify_program_curls() { wc -l <"$lp_state/curl.log" | tr -d ' '; }
lanify_program_forget() { : >"$lp_state/calls"; : >"$lp_state/curl.log"; : >"$lp_state/linked"; }
# Milliseconds since the epoch: bash 3.2 and BSD date have no finer clock than a second.
lanify_program_ms() { perl -MTime::HiRes=time -e 'printf "%.0f\n", time * shift' "$LP_MS_PER_SECOND"; }
