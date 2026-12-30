# shellcheck shell=bash
# How the machine settings decide whether a scan may remove things by itself. Sourced, never run. bash 3.2. Needs jq.
# sweep, task-files and the session-sweep hook source it, so each setting is read one way.
#   wt_settings_file          prints the machine settings file ($AGENT_KIT_SETTINGS, else ~/.config/agent-kit/settings.json).
#   wt_removal_allowed NAME   exit 0 when the settings let a scan remove finished worktrees: no file, no key or "all". "none"
#                             is exit 1; a file that cannot be read as a JSON object, or another value, is exit 1 with one
#                             line on stderr that starts with NAME.
#   machine_setting_allows KEY NAME KEPT
#                             the same for any KEY, with KEPT as what the line on stderr says stays. task-files asks it
#                             for `clean_task_files`, branch-cleanup.sh and the hook for `remove_merged_branches`.
readonly WT_SETTINGS_SUBDIR=.config/agent-kit/settings.json
readonly WT_SETTING_KEY=remove_finished_worktrees
# shellcheck disable=SC2034  # read by branch-cleanup.sh and the session-sweep hook
readonly BRANCH_SETTING_KEY=remove_merged_branches
# shellcheck disable=SC2034  # read by task-files
readonly TASK_SETTING_KEY=clean_task_files
readonly WT_REMOVE_ALL='"all"' WT_REMOVE_NONE='"none"'   # as JSON

wt_settings_file() { echo "${AGENT_KIT_SETTINGS:-$HOME/$WT_SETTINGS_SUBDIR}"; }

# wt_removal_allowed NAME: see the header.
wt_removal_allowed() { machine_setting_allows "$WT_SETTING_KEY" "$1" "finished worktrees stay"; }

# machine_setting_allows KEY NAME KEPT: see the header.
machine_setting_allows() {
  local f value
  f="$(wt_settings_file)"
  [ -e "$f" ] || [ -L "$f" ] || return 0
  value="$(jq -c --arg k "$1" --argjson all "$WT_REMOVE_ALL" 'if type != "object" then error else (if has($k) then .[$k] else $all end) end' "$f" 2>/dev/null)" || value=""
  case "$value" in
    "$WT_REMOVE_ALL") return 0 ;;
    "$WT_REMOVE_NONE") ;;
    "") echo "$2: cannot read $f as a JSON object; $3" >&2 ;;
    *) echo "$2: $f: $1 is $value, not $WT_REMOVE_ALL or $WT_REMOVE_NONE; $3" >&2 ;;
  esac
  return 1
}
