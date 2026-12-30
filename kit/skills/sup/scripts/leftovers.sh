#!/usr/bin/env bash
# List processes that may be stuck or left over. Read-only: it never stops anything.
#
#   leftovers.sh [ROOT]
#
# running: shells this Claude Code session's agents started (Bash tool calls,
#   background tasks, subagents' commands) that are still running. The age is
#   the shell's, so a wait loop shows how long it has looped, and the command is
#   the one the agent gave (the shell-snapshot preamble is cut off). The shell
#   running this script is left out.
# inside: each process running inside a running shell, listed under it
#   (short-lived ones, like a loop's sleep, change from run to run).
# orphan: processes whose parent died (parent PID 1) and whose working folder
#   is inside ROOT or one of its git worktrees: previews, dev servers and
#   scripts left behind by an earlier session or a finished subagent.
#
# ROOT defaults to the main worktree of the current git repo, else $PWD.
# SUP_SESSION_PID overrides the Claude Code process (found by walking up from
# this script). Output: one line per process,
#   kind<TAB>pid<TAB>age<TAB>cpu%<TAB>ports<TAB>command
# or "none" when nothing is found. Exit 0 either way.
set -u

readonly EXIT_USAGE=2
readonly INIT_PID=1
readonly FIELDS_BEFORE_COMMAND=5
readonly LSOF_VALUE_START=2
readonly SNAPSHOT_MARKER="eval '"
readonly KIND_RUNNING=running
readonly KIND_INSIDE=inside
readonly KIND_ORPHAN=orphan
readonly NOTHING_FOUND=none

root="${1:-}"
if [ -z "$root" ]; then
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  if [ -n "$common" ]; then root="$(dirname "$common")"; else root="$PWD"; fi
fi
root="$(cd "$root" 2>/dev/null && pwd -P)" || { echo "leftovers: no such folder" >&2; exit "$EXIT_USAGE"; }

# Folders that count as the project: ROOT and every worktree of its repo.
roots="$root"
while IFS= read -r wt; do
  [ -n "$wt" ] && roots="$roots"$'\n'"$(cd "$wt" 2>/dev/null && pwd -P || echo "$wt")"
done < <(git -C "$root" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')

snapshot="$(ps -axo pid=,ppid=,etime=,%cpu=,command= 2>/dev/null)"
parent_of() { printf '%s\n' "$snapshot" | awk -v p="$1" '$1==p {print $2; exit}'; }

# Find the Claude Code process and the shell under it that runs this script.
session="${SUP_SESSION_PID:-}"
own_top=""
p=$$
while [ -n "$p" ] && [ "$p" -gt "$INIT_PID" ]; do
  pp="$(parent_of "$p")"
  [ -z "$pp" ] && break
  if [ -n "$session" ] && [ "$pp" = "$session" ]; then own_top="$p"; break; fi
  if [ -z "$session" ] && ps -o comm= -p "$pp" 2>/dev/null | command -p grep -Eq '(^|/)claude$'; then
    session="$pp"; own_top="$p"; break
  fi
  p="$pp"
done

ports_of() {
  lsof -nP -a -p "$1" -iTCP -sTCP:LISTEN -Fn 2>/dev/null | sed -n 's/^n.*://p' | sort -u | paste -sd, -
}

emit() { # kind pid
  line="$(printf '%s\n' "$snapshot" | awk -v p="$2" '$1==p')"
  [ -z "$line" ] && return
  # shellcheck disable=SC2086
  set -- "$1" $line
  kind="$1" pid="$2" age="$4" cpu="$5"
  shift "$FIELDS_BEFORE_COMMAND"
  cmd="$*"
  # An agent shell's command starts with the snapshot preamble; show what the agent asked for.
  case "$cmd" in *shell-snapshots/*"$SNAPSHOT_MARKER"*) cmd="${cmd#*"$SNAPSHOT_MARKER"}" ;; esac
  ports="$(ports_of "$pid")"
  printf '%s\t%s\t%s\t%s\t%s\t%.140s\n' "$kind" "$pid" "$age" "$cpu" "${ports:--}" "$cmd"
}

descendants() { # pid -> its descendants, depth first
  for c in $(printf '%s\n' "$snapshot" | awk -v p="$1" '$2==p {print $1}'); do
    echo "$c"; descendants "$c"
  done
}

scan() {
if [ -n "$session" ]; then
  # Agent shells are the session's children started from a shell snapshot.
  # MCP servers and other harness children are not agent work.
  for top in $(printf '%s\n' "$snapshot" | awk -v s="$session" '$2==s && /shell-snapshots\// {print $1}'); do
    [ "$top" = "$own_top" ] && continue
    emit "$KIND_RUNNING" "$top"
    for k in $(descendants "$top"); do emit "$KIND_INSIDE" "$k"; done
  done
fi

# Orphans: parent PID 1, owned by this user, working folder inside a project root.
command -v lsof >/dev/null 2>&1 || echo "leftovers: lsof is not installed, so orphans and ports are not listed" >&2
lsof -a -u "$(id -u)" -d cwd -Fpn 2>/dev/null | awk -v from="$LSOF_VALUE_START" '
  /^p/ {pid=substr($0,from)} /^n/ {print pid "\t" substr($0,from)}' |
while IFS=$'\t' read -r pid cwd; do
  [ "$(parent_of "$pid")" = "$INIT_PID" ] || continue
  while IFS= read -r r; do
    case "$cwd/" in "$r"/*) emit "$KIND_ORPHAN" "$pid"; break ;; esac
  done <<<"$roots"
done | sort -u
}

out="$(scan)"
if [ -n "$out" ]; then printf '%s\n' "$out"; else echo "$NOTHING_FOUND"; fi
exit 0
