# shellcheck shell=bash
# shellcheck disable=SC2034 # the suites read these
# What the find-accounts suites share: one download with two releases, a PATH without the real tools, and the helpers that
# make a HOME, read the list on a terminal and read the printed commands. Source it first.
# shellcheck source=tests/lib/dist.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/dist.sh"

readonly V_OLD=v9.0.0 V_NEW=v9.0.1
readonly TOKEN=hidden-login-text SESSION=old-session-text OWN_RULE=my-own-rule-text OWN_VALUE=my-own-setting
readonly HINT="agent-kit add" NONE_YET="no accounts yet" LIST_DRAWN="esc quit" CHOOSE_TITLE="Choose an account"
readonly MOVE_QUESTION="Move it" NEW_ACCOUNT="new account" HINT_NAME=fromhint ADD_END_TENTHS=6000
readonly TOOL_STUBS="claude codex agy grok" LAST_LINES=6 NEWLINE=$'\n'
# shellcheck disable=SC2088  # the tilde is the text a row shows
readonly TILDE="~"
# The parts that say what is connected and what is not. ROW_WIDTH is the name column of the list of accounts.
readonly ROW_WIDTH=22 CONNECTED="Connected:" UNCONNECTED="Not connected:" OLD_TEXT="Settings folders not in your accounts"
readonly CONNECT_HINT="To connect one: agent-kit add. To hide one: agent-kit ignore FOLDER" UNKNOWN_WORD="no account named"

setup_home
copy_checkout "$tmp/dist"
gitc -C "$tmp/dist" tag "$V_OLD"
echo second >"$tmp/dist/kit/second.txt"
git -C "$tmp/dist" add -A; gitc -C "$tmp/dist" commit -qm second; gitc -C "$tmp/dist" tag "$V_NEW"
git clone -q --bare "$tmp/dist" "$tmp/origin.git"

# This machine may have the real tools on PATH. A folder that holds one is replaced by links to everything else in it.
clean_path=""
mirrors=0
IFS=: read -r -a path_dirs <<<"${PATH#"$tmp/stubs:"}"
for dir in "${path_dirs[@]}"; do
  holds=""
  for tool in $TOOL_STUBS; do [ ! -e "$dir/$tool" ] || holds=1; done
  if [ -n "$holds" ]; then
    mirrors=$((mirrors + 1)); mirror="$tmp/path$mirrors"; mkdir -p "$mirror"
    for entry in "$dir"/*; do
      case " $TOOL_STUBS " in *" ${entry##*/} "*) ;; *) ln -s "$entry" "$mirror/${entry##*/}" ;; esac
    done
    dir="$mirror"
  fi
  clean_path="$clean_path${clean_path:+:}$dir"
done

# new_home LABEL LEAF TOOL...: a fresh HOME named LEAF with the download in it, and only these tools installed.
new_home() {
  local label="$1" leaf="$2" tool variable; shift 2
  home="$tmp/$label/$leaf"; stubs="$tmp/$label/stubs"
  mkdir -p "$home" "$stubs"
  export HOME="$home"
  for tool in "$@"; do
    case "$tool" in claude) variable=CLAUDE_CONFIG_DIR ;; codex) variable=CODEX_HOME ;; grok) variable=GROK_HOME ;; *) variable=NONE ;; esac
    printf '#!/bin/sh\necho "STUB %s %s=${%s-unset} args=$*"\n' "$tool" "$variable" "$variable" >"$stubs/$tool"
    chmod +x "$stubs/$tool"
  done
  export PATH="$stubs:$clean_path"
  unset AGENT_KIT_TOOLS CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME
  source_dir="$home/.local/share/agent-kit/source"
  accounts_file="$home/.config/agent-kit/accounts.tsv"
  mkdir -p "$(dirname "$source_dir")"
  git clone -q "$tmp/origin.git" "$source_dir"
}

# Runs a command without a controlling terminal, so a suite started from a terminal gets no question either.
detached() {
  perl -e 'use POSIX; my $s = shift; my $p = fork; defined $p or die;
    if (!$p) { POSIX::setsid(); alarm $s; exec @ARGV; die } waitpid $p, 0; exit(($? & 127) ? 1 : $? >> 8)' "$COMMAND_SECONDS" "$@"
}
kit() { (cd "$tmp/proj" && detached bash "$source_dir/agent-kit" "$@" </dev/null 2>&1); }

put_file() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" >"$1"; }
login() { put_file "$1" "{\"token\":\"$TOKEN\"}"; }
session() { put_file "$1" "{\"text\":\"$SESSION\"}"; }
claude_settings() { put_file "$1" "{\"env\":{\"OWN_KEY\":\"$OWN_VALUE\"}}"; }
# kit_before FOLDER FLAGS...: the older release of the kit, installed in a Claude Code folder.
kit_before() {
  local folder="$1"; shift
  mkdir -p "$folder"
  { "$source_dir/kit/bin/install" --target claude --profile "$folder" "$@" &&
    "$source_dir/kit/bin/update" --target claude --profile "$folder" --tag "$V_OLD"; } >"$tmp/fixture.log" 2>&1 ||
    { cat "$tmp/fixture.log"; fail "fixture: the older kit did not install into $folder"; finish; }
}
# The whole HOME except the download, which a run may refresh.
home_state() { snapshot "$home" | grep -v -e '\./\.local/share/agent-kit/source' -e '\./\.local/state'; }
files_of() { local f; for f in "$@"; do cksum "$f" 2>&1; done; }
account_names() { [ ! -f "$accounts_file" ] || cut -f1 "$accounts_file" | LC_ALL=C sort | tr '\n' ' '; }
# has_account LABEL NAME TOOL FOLDER: the folder is recorded as it was, not moved or resolved.
has_account() {
  local want; want="$(printf '%s\t%s\t%s' "$2" "$3" "$4")"
  grep -qxF -- "$want" "$accounts_file" 2>/dev/null || fail "$1: no account '$want'; have: $(cat "$accounts_file" 2>/dev/null)"
}

