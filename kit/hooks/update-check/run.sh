#!/usr/bin/env bash
# update-check: at session start, say in one block when the profile's kit is out of date or the session's
# project misses a manual step from a release. Prints nothing when all is well.
# Registered on SessionStart. The profile is $CLAUDE_CONFIG_DIR (default ~/.claude); its manifest says where the
# kit came from.
#
# A profile installed from a git checkout (the starter clone):
#   - the checkout's HEAD is not the commit the manifest recorded: pulled, install not rerun.
#   - origin's HEAD is a commit the checkout lacks: an update was not pulled.
# A profile installed from a release copy (kit/bin/update):
#   - the manifest's `source` checkout has a newer v* tag than the installed release, or origin does.
#     Release candidates count only when the installed release is one.
# update_notice_after_days in the machine settings file (kit/bin/machine-settings.sh) holds the newer-version line until
# the newest version (the newest tag, or origin's HEAD commit) has been known here that many days without a newer one,
# and never longer than 14 days after the first missed one. The record is per profile in the state file below. Every
# other line shows at once.
# Origin is asked at most once a day per checkout, with a 2-second limit; offline, the hook says nothing about it.
# The answer is kept in $AGENT_KIT_UPDATE_CHECK_STATE (default ~/.local/state/agent-kit/update-check.json).
# Then kit/bin/models/resolve-models runs at most once a week and reports a changed vendor model ID (off: AGENT_KIT_MODEL_REFRESH=off),
# and kit/bin/checks/project-checks runs on the session's folder.
#
# Each finding goes to the user (systemMessage) and to the model (additionalContext), with the command to run.
# Fails open: any error means no output, exit 0. Off: AGENT_KIT_UPDATE_CHECK=off.
# AGENT_KIT_UPDATE_CHECK=probe adds the line "update-check: probe" to the model's context, so doctor --live can
# tell this hook ran. Works with bash 3.2.

readonly MODE_OFF=off
readonly MODE_ON=on
readonly MODE_PROBE=probe
readonly ACCOUNTS_REL=.config/agent-kit/accounts.tsv
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly STATE_DEFAULT_REL=.local/state/agent-kit/update-check.json
readonly CLAUDE_DIR_DEFAULT_REL=.claude
readonly MANIFEST_REL=.agent-kit/manifest.json
readonly PROJECT_CHECKS_REL=bin/checks/project-checks
readonly RESOLVE_MODELS_REL=bin/models/resolve-models
readonly MACHINE_SETTINGS_REL=bin/machine-settings.sh
readonly NOTICE_KEY_PREFIX=notice:
readonly KIND_RELEASE=release KIND_CHECKOUT=checkout
readonly DAY_SECONDS=86400
readonly REMOTE=origin
readonly REMOTE_TIMEOUT_SECONDS=2
readonly ANSWER_MAX_AGE_SECONDS=86400
readonly SHORT_SHA_CHARS=7
readonly RC_MARKER=-rc
readonly VERSION_NEWER=1
readonly VERSION_OLDER=-1
readonly PROJECT_CHECKS_FAILED=1
readonly TMP_SUFFIX=.tmp
readonly EXIT_COMMAND_NOT_FOUND=127

here="$(cd "$(dirname "$0")" && pwd)"
kit="$(cd "$here/../.." && pwd)"

# ls_remote DIR REF-PATTERN...: origin's ls-remote lines, or fail, within 2 seconds and with no prompt.
ls_remote() {
  local dir="$1"; shift
  GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=$REMOTE_TIMEOUT_SECONDS" \
    perl -e 'alarm shift; my $missing = shift; exec @ARGV or exit $missing' "$REMOTE_TIMEOUT_SECONDS" "$EXIT_COMMAND_NOT_FOUND" git -C "$dir" ls-remote "$REMOTE" "$@" 2>/dev/null
}

state_file() { echo "${AGENT_KIT_UPDATE_CHECK_STATE:-$HOME/$STATE_DEFAULT_REL}"; }
read_state() {
  local state cur=""; state="$(state_file)"
  [ -f "$state" ] && cur="$(jq -c 'if type == "object" then . else {} end' "$state" 2>/dev/null)"
  printf '%s\n' "${cur:-"{}"}"
}
# write_state JQ-ARGS...: the state file after that jq filter; fails when it cannot be written. A folder or a device in
# its place counts as that: mv would move the file into a folder and succeed, and nothing would read it back.
write_state() {
  local state cur; state="$(state_file)"; cur="$(read_state)"
  if [ -e "$state" ] && [ ! -f "$state" ]; then return 1; fi
  mkdir -p "$(dirname "$state")" 2>/dev/null &&
    jq "$@" <<<"$cur" 2>/dev/null >"$state$TMP_SUFFIX" &&
    mv "$state$TMP_SUFFIX" "$state"
}

