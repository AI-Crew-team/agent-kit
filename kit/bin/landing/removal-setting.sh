# shellcheck shell=bash
# How the machine settings decide whether finished worktrees are removed. Sourced, never run. bash 3.2. Needs jq.
# sweep and the session-sweep hook both source it, so they read the setting one way.
#   wt_settings_file          prints the machine settings file ($AGENT_KIT_SETTINGS, else ~/.config/agent-kit/settings.json).
#   wt_removal_allowed NAME   exit 0 when the settings let a scan remove finished worktrees: no file, no key or "all". "none"
#                             is exit 1; a file that cannot be read as a JSON object, or another value, is exit 1 with one
#                             line on stderr that starts with NAME.
readonly WT_SETTINGS_SUBDIR=.config/agent-kit/settings.json
readonly WT_SETTING_KEY=remove_finished_worktrees
readonly WT_REMOVE_ALL='"all"' WT_REMOVE_NONE='"none"'   # as JSON

wt_settings_file() { echo "${AGENT_KIT_SETTINGS:-$HOME/$WT_SETTINGS_SUBDIR}"; }

# wt_removal_allowed NAME: see the header.
wt_removal_allowed() {
  local f value
  f="$(wt_settings_file)"
  [ -e "$f" ] || [ -L "$f" ] || return 0
  value="$(jq -c --arg k "$WT_SETTING_KEY" --argjson all "$WT_REMOVE_ALL" 'if type != "object" then error else (if has($k) then .[$k] else $all end) end' "$f" 2>/dev/null)" || value=""
  case "$value" in
    "$WT_REMOVE_ALL") return 0 ;;
    "$WT_REMOVE_NONE") ;;
    "") echo "$1: cannot read $f as a JSON object; finished worktrees stay" >&2 ;;
    *) echo "$1: $f: $WT_SETTING_KEY is $value, not $WT_REMOVE_ALL or $WT_REMOVE_NONE; finished worktrees stay" >&2 ;;
  esac
  return 1
}
