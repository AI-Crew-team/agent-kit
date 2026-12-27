# shellcheck shell=bash
# The keys of the machine settings file that update-check and doctor read. Sourced, never run. bash 3.2. Needs jq.
# The file is wt_settings_file's (landing/removal-setting.sh): $AGENT_KIT_SETTINGS, else ~/.config/agent-kit/settings.json.
# push_guard_off_in has its one reader in open-repos.pl, next to this file.
#   ms_notice_value   update_notice_after_days: a whole number (one more than the cap stands for every larger one), "bad"
#                     for another value, nothing for no key or a file that cannot be read as a JSON object.
# shellcheck source=landing/removal-setting.sh
. "$(dirname "${BASH_SOURCE[0]}")/landing/removal-setting.sh" || return 1

# shellcheck disable=SC2034  # doctor reads it
readonly MS_OPEN_KEY=push_guard_off_in
readonly MS_DAYS_KEY=update_notice_after_days
readonly MS_CAP_DAYS=14

ms_notice_value() {
  jq -r --arg k "$MS_DAYS_KEY" --argjson over "$((MS_CAP_DAYS + 1))" 'if type == "object" and has($k) then .[$k]
    | if type == "number" and . >= 0 and . == floor then [., $over] | min | floor else "bad" end else empty end' \
    "$(wt_settings_file)" 2>/dev/null
}