# notice_held KIND INSTALLED NEWEST: exit 0 when the newer-version line waits. Reads main's profile and notice_days.
notice_held() {
  local kind="$1" installed="$2" version="$3"
  [ "$notice_days" -gt 0 ] || return 1
  local key="$NOTICE_KEY_PREFIX$profile" now record
  now="$(date +%s)"
  record="$(read_state | jq -r --arg k "$key" --argjson now "$now" '.[$k]
    | select(type == "object" and (.installed | type) == "string" and (.newest | type) == "string"
        and all(.newest_since, .behind_since; type == "number" and . <= $now))
    | [.installed, .newest, (.newest_since | floor), (.behind_since | floor)] | @tsv' 2>/dev/null)"
  local was newest="$version" newest_since="$now" behind_since="$now"
  if [ -n "$record" ]; then
    IFS=$'\t' read -r was newest newest_since behind_since <<<"$record"
    if [ "$kind" = "$KIND_RELEASE" ]; then
      if [ "$was" != "$installed" ]; then
        # Another release may count other tags (a candidate counts candidates), so what is newest now is taken as it is.
        behind_since="$now"
        if [ "$newest" != "$version" ]; then newest="$version"; newest_since="$now"; fi
      # An older newest tag (an offline day) restarts nothing.
      elif [ "$(version_cmp "$newest" "$version")" = "$VERSION_OLDER" ]; then newest="$version"; newest_since="$now"; fi
    elif [ "$newest" != "$version" ]; then
      newest="$version"; newest_since="$now"
    fi
  fi
  write_state --arg k "$key" --arg i "$installed" --arg n "$newest" --argjson ns "$newest_since" --argjson bs "$behind_since" \
    '.[$k] = {installed: $i, newest: $n, newest_since: $ns, behind_since: $bs}' || return 1
  [ $((now - newest_since)) -lt $((notice_days * DAY_SECONDS)) ] && [ $((now - behind_since)) -lt $((MS_CAP_DAYS * DAY_SECONDS)) ]
}
# Up to date again: the next version starts both clocks.
notice_clear() {
  local key="$NOTICE_KEY_PREFIX$profile"
  [ "$notice_days" -gt 0 ] && read_state | jq -e --arg k "$key" 'has($k)' >/dev/null 2>&1 || return 0
  write_state --arg k "$key" 'del(.[$k])'
}

# daily KEY COMMAND...: prints the stored answer for KEY when it is under a day old, else runs COMMAND, stores
# its output (even when empty, so an offline machine is not asked again for a day) and prints it.
daily() {
  local key="$1"; shift
  local now; now="$(date +%s)"
  local cur; cur="$(read_state)"
  local at; at="$(jq -r --arg k "$key" '.[$k].at // 0' <<<"$cur")"
  if [ $((now - at)) -lt "$ANSWER_MAX_AGE_SECONDS" ]; then
    jq -r --arg k "$key" '.[$k].answer // ""' <<<"$cur"
    return 0
  fi
  local answer; answer="$("$@")" || answer=""
  write_state --arg k "$key" --argjson at "$now" --arg a "$answer" '.[$k] = {at: $at, answer: $a}'
  printf '%s\n' "$answer"
}

# newest_tag INCLUDE_RC: the newest v* tag among stdin lines (one tag name each).
newest_tag() {
  local rc="$1" t newest=""
  while IFS= read -r t; do
    case "$t" in v[0-9]*) ;; *) continue ;; esac
    case "$t" in *"$RC_MARKER"*) [ "$rc" = 1 ] || continue ;; esac
    if [ -z "$newest" ] || [ "$(version_cmp "$t" "$newest")" = "$VERSION_NEWER" ]; then newest="$t"; fi
  done
  printf '%s' "$newest"
}

remote_tags() { ls_remote "$1" --tags 'refs/tags/v*' | awk '{sub("refs/tags/", "", $2); sub(/\^\{\}$/, "", $2); print $2}'; }
remote_head() { ls_remote "$1" HEAD | awk '$2 == "HEAD" {print $1}'; }