# --- reading the list ------------------------------------------------------------------------------------------------
plain() { perl -pe 's/\e\[[0-9;?]*[A-Za-z]//g'; }
# The rows of the list as first drawn, one per line. Sets rows.
read_rows() { rows="$(plain <<<"$1" | awk -v end="$LIST_DRAWN" 'index($0, end) { exit } /\[[x ]\] /')"; }
# A name or folder as a whole word, so claude-work is not found in ~/.claude-work or claude-workshop.
word_re() { printf '(^|[^A-Za-z0-9/_.-])%s($|[^A-Za-z0-9/_.-])' "${1//./[.]}"; }
rows_named() { grep -E -- "$(word_re "$1")" <<<"$rows"; }
row_count() { if [ -z "$rows" ]; then echo 0; else grep -c . <<<"$rows"; fi; }
# expect_row LABEL NAME TOOL-LABEL FOLDER-AS-SHOWN
expect_row() {
  local found; found="$(rows_named "$2")"
  if [ -z "$found" ] || [ "$(grep -c . <<<"$found")" != 1 ]; then fail "$1: not one row for $2 in: ${rows:-no list}"; return; fi
  contains "$1: the row of $2 names the tool" "$3" "$found"
  grep -qE -- "$(word_re "$4")" <<<"$found" || fail "$1: the row of $2 does not show $4: $found"
}
no_row() { [ -z "$(rows_named "$2")" ] || fail "$1: a row for $2: $(rows_named "$2")"; }

# list_and_leave COMMAND...: opens it, reads the list and presses Esc. Sets picked and rows.
list_and_leave() {
  pick_open "$@"; pick_wait "$LIST_DRAWN"; pick_keys '\033'; pick_close
  read_rows "$picked"
}
# tick NAME...: on an open list, leaves exactly these rows ticked. It does not press Enter.
tick() {
  local all i count cursor=0 want have name row found="" keys=""
  pick_wait "$LIST_DRAWN"
  read_rows "$(tr -d '\r' <"$tmp/pick.out")"
  count="$(row_count)"
  all=()
  while IFS= read -r row; do all+=("$row"); done <<<"$rows"
  for ((i = 0; i < count; i++)); do case "${all[i]}" in *❯*) cursor="$i" ;; esac; done
  # Without any of the rows Enter could not end the list: leave it, so the run fails at once.
  for name in "$@"; do [ -z "$(rows_named "$name")" ] || found=1; done
  [ -n "$found" ] || [ $# -eq 0 ] || { fail "no list with any of: $*"; pick_keys '\033'; return; }
  for ((i = 0; i < count; i++)); do
    row="${all[(cursor + i) % count]}"
    want=" "; for name in "$@"; do ! grep -qE -- "$(word_re "$name")" <<<"$row" || want=x; done
    have=" "; case "$row" in *"[x]"*) have=x ;; esac
    [ "$want" = "$have" ] || keys="$keys "
    keys="${keys}j"
  done
  pick_keys "$keys"
}

# --- reading the printed commands ------------------------------------------------------------------------------------
# find_command TEXT TOOL FOLDER: the printed `agent-kit add` for this folder. Sets cmd_name and cmd_args.
find_command() {
  local text="$1" tool="$2" wanted="$3" line folder
  while IFS= read -r line; do
    line="${line#*"$HINT "}"
    eval "set -- $line" 2>/dev/null || continue
    case "${1:-}" in "$tool"-*) ;; *) continue ;; esac
    cmd_name="$1"; cmd_args=("$@"); folder="$HOME/.$1"
    while [ $# -gt 0 ]; do [ "$1" != --folder ] || folder="${2:-}"; shift; done
    [ ! "$folder" -ef "$wanted" ] || return 0
  done < <(plain <<<"$text" | grep -E "$HINT $tool-[A-Za-z0-9-]+")
  cmd_name="" cmd_args=()
  return 1
}
# The lines that point to `agent-kit add`; empty without one.
waiting_line() { plain <<<"$1" | grep -F "$HINT"; }

# --- reading what is not connected -----------------------------------------------------------------------------------
list_line() { printf '%-*s %s' "$ROW_WIDTH" "$1" "$2"; }
has_line() { grep -qxF -- "$2" <<<"$(plain <<<"$3")" || fail "$1: no line '$2' in: $3"; }
# not_connected_line FOLDER...: the line a bare `agent-kit` prints before the list.
not_connected_line() {
  local folders="$1" folder; shift
  for folder in "$@"; do folders="$folders, $folder"; done
  printf '%s %s. %s' "$UNCONNECTED" "$folders" "$CONNECT_HINT"
}
# expect_unconnected LABEL OUTPUT FOLDER TOOL-LABEL...: the "Not connected" part of `agent-kit accounts`.
expect_unconnected() {
  local label="$1" text="$2"; shift 2
  has_line "$label" "$UNCONNECTED" "$text"
  while [ $# -gt 0 ]; do has_line "$label" "$(list_line "$1" "$2")" "$text"; shift 2; done
  has_line "$label" "$CONNECT_HINT" "$text"
  lacks "$label: the old text" "$OLD_TEXT" "$text"
}

interactive=""
if has_pty; then interactive=1; else incomplete "every test on a terminal: no script(1) that gives one here"; fi