main() {
  local mode="${AGENT_KIT_UPDATE_CHECK:-$MODE_ON}"
  [ "$mode" = "$MODE_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 || return 0
  command -v git >/dev/null 2>&1 || return 0
  # shellcheck source=../../bin/lib.sh
  . "$kit/bin/lib.sh" || return 0
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
  local input; input="$(cat)"
  local cwd; cwd="$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)"

  local profile="${CLAUDE_CONFIG_DIR:-$HOME/$CLAUDE_DIR_DEFAULT_REL}"
  local manifest="$profile/$MANIFEST_REL"
  local lines="" top
  add() { lines="$lines- $*"$'\n'; }
  local notice_days=0 value
  # shellcheck source=../../bin/machine-settings.sh
  if [ -f "$kit/$MACHINE_SETTINGS_REL" ] && . "$kit/$MACHINE_SETTINGS_REL"; then
    value="$(ms_notice_value)"
    case "$value" in
      "" | *[!0-9]*) ;;
      *) notice_days=$((value < MS_CAP_DAYS ? value : MS_CAP_DAYS)) ;;
    esac
  fi

  if [ -f "$manifest" ]; then
    local mkit release rev source
    mkit="$(jq -r '.kit // empty' "$manifest")"
    release="$(jq -r '.release // empty' "$manifest")"
    rev="$(jq -r '.kit_rev // empty' "$manifest")"
    source="$(jq -r '.source // empty' "$manifest")"
    if [ -z "$release" ] && [ -n "$mkit" ] && top="$(checkout_root "$mkit")"; then
      top="$(dirname "$mkit")"   # the path as the manifest has it; git prints the resolved one
      local head; head="$(git -C "$top" rev-parse HEAD 2>/dev/null)"
      local install_cmd="$mkit/bin/install --profile $profile"
      if [ -n "$rev" ] && [ -n "$head" ] && [ "${head:0:${#rev}}" != "$rev" ]; then
        add "The kit in $top changed since the last install (installed $rev, now ${head:0:SHORT_SHA_CHARS}). Run: $install_cmd"
      fi
      local remote; remote="$(daily "head:$top" remote_head "$top")"
      if [ -n "$remote" ] && [ -n "$head" ]; then
        if [ "$remote" = "$head" ] || git -C "$top" merge-base --is-ancestor "$remote" "$head" 2>/dev/null; then
          notice_clear
        elif ! notice_held "$KIND_CHECKOUT" "$head" "$remote"; then
          add "A newer version of the kit is on GitHub. Run: git -C $top pull --ff-only && $install_cmd"
        fi
      fi
    elif [ -n "$release" ] && [ -n "$source" ] && [ -d "$source" ]; then
      local rc=0; case "$release" in *"$RC_MARKER"*) rc=1 ;; esac
      local newest
      newest="$( { git -C "$source" tag --list 'v*' 2>/dev/null; daily "tags:$source" remote_tags "$source"; } | newest_tag "$rc")"
      if [ -n "$newest" ] && [ "$(version_cmp "$release" "$newest")" = "$VERSION_OLDER" ] &&
         ! notice_held "$KIND_RELEASE" "$release" "$newest"; then
        # An account of the agent-kit command is updated by that command; another profile by the kit's own tool.
        local update_cmd="$source/kit/bin/update --profile $profile --tag $newest"
        ! P="$(posix_path "$profile")" awk -F '\t' '$3 == ENVIRON["P"] { found = 1 } END { exit !found }' "$HOME/$ACCOUNTS_REL" 2>/dev/null ||
          update_cmd="agent-kit update"
        add "The profile runs kit $release; $newest is out. Run: $update_cmd"
      fi
    fi
  fi

  # Once a week the newest model of each vendor family is looked up; only a changed ID is said (kit-bin/models/resolve-models).
  if [ "${AGENT_KIT_MODEL_REFRESH:-$MODE_ON}" != "$MODE_OFF" ] && [ -x "$kit/$RESOLVE_MODELS_REL" ]; then
    local change
    while IFS= read -r change; do [ -z "$change" ] || add "Model update: $change. Tier lookups use it from now on."; done \
      < <("$kit/$RESOLVE_MODELS_REL" --if-stale 2>/dev/null)
  fi

  if [ -n "$cwd" ] && [ -d "$cwd" ] && [ -x "$kit/$PROJECT_CHECKS_REL" ]; then
    local pc; pc="$("$kit/$PROJECT_CHECKS_REL" "$cwd" 2>/dev/null)"
    [ $? -ne "$PROJECT_CHECKS_FAILED" ] || add "This project misses a kit step: ${pc#FAIL }"
  fi

  [ -n "$lines" ] || [ "$mode" = "$MODE_PROBE" ] || return 0
  local user="" ctx=""
  if [ -n "$lines" ]; then
    user="agent-kit update check:"$'\n'"$lines""Type /check-update for the full check."
    ctx="$user"$'\n'"Tell the user these lines and the commands in them before anything else."
  fi
  [ "$mode" != "$MODE_PROBE" ] || ctx="update-check: probe"$'\n'"$ctx"
  jq -nc --arg u "$user" --arg c "$ctx" \
    '(if $u == "" then {} else {systemMessage: $u} end) + {hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
}

main 2>/dev/null || true
exit 0
