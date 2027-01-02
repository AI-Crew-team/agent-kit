# shellcheck shell=bash
# Shared by install and doctor. Source it; don't run it.

# Path of a kit tool by file name, whichever group folder holds it. Optional second argument: the bin folder to search (default: this one).
kit_tool() {
  local root="${2:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}" p
  for p in "$root"/*/"$1"; do [ -e "$p" ] && { printf "%s\n" "$p"; return 0; }; done
  printf "%s/%s\n" "$root" "$1"
}

# --- gitleaks --------------------------------------------------------------------------------------------------------
# A Linux package of the kit brings its own gitleaks; AGENT_KIT_PACKAGE_LIB moves that folder for a test.
readonly LIB_PACKAGE_LIB=/usr/lib/agent-kit
# The gitleaks to run: the packaged one, else the one on PATH. Fails, with no output, when there is neither.
gitleaks_program() {
  local packaged="${AGENT_KIT_PACKAGE_LIB:-$LIB_PACKAGE_LIB}/bin/gitleaks"
  if [ -f "$packaged" ] && [ -x "$packaged" ]; then printf '%s\n' "$packaged"; else type -P gitleaks; fi
}
gitleaks_has_command() { "$1" "$2" --help </dev/null >/dev/null 2>&1; }   # gitleaks_has_command PROGRAM NAME
# Whether kit-bin/checks/scan-text can use PROGRAM: through `stdin`, else through `detect` when that reads a file whole.
gitleaks_can_scan() { gitleaks_has_command "$1" stdin || gitleaks_reads_whole "$1"; }
# Some releases without `stdin` (8.18.1 on) have a `detect` that reads 10000 bytes at a time and loses a secret across two
# reads. Version texts vary between builds, so a probe decides: one finding far longer than any read, which only a reader
# that took the file whole reports. Also fails for a release without the flags the kit passes (before 8.16).
readonly LIB_PROBE_OPEN='#probe-open#' LIB_PROBE_CLOSE='#probe-end#' LIB_PROBE_FILL=x
readonly LIB_PROBE_LENGTH=1000000 LIB_PROBE_FOUND=42
gitleaks_reads_whole() {   # gitleaks_reads_whole PROGRAM
  local dir rc=0
  dir="$(mktemp -d 2>/dev/null)" || return 1
  printf '[[rules]]\nid = "probe"\nregex = "%s%s*%s"\n' "$LIB_PROBE_OPEN" "$LIB_PROBE_FILL" "$LIB_PROBE_CLOSE" >"$dir/rules.toml" &&
    perl -e 'my ($open, $fill, $count, $close) = @ARGV; print $open, $fill x $count, $close, "\n"' \
      "$LIB_PROBE_OPEN" "$LIB_PROBE_FILL" "$LIB_PROBE_LENGTH" "$LIB_PROBE_CLOSE" >"$dir/probe" &&
    (cd "$dir" && exec "$1" detect --no-git --source "$dir/probe" --config "$dir/rules.toml" --no-banner --log-level error \
      --redact --exit-code "$LIB_PROBE_FOUND") </dev/null >/dev/null 2>&1 || rc=$?
  rm -rf "$dir"
  [ "$rc" -eq "$LIB_PROBE_FOUND" ]
}

# Scans the staged changes of the repository in the current folder, and prints what gitleaks says to stderr. Releases
# before 8.19 have no `git` command and do this as `protect`. Gitleaks ends with 0 when the git it runs fails, so an
# error in its log refuses too.
readonly LIB_GITLEAKS_ERROR_MARK=ERR
gitleaks_scan_staged() {
  local program command=protect out rc=0
  program="$(gitleaks_program)" || program=gitleaks
  ! gitleaks_has_command "$program" git || command=git
  out="$("$program" "$command" --staged --redact --no-banner 2>&1)" || rc=$?
  [ -z "$out" ] || printf '%s\n' "$out" >&2
  [ "$rc" -eq 0 ] && [[ "$out" != *"$LIB_GITLEAKS_ERROR_MARK"* ]]
}

# --- native Windows (Git for Windows' bash) ------------------------------------------------------------------------
# AGENT_KIT_OS=windows says so, any other non-empty value says not, else uname does. All Windows path work goes through
# cygpath here, so a test on Linux drives it with a stub.
is_windows() {
  case "${AGENT_KIT_OS:-}" in
    windows) return 0 ;;
    "") case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}
# The mixed form C:/.. of a path; and a path as this shell reads it.
win_path() { cygpath -m "$1"; }
posix_path() { if is_windows; then cygpath -u "$1"; else printf '%s\n' "$1"; fi; }
# A path as the agent's tools read it: C:/.. on Windows, which PowerShell and Bash both open; unchanged elsewhere.
agent_path() { if is_windows; then win_path "$1"; else printf '%s\n' "$1"; fi; }
# A link to the folder SRC at DEST. Windows: `ln -s` copies there, so a junction, which needs no privilege.
make_link() {   # make_link SRC DEST
  if is_windows; then
    MSYS2_ARG_CONV_EXCL='*' cmd.exe /c mklink /J "$(cygpath -w "$2")" "$(cygpath -w "$1")" >/dev/null 2>&1 && return 0
  else
    ln -s "$1" "$2" && return 0
  fi
  echo "cannot make the link $2 -> $1" >&2
  return 1
}
# The bash.exe every Windows hook command names by its full path.
win_bash_exe() {
  local candidate
  if [ -n "${AGENT_KIT_BASH_EXE:-}" ]; then printf '%s\n' "$AGENT_KIT_BASH_EXE"; return 0; fi
  candidate="$(git --exec-path 2>/dev/null)/../../../bin/bash.exe"
  if [ -f "$candidate" ]; then cygpath -w "$candidate"; else cygpath -w /bin/bash.exe; fi
}
# A PowerShell single-quoted word.
ps_quoted() { local quote="'"; printf "'%s'" "${1//$quote/$quote$quote}"; }
# PATH with `/kit-bin/..` in it, as a path through the link's target: Windows resolves `..` by text, not through a junction.
through_kit_bin() {   # through_kit_bin PATH
  local path="$1" base
  case "$path" in
    */kit-bin/../*)
      if base="$(cd -P "${path%%/kit-bin/../*}/kit-bin" 2>/dev/null && pwd -P)"; then path="${base%/*}/${path#*/kit-bin/../}"; fi ;;
  esac
  printf '%s\n' "$path"
}
# The script file a hook command of the kit runs: `bash '<script>'`, or on Windows `& '<bash>' '<run>' '<script>'`.
hook_script() {   # hook_script COMMAND
  local path
  if [[ "$1" =~ $LIB_WIN_HOOK_SCRIPT_RE ]]; then
    path="${BASH_REMATCH[$LIB_WIN_HOOK_SCRIPT_GROUP]}"
    local twice="''" once="'"
    path="${path//$twice/$once}"
    posix_path "$(through_kit_bin "${path//\\//}")"
  elif [[ "$1" =~ $LIB_HOOK_SCRIPT_RE ]]; then printf '%s\n' "${BASH_REMATCH[1]}"
  else return 1; fi
}
# The section a Windows profile's AGENTS.md gets; nothing elsewhere.
render_windows_rules() {   # render_windows_rules AGENT-DIR
  is_windows || return 0
  printf '\n## Windows\n\nThe kit runs in Git for Windows. From PowerShell, run a kit-bin tool like this (the same for any other tool):\n\n'
  printf '    & %s %s host/code-host info\n' "$(ps_quoted "$(win_bash_exe)")" "$(ps_quoted "$(win_path "$1")/kit-bin/windows/run")"
}

# require_owner_landing COMMAND [ARGS...]: a landing tool calls it before it changes anything, with the landing as a person would
# type it. landing/owner-word decides: in a headless loop it always ends the script, in a Codex, Grok or Antigravity session it
# goes on only when the owner's latest message there approves this landing. A landing tool that the script starts asks again for itself.
require_owner_landing() {
  local why
  if ! why="$("$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/landing/owner-word" "$@" 2>&1)"; then
    printf '%s: %s\n' "${0##*/}" "${why:-the owner must land}" >&2
    exit 1
  fi
}

# --- branches of the autoloop (slices/loop-branch) -----------------------------------------------------------------------------
# A T3 Code thread gets no environment variable, so a marker file says that a branch is the autoloop's. It lies in the git
# common dir, holds the branch name, the time and whether the branch has existed yet. A marker made before its branch waits
# for it; once the branch was there, the marker ends with it.
loop_marker_dir() {   # loop_marker_dir [DIR]: the folder of the markers of the repository DIR is in
  local common
  common="$(git -C "${1:-.}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  printf '%s/%s\n' "$common" "$LIB_LOOP_BRANCHES_SUBDIR"
}
# The file name of a branch: `%` first, so that no written `%2F` can look like a slash.
readonly LIB_PERCENT_CODE=%25 LIB_SLASH_CODE=%2F
loop_marker_name() { local name="${1//%/$LIB_PERCENT_CODE}"; printf '%s\n' "${name//\//$LIB_SLASH_CODE}"; }
loop_branch_exists() { git -C "${2:-.}" show-ref --verify --quiet "$LIB_HEADS_PREFIX$1"; }
loop_marker_write() {   # loop_marker_write FILE BRANCH SEEN
  local tmp
  mkdir -p "$(dirname "$1")" && tmp="$(mktemp "$1.XXXXXX")" || return 1
  printf '%s\n%s\n%s\n' "$2" "$(date -u +"$LIB_LOOP_STAMP")" "$3" >"$tmp" && mv -f "$tmp" "$1" || { rm -f "$tmp"; return 1; }
}
# loop_marked BRANCH [DIR]: the branch is marked and has not gone since it was seen.
loop_marked() {
  local file name="" at="" seen=""
  file="$(loop_marker_dir "${2:-.}")/$(loop_marker_name "$1")" || return 1
  [ -f "$file" ] || return 1
  { IFS= read -r name; IFS= read -r at; IFS= read -r seen; } <"$file"
  [ "$name" = "$1" ] || return 1
  if loop_branch_exists "$1" "${2:-.}"; then
    [ "$seen" = "$LIB_LOOP_SEEN" ] || loop_marker_write "$file" "$1" "$LIB_LOOP_SEEN"
    return 0
  fi
  [ "$seen" != "$LIB_LOOP_SEEN" ]
}
# loop_branch_prune [DIR]: drops the markers of branches that are gone.
loop_branch_prune() {
  local dir file name
  dir="$(loop_marker_dir "${1:-.}")" || return 0
  for file in "$dir"/*; do
    [ -f "$file" ] || continue
    IFS= read -r name <"$file" || continue
    loop_marked "$name" "${1:-.}" || rm -f "$file"
  done
}
# in_loop [DIR]: a headless loop session (AGENT_KIT_LOOP=1), or the branch checked out in DIR (default: the current folder) is marked.
in_loop() {
  local ref
  [ "${AGENT_KIT_LOOP:-}" != "$LIB_LOOP_ON" ] || return 0
  ref="$(git -C "${1:-.}" symbolic-ref -q HEAD 2>/dev/null)" || return 1
  loop_marked "${ref#"$LIB_HEADS_PREFIX"}" "${1:-.}"
}

# Ends the script in a headless loop and in those sessions, whatever the owner typed: for what is no landing of one change,
# such as the timer's own settings and its pass over every project.
require_owner_terminal() {
  local above why="the owner must land outside Codex, Grok, Antigravity and the headless loop"
  if ! in_loop && [ "${GROK_AGENT:-}" != 1 ] && [ -z "${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}${GROK_SESSION_ID:-}${ANTIGRAVITY_CONVERSATION_ID:-}" ]; then
    if ! above="$(source "$(dirname "${BASH_SOURCE[0]}")/landing/owner-record.sh" && or_tool_above)"; then
      why="the owner must land, and the processes above this one cannot be read (it needs ps and perl), so nothing shows that no agent runs it"
    elif [ -z "$above" ]; then return 0; fi
  fi
  printf '%s: %s\n' "${0##*/}" "$why" >&2
  exit 1
}

# Names a sourcing script may read; all start with LIB_. Sourcing this file twice keeps the first set.
if [ -z "${LIB_LOADED:-}" ]; then
  readonly LIB_LOADED=1
  readonly LIB_SHA_BITS=256
  readonly LIB_LOOP_ON=1 LIB_LOOP_BRANCHES_SUBDIR=agent-kit/loop-branches LIB_LOOP_SEEN=present
  readonly LIB_LOOP_STAMP=%Y-%m-%dT%H:%M:%SZ LIB_QUEUE_NAME=agent-kit-check-queue
  readonly LIB_HASH_ABSENT=absent LIB_HASH_UNREADABLE=unreadable
  readonly LIB_DS_STORE=.DS_Store
  readonly LIB_TIER_INHERIT=inherit
  readonly LIB_MODELS_OFF_SUBDIR=.config/agent-kit/models-off
  readonly LIB_RESOLVED_SUBDIR=.config/agent-kit/resolved-models.json
  readonly LIB_TOOL_CLAUDE=claude LIB_TOOL_CODEX=codex LIB_TOOL_GROK=grok
  # GROK_AGENT also names Grok's default agent, so only this value marks a session.
  readonly LIB_CLAUDE_MARKER_ON=1 LIB_GROK_MARKER_ON=1
  readonly -a LIB_TOOLS=(claude codex gemini grok)
  readonly LIB_TARGET_CODEX=codex
  readonly LIB_CODEX_RULES_HEADER='# Rendered by agent-kit install from kit/settings/claude/deny.json. Edit that file, then rerun install.'
  readonly LIB_TARGET_ANTIGRAVITY=antigravity
  # The variable brain skills read, and the file in a Codex home that carries it.
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_ENV_BRAIN_DIR=BRAIN_DIR LIB_CODEX_ENV_FILE=.env
  # Antigravity reads its global rules and skills from config/ inside its home (~/.gemini), and cuts a rule file past this size.
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_ANTIGRAVITY_CONFIG=config LIB_ANTIGRAVITY_RULE_MAX_BYTES=24000
  # Its hooks file, the fragments install merges into it and the guard's name there.
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_ANTIGRAVITY_HOOKS_JSON=config/hooks.json LIB_ANTIGRAVITY_SETTINGS_FOLDER=settings/antigravity
  # shellcheck disable=SC2034
  readonly LIB_ANTIGRAVITY_GUARD=agent-kit-guard LIB_ANTIGRAVITY_GUARD_LEGACY_RUN=hooks/agy-guard/run.sh
  # The guard Codex, Grok and Antigravity run before a tool call, the kit hooks it runs, and the time limit its header asks for.
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_GUARD_RUN=hooks/command-guard/run.sh LIB_GUARD_HOOKS="command-guard agy-guard merge-word push-guard kill-guard check-guard bg-job temp-rm spec-guard"
  # shellcheck disable=SC2034
  readonly LIB_GUARD_LIMIT_S=60
  # The kit hooks of those three tools that are no guard: their scripts, and their members in Antigravity.
  # shellcheck disable=SC2034  # read by install
  readonly LIB_REMINDER_HOOKS=lanify-reminder LIB_REMINDER_RUN=hooks/lanify-reminder/run.sh LIB_ANTIGRAVITY_REMINDER=agent-kit-lanify
  # shellcheck disable=SC2034  # read by install
  readonly LIB_STOP_HOOKS=leftovers LIB_STOP_RUN=hooks/leftovers/run.sh LIB_ANTIGRAVITY_STOP=agent-kit-leftovers
  # shellcheck disable=SC2034  # read by install
  readonly LIB_LEAVE_HOOKS=thread-leave LIB_LEAVE_RUN=hooks/thread-leave/run.sh LIB_ANTIGRAVITY_LEAVE=agent-kit-thread-leave
  # Grok: its hooks file of the kit's own, the settings file that holds its permission rules and shell variables, and where
  # the kit writes in it.
  # shellcheck disable=SC2034  # read by install, update and doctor
  readonly LIB_TARGET_GROK=grok LIB_GROK_HOOKS_JSON=hooks/agent-kit.json LIB_GROK_SETTINGS_FOLDER=settings/grok
  # shellcheck disable=SC2034
  readonly LIB_GROK_CONFIG=config.toml LIB_GROK_DENY_ARRAY=permission.deny LIB_GROK_ENV_TABLE=env
  # Codex: its hooks file, the settings file that holds the trust in each hook, and the event and default limit that trust
  # is made from.
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_CODEX_HOOKS_JSON=hooks.json LIB_CODEX_SETTINGS_FOLDER=settings/codex LIB_CODEX_CONFIG=config.toml
  # shellcheck disable=SC2034
  readonly LIB_CODEX_GUARD_EVENT=PreToolUse LIB_CODEX_GUARD_EVENT_KEY=pre_tool_use LIB_CODEX_HOOK_DEFAULT_S=600
  readonly LIB_TOML_TOOL=toml-entries.pl LIB_HOOK_SHA_PREFIX=sha256:
  # The keys of config.toml's [features] that turn Codex hooks off: the current name, then its older one.
  readonly LIB_CODEX_FEATURES_TABLE=features LIB_CODEX_HOOKS_FEATURES="hooks codex_hooks"
  # The script a hook command runs: its path inside the kit (the last such part), and the quoted path as a whole.
  # shellcheck disable=SC2034  # read by update
  readonly LIB_HOOK_PATH_RE='.*(hooks/[A-Za-z0-9_-]+/[A-Za-z0-9._-]+)' LIB_HOOK_SCRIPT_RE="bash '([^']+)'"
  # The same for the Windows form; its third quoted word is the script.
  readonly LIB_WIN_HOOK_SCRIPT_RE="^& '([^']|'')*' '([^']|'')*' '(([^']|'')*)'"
  readonly LIB_WIN_HOOK_SCRIPT_GROUP=3
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_WINDOWS_CLAUDE_SETTINGS=settings/windows/claude LIB_WINDOWS_RUN=windows/run
  # The temp file replace_file writes beside its target, and how many links it follows to find that.
  readonly LIB_REPLACE_SUFFIX=.agent-kit.XXXXXX LIB_LINK_HOPS_MAX=40
  # A hook command that names one of these paths (space-separated) was registered by an older release; install drops it, doctor warns about it.
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_RETIRED_HOOK_PATHS="hooks/flow-gate/run.sh hooks/private-layer/run.sh hooks/lanify-live/run.sh $LIB_ANTIGRAVITY_GUARD_LEGACY_RUN"
  # T3 Code runs agy with its own --gemini-dir, <T3HOME>/<state>/providers/antigravity/<64 hex>, and agy reads config/hooks.json there.
  # shellcheck disable=SC2034  # read by install and doctor
  readonly LIB_GEMINI_HOME=.gemini LIB_T3_HOME=.t3 LIB_T3_STATES="userdata dev" LIB_T3_PROVIDER_PATH=providers/antigravity
  # shellcheck disable=SC2034
  readonly LIB_T3_FOLDER_RE='^[0-9a-f]{64}$'
  readonly LIB_RULES_LOCAL=rules.local.md
  # A person's own rules next to AGENTS.md, the line between two texts in it, and how a rendered rules file starts.
  readonly LIB_OWN_RULES_FILE=AGENTS.own.md LIB_RENDERED_MARK='<!-- Rendered by agent-kit install.'
  readonly LIB_OWN_SPLIT='<!-- The text below came from CLAUDE.md. Keep this line: uninstall uses it to put each text back. -->'
  readonly LIB_AGENTS_IMPORT=@AGENTS.md
  readonly LIB_RELEASE_FILE=RELEASE
  readonly LIB_KIT_DIR=kit
  readonly LIB_RELEASES_SUBDIR=.local/share/agent-kit/releases
  readonly LIB_SECRETS_SUBDIR=.config/agent-kit/secrets.txt
  readonly LIB_OUTCOME_LOG_SUBDIR=.local/state/agent-kit/outcomes.jsonl
  readonly LIB_ADAPTER_FILE=agent-kit.json
  readonly LIB_PRIVATE_DIR=private
  readonly LIB_FEATURES_DIR=features
  readonly LIB_DEFAULT_BRANCH=main
  readonly LIB_ORIGIN=origin
  readonly LIB_HEADS_PREFIX=refs/heads/
  readonly LIB_ORIGIN_REFS=refs/remotes/origin/
  readonly LIB_KEY_BASE=.base
  readonly LIB_KEY_DEV_BRANCH=.environments.dev.branch
  readonly LIB_KEY_PRIVATE_DIR=.private_dir
  readonly LIB_KEY_DESCRIPTION=description
  readonly LIB_SHORT_SHA=7
  readonly LIB_MERGES_ONLY_ARGS=3
  readonly LIB_MERGE_MIN_WORDS=3
  readonly LIB_FIRST_MERGED_PARENT=2
  readonly LIB_GLOBSTAR_LEN=2
  readonly LIB_GLOBSTAR_SLASH_LEN=3
  readonly LIB_OUTCOME_EXTRA_ARG=7
  readonly LIB_RC_ERROR=2
  readonly LIB_ITEM_NUMBER_RE='^([0-9]+)-'
  readonly LIB_KEY_FEATURE_DOCS=.feature_docs LIB_FEATURE_DOCS_SHARED=shared LIB_DOCS_ROOT=docs/features
  # shellcheck disable=SC2034  # read by spec-guard and doctor
  readonly LIB_FEATURE_DOCS_UNSET='This project has no feature_docs setting in agent-kit.json, so specs and plans stay on this machine. To share them with the team set "feature_docs": "shared" and "feature_docs_approvers" (kit-docs/feature-docs.md); to keep them here and end this note set "feature_docs": "private".'
  readonly LIB_LINE_FEATURE=Feature LIB_LINE_SPEC=Spec LIB_LINE_CLEANUP=Cleanup LIB_CLEANUP_RE='^[^ ]+ [1-9][0-9]* [0-9a-f]{40}$'
  readonly LIB_DOCS_FEATURE=feature LIB_DOCS_CLEANUP=cleanup   # what docs_request prints
  readonly LIB_ITEM_KEY_RE='^([A-Z][A-Z0-9]*-[0-9]+)-'
  # item.md's final door line (docs/blast-radius.md, section 9): written by /playtest or the fast track, never a guess.
  readonly LIB_FINAL_DOOR_RE='^Door: (one-way|two-way)( \(.*\))? \((playtest|fast track), [^)]+\)$'
  readonly LIB_DOOR_ONE_WAY='Door: one-way'
  readonly LIB_REQUESTS_SUBDIR=agent-kit/requests
  # shellcheck disable=SC2034  # read by kit-bin/gates/reviewed
  readonly LIB_REVIEWED_SUBDIR=agent-kit/reviewed   # kit-bin/gates/reviewed: the commit the owner was shown, per branch
  readonly LIB_HANDOFF_FILE=playtest-handoff.md
  readonly LIB_HANDOFF_KEY="Integration branch: "
  readonly LIB_ORIGIN_WORKFLOW=workflow
  readonly LIB_LOCK_DEFAULT_SUBDIR=.local/state/agent-kit/check.lock
  readonly LIB_LOCK_FILE=lock
  readonly LIB_LOCK_DEFAULT_TIMEOUT=7200
  readonly LIB_LOCK_DEFAULT_POLL=2
  readonly LIB_LOCK_OFF=off
  readonly LIB_LOCK_RUNNER=check-lock.pl
  readonly LIB_LOCK_SYSTEM_PERL=/usr/bin/perl
  readonly LIB_LOCK_STATUS_RAN=ran
  readonly LIB_LOCK_STATUS_TIMEOUT=timeout
  readonly LIB_LOCK_RC_TIMEOUT=75
  readonly LIB_LOCK_REASON_TIMEOUT=lock-timeout
  readonly LIB_LOCK_REASON_ERROR=lock-error
  readonly LIB_LOCK_STATUS_STOPPED=stopped
  readonly LIB_LOCK_RC_STOPPED=76
  readonly LIB_LOCK_REASON_RUN_LIMIT=run-limit
  readonly LIB_LOAD_SAMPLER=machine-load
  readonly LIB_LOAD_UNKNOWN=null
  readonly LIB_EPOCH_RE='^[0-9]+$'
  # sh scripts, $1 the sampler: each prints `<epoch> <load> <cpus>`, only the epoch when the sampler is missing or fails.
  # The clock is read next to the command (last at the start, first at the end), so the sampler's own time is not counted.
  readonly LIB_SAMPLE_START_SH='v=$("$1" 2>/dev/null </dev/null) || v=; echo "$(date +%s) $v"'
  readonly LIB_SAMPLE_END_SH='t=$(date +%s); v=$("$1" 2>/dev/null </dev/null) || v=; echo "$t $v"'
  # sh script, $1 the sampler, $2 a file that gets the start sample, $3 the command. The sample runs in a subshell, so no
  # variable the caller exported changes for the command; exec keeps the PID, signals and exit status
  readonly LIB_SAMPLE_THEN_RUN="( $LIB_SAMPLE_START_SH ) >>\"\$2\" 2>/dev/null; exec sh -c \"\$3\""
  readonly LIB_CHECK_POLICY=1
  readonly LIB_KEY_CHECK_INPUTS=check_inputs
  readonly LIB_PIPELINE_TOOL=check-pipeline
  readonly LIB_PASS_STATE_DIR=agent-kit
  readonly LIB_PASS_CHECKS_DIR=checks
  readonly LIB_PASS_LEDGER_TOOL=check-ledger
  readonly LIB_PASS_IDENTITY_PREFIX=identity=
  readonly LIB_PASS_EPOCH_PREFIX=epoch=
  readonly LIB_PASS_MAX_AGE=604800
  readonly LIB_PASS_MAX_SKEW=300
  readonly LIB_PASS_STAMP=+%Y-%m-%dT%H:%M:%SZ
  readonly LIB_INPUT_MISSING=missing
  readonly LIB_GIT_LINK_MODE=120000
  readonly LIB_OSM_MIDDLE_WORDS=4
  readonly LIB_OSM_MERGE=merge
  readonly LIB_OSM_RELEASE=release
  readonly LIB_OSM_FIXED_ARGS=2   # owner_verb_items' VERB and FILE, before the branches
  # A request from one of these branches (or release/*) is a release: only a typed "merge" in the latest message covers it.
  # shellcheck disable=SC2034  # grants.sh and code-host read it
  readonly LIB_RELEASE_SOURCES="main master develop dev staging prod production release"
  readonly LIB_OSM_DENIED_WORDS=2
  readonly LIB_LEDGER_PASS=pass
  readonly LIB_LEDGER_FAIL=fail
  readonly LIB_LEDGER_RC_ERROR=2
fi

# Hash of one file, "absent", or "unreadable" (never empty: callers write it as a column).
file_hash() { if [ -f "$1" ] && [ ! -r "$1" ]; then echo "$LIB_HASH_UNREADABLE"; elif [ -f "$1" ]; then shasum -a "$LIB_SHA_BITS" <"$1" | cut -d' ' -f1; else echo "$LIB_HASH_ABSENT"; fi; }

# One hash for a file or a whole folder (file names and contents). Install records it, doctor compares.
tree_hash() {
  if [ -d "$1" ]; then
    (cd "$1" && find -L . -type f ! -name "$LIB_DS_STORE" -print0 | LC_ALL=C sort -z | xargs -0 shasum -a "$LIB_SHA_BITS") | shasum -a "$LIB_SHA_BITS" | cut -d' ' -f1
  else
    file_hash "$1"
  fi
}

# YAML frontmatter of a Markdown file (between the first two --- lines), or nothing.
frontmatter() { awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} NR>1{print}' "$1"; }

# Value of a top-level frontmatter key, folded onto one line (handles "key: >" blocks).
fm_value() {   # fm_value FILE KEY
  frontmatter "$1" | awk -v k="$2" '
    $0 ~ "^" k ":" { d = 1; sub("^" k ":[ ]*[>|]?-?[ ]*", ""); v = $0; next }
    d && /^[ \t]/  { sub(/^[ \t]+/, ""); v = (v == "" ? $0 : v " " $0); next }
    { d = 0 }
    END { printf "%s", v }'
}

# Model and effort for a tier on a target (a tool), from kit/tiers.json. A v2 cell is {model, effort}, both optional;
# a v1 cell, still in older release copies, is the model string alone. Empty when the cell leaves it unset or the tool
# or tier is unknown. "inherit" with no row (v1) passes through as "inherit".
# A cell names its model either literally ("model": Claude aliases, grok-build) or by vendor family ("family": sol,
# astra, luna, neon, helium), whose newest ID kit-bin/models/resolve-models keeps in the machine-local resolved-models file
# (AGENT_KIT_RESOLVED, else ~/.config/agent-kit/resolved-models.json). A family with no ID there is unset.
resolved_ids() {   # the {tool: {family: id}} map, {} when the file is missing or unreadable
  local f="${AGENT_KIT_RESOLVED:-$HOME/$LIB_RESOLVED_SUBDIR}"
  { [ -r "$f" ] && jq -c '.ids // {}' "$f" 2>/dev/null; } || echo '{}'
}
tier_model() {   # tier_model TIERS-FILE TARGET TIER
  jq -r --arg t "$2" --arg k "$3" --arg inh "$LIB_TIER_INHERIT" --argjson ids "$(resolved_ids)" '
    .[$t][$k] as $c
    | if $c == null then (if $k == $inh and (.[$t] | type) == "object" then $inh else empty end)
      elif ($c | type) == "string" then $c
      elif ($c | type) == "object" then ($c.model // $ids[$t][$c.family // ""] // empty)
      else empty end' "$1"
}
tier_effort() {   # tier_effort TIERS-FILE TARGET TIER
  jq -r --arg t "$2" --arg k "$3" '.[$t][$k] as $c | if ($c | type) == "object" then ($c.effort // empty) else empty end' "$1"
}

# The models switched off on this machine: the names in the machine-local list (AGENT_KIT_MODELS_OFF, else
# ~/.config/agent-kit/models-off), one per line, `#` starts a comment, blank lines and surrounding spaces ignored, then
# the model each kit name resolves to in MODELS-FILE for every tool. A missing list switches nothing off.
models_off() {   # models_off MODELS-FILE
  local f="${AGENT_KIT_MODELS_OFF:-$HOME/$LIB_MODELS_OFF_SUBDIR}" names
  [ -r "$f" ] || return 0
  names="$(sed 's/#.*//; s/^[[:space:]]*//; s/[[:space:]]*$//' "$f" | awk 'NF')"
  [ -n "$names" ] || return 0
  printf '%s\n' "$names"
  [ -r "$1" ] || return 0
  jq -r --argjson n "$(printf '%s\n' "$names" | jq -R . | jq -s .)" --argjson ids "$(resolved_ids)" \
    'to_entries[] | .key as $t | .value | to_entries[] | select(.key as $k | any($n[]; . == $k))
     | (.value.model // $ids[$t][.value.family // ""] // empty)' "$1"
}
model_is_off() {   # model_is_off MODELS-FILE MODEL: true when MODEL is switched off
  local off; off="$(models_off "$1")"
  [ -n "$2" ] && grep -qxF -- "$2" <<<"$off"
}

# The model, then on a second line the effort (may be empty), for a kit model NAME with a TIER as fallback on one tool:
# the named cell in MODELS-FILE when it exists and is not off, else the tier's cell when not off, else "inherit" for
# claude and empty for other tools (their unset follows the parent).
resolve_model_in() {   # resolve_model_in TIERS-FILE MODELS-FILE TOOL NAME TIER
  local m=""
  if [ -n "$4" ] && [ -r "$2" ]; then
    m="$(jq -r --arg t "$3" --arg n "$4" --argjson ids "$(resolved_ids)" \
      '.[$t][$n] // {} | (.model // $ids[$t][.family // ""] // empty)' "$2")"
    if [ -n "$m" ] && ! model_is_off "$2" "$4" && ! model_is_off "$2" "$m"; then
      printf '%s\n%s\n' "$m" "$(jq -r --arg t "$3" --arg n "$4" '.[$t][$n].effort // empty' "$2")"; return 0
    fi
  fi
  if [ -n "$5" ]; then
    m="$(tier_model "$1" "$3" "$5")"
    if [ -n "$m" ] && ! model_is_off "$2" "$m"; then printf '%s\n%s\n' "$m" "$(tier_effort "$1" "$3" "$5")"; return 0; fi
  fi
  if [ "$3" = "$LIB_TOOL_CLAUDE" ]; then printf '%s\n\n' "$LIB_TIER_INHERIT"; else printf '\n\n'; fi
}
resolve_model() {   # resolve_model TOOL NAME TIER: the kit's own tiers.json and models.json
  local d; d="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  resolve_model_in "${AGENT_KIT_TIERS:-$d/tiers.json}" "$d/models.json" "$1" "$2" "$3"
}

# The tool a script runs for: TOOL when given, else AGENT_KIT_TOOL, else the running tool's markers (CODEX_THREAD_ID or
# CODEX_SANDBOX for Codex, GROK_AGENT=1 or GROK_SESSION_ID for Grok, CLAUDECODE=1 for Claude Code). Markers of more than one,
# or of none, are an error. Prints the tool, or the reason on stdout and fails.
detect_tool() {   # detect_tool [TOOL]
  local tool="${1:-${AGENT_KIT_TOOL:-}}" t known=""
  local -a markers=()
  if [ -z "$tool" ]; then
    [ "${CLAUDECODE:-}" != "$LIB_CLAUDE_MARKER_ON" ] || markers+=("$LIB_TOOL_CLAUDE")
    [ -z "${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}" ] || markers+=("$LIB_TOOL_CODEX")
    if [ "${GROK_AGENT:-}" = "$LIB_GROK_MARKER_ON" ] || [ -n "${GROK_SESSION_ID:-}" ]; then markers+=("$LIB_TOOL_GROK"); fi
    if [ "${#markers[@]}" -gt 1 ]; then
      echo "markers of more than one tool are set (${markers[*]}), so the tool is unclear; pass --tool or set AGENT_KIT_TOOL"; return 1
    elif [ "${#markers[@]}" -eq 1 ]; then tool="${markers[0]}"
    else echo "cannot tell the running tool; pass --tool or set AGENT_KIT_TOOL (${LIB_TOOLS[*]})"; return 1; fi
  fi
  for t in "${LIB_TOOLS[@]}"; do [ "$t" != "$tool" ] || known=1; done
  [ -n "$known" ] || { echo "unknown tool '$tool' (${LIB_TOOLS[*]})"; return 1; }
  echo "$tool"
}

# The profile rules: the kit rules, then with a brain its rules.local.md and the pointer line.
# Plain text only: no @ imports, so any tool that reads AGENTS.md gets the same rules.
render_rules() {   # render_rules KIT-RULES [BRAIN-DIR] [TARGET]; the claude render of every target
  printf '%s Edit the kit rules or the brain rules, then rerun install. -->\n\n' "$LIB_RENDERED_MARK"
  cat "$1"
  if [ -n "${2:-}" ]; then
    if [ -f "$2/$LIB_RULES_LOCAL" ]; then printf '\n'; cat "$2/$LIB_RULES_LOCAL"; fi
    printf '\n## Brain\n\nRead `%s/index.md` at the start of every session.\n' "$(agent_path "$2")"
  fi
}

# Codex reads CODEX_HOME/.env at startup and passes it to the commands it runs. That is how a Codex home gets
# BRAIN_DIR: config.toml is the owner's and Codex rewrites it. The kit owns only this one line of the file.
codex_env_line() {   # codex_env_line BRAIN-DIR
  printf "%s='%s'\n" "$LIB_ENV_BRAIN_DIR" "$(agent_path "$1")"
}

# A shell argument in single quotes, whatever it holds.
shell_quoted() { printf "'%s'" "${1//\'/\'\\\'\'}"; }

# The Codex exec-policy file for the Claude deny list: one forbidden prefix_rule per Bash(...) entry, in file order.
# An entry with a * anywhere but last cannot be a prefix; it becomes a comment line. Read and Edit entries are left out.
render_codex_rules() {   # render_codex_rules DENY-JSON
  printf '%s\n' "$LIB_CODEX_RULES_HEADER"
  jq -r '(.permissions.deny // [])[] | select(startswith("Bash(") and endswith(")")) | ltrimstr("Bash(") | rtrimstr(")") as $e
    | ($e | sub("[*]$"; "")) as $p
    | if ($p | contains("*")) then "# not expressible as a prefix: Bash(" + $e + ")"
      else "prefix_rule(\n    pattern = " + ($p | split(" ") | map(select(. != "")) | tojson | gsub("\",\""; "\", \"")) + ",\n    decision = \"forbidden\",\n    justification = " + ("agent-kit deny: Bash(" + $e + ")" | tojson) + ",\n)" end' "$1"
}

# The Antigravity rules: the claude render, then where the kit's folders are and what only a guard hook enforces elsewhere.
render_antigravity_rules() {   # render_antigravity_rules KIT-RULES BRAIN-DIR CONFIG-DIR
  render_rules "$1" "$2"
  printf '\n## Antigravity\n\n'
  # agy hard-denies a read through a link that leaves its config folder (skills/ excepted), so name where the links point.
  local kit="${1%/*/*}"   # KIT-RULES is <kit>/rules/<file>
  printf -- '- The agent config folder is `%s`. Its `kit-docs/`, `kit-agents/` and `kit-bin/` are links, and a read through one is refused here. Wherever a rule or skill names one of them, use `%s/docs/`, `%s/agents/` and `%s/bin/`.\n' "$3" "$kit" "$kit" "$kit"
  printf -- '- The terminal sandbox cannot read your home folder outside the workspace, so there a `kit-bin/` script, a skill script or a file of the brain fails with `Operation not permitted`. That is expected: after that exact error, run only that one script or file command again, alone, with nothing chained to it, with `BypassSandbox` set to true. agy may not ask the owner first, so use it for nothing else. Do not copy the script elsewhere, rewrite it or do its work by hand. If it is refused, say which command could not run.\n'
  if [ -n "${2:-}" ]; then
    printf -- '- Antigravity sets no variable for your commands, so `BRAIN_DIR` is empty in the shell although this profile has a brain. Start every command of a brain skill with `export %s=%s; `.\n' "$LIB_ENV_BRAIN_DIR" "$(shell_quoted "$2")"
  fi
  printf -- '- For a role a skill names, start a subagent and give it the text of `kit-agents/<role>.md`.\n'
  printf -- '- The guard hook of the kit refuses a land command, a merge of a change request on the code host and a push of the dev branch until the owner types "merge" here as their latest message ("merge #6" opens only that one). A push to the production branch stays refused. Ask for the word, or hand the owner the command. Stop before a tag, deploy or rollback too.\n'
}

# A Claude deny entry as an Antigravity permission rule, or nothing when Antigravity has no documented form for it:
# command() matches leading words, so only a trailing * can be dropped; read_file() takes a path and all under it, not
# a glob. Entries anchored at Claude Code's settings folder (a leading /) and Edit entries are about Claude's own files.
readonly ANTIGRAVITY_RULE_JQ='
  def inner(name): select(startswith(name + "(") and endswith(")")) | ltrimstr(name + "(") | rtrimstr(")");
  def rule:
    (inner("Bash") | sub(" *[*]$"; "") | select(contains("*") | not) | "command(" + . + ")"),
    (inner("Read") | sub("/[*][*]$"; "") | select((contains("*") or startswith("/")) | not)
      | if startswith("~/") then "read_file(" + $home + ltrimstr("~") + ")" else "read_file(" + . + ")" end);'
# The settings fragment for antigravity-cli/settings.json, from the Claude deny list.
render_antigravity_deny() {   # render_antigravity_deny DENY-JSON
  jq --arg home "$HOME" "$ANTIGRAVITY_RULE_JQ"' {permissions: {deny: [(.permissions.deny // [])[] | rule]}}' "$1"
}
# The Bash and Read entries that got no rule, one per line.
antigravity_unmapped() {   # antigravity_unmapped DENY-JSON
  jq -r --arg home "$HOME" "$ANTIGRAVITY_RULE_JQ"'
    (.permissions.deny // [])[] | select((startswith("Bash(") or startswith("Read(")) and ([rule] == []))' "$1"
}

# The profile CLAUDE.md: Claude Code reads CLAUDE.md, every other tool AGENTS.md.
# An alias skill for the owner's own name in BRAIN/skill-names.tsv: typed only, it reads the original SKILL.md when
# it runs, so kit updates reach it without a new render. install writes it; doctor renders it again to compare.
render_skill_alias() {   # render_skill_alias OWN-NAME ORIG-NAME ORIG-SKILL-MD ORIG-DIR-IN-PROFILE
  printf -- '---\nname: %s\ndescription: %s\ndisable-model-invocation: true\n---\n' \
    "$1" "$(jq -Rn --arg d "$(fm_value "$3" "$LIB_KEY_DESCRIPTION")" '$d')"
  printf '<!-- agent-kit alias-of: %s -->\n' "$2"
  printf '`/%s` is the user'"'"'s own name for the skill `%s`. Read `%s/SKILL.md` now and follow it as if `/%s` had been typed with these arguments: $ARGUMENTS\n\n' "$1" "$2" "$4" "$2"
  printf 'Paths in that file are relative to `%s/`. When you name a command to run next, use the skill'"'"'s own name, `/%s`.\n' "$4" "$2"
}

render_claude_md() { printf '%s\n' "$LIB_AGENTS_IMPORT"; }

# The deny list as Grok's permission rules read it (Claude's syntax; a path with no folder needs **/ to match in any one).
# An entry anchored at a settings folder (/name) has no such form: command-guard holds those.
# shellcheck disable=SC2016  # jq variables
readonly GROK_RULE_JQ='
  def rule:
    . as $e
    | (capture("^(?<tool>Bash|Read|Edit)\\((?<arg>.*)\\)$") // null) as $m
    | if $m == null then null
      elif $m.tool == "Bash" then $e
      elif $m.arg | startswith("/") and (startswith("//") | not) then null
      elif $m.arg | test("^(~/|//|\\*\\*/)") then $e
      else "\($m.tool)(**/\($m.arg))" end;'
render_grok_deny() {   # render_grok_deny DENY-JSON: one rule per line
  jq -r "$GROK_RULE_JQ"' (.permissions.deny // [])[] | rule // empty' "$1"
}
grok_unmapped() {   # grok_unmapped DENY-JSON: the entries Grok has no rule for, one per line
  jq -r "$GROK_RULE_JQ"' (.permissions.deny // [])[] | select(rule == null)' "$1"
}

# The end of a rendered AGENTS.md: the person's own rules, nothing when the file is missing or blank. The split line stays out,
# and so does a line that only imports the file it would now stand in (for Claude Code also CLAUDE.md, which imports that file).
render_own_rules() {   # render_own_rules OWN-FILE TARGET
  [ -f "$1" ] || return 0
  LC_ALL=C awk -v split_line="$LIB_OWN_SPLIT" -v claude="$([ "$2" != "$LIB_TOOL_CLAUDE" ] || echo 1)" -v own="$LIB_OWN_RULES_FILE" '
    { t = $0; gsub(/^[ \t]+|[ \t\r]+$/, "", t) }
    t == split_line || t ~ /^@(\.\/)?AGENTS\.md$/ || (claude && t ~ /^@(\.\/)?CLAUDE\.md$/) { next }
    !started && t == "" { next }
    !started { printf "\n## Own rules\n\n<!-- From %s. Edit that file, then rerun install. -->\n\n", own; started = 1 }
    { print }' "$1"
}

# Cuts AGENTS.own.md at the split line, byte for byte. Fails when that line is gone.
split_own_rules() {   # split_own_rules OWN-FILE AGENTS-OUT CLAUDE-OUT
  local at
  at="$(LC_ALL=C awk -v m="$LIB_OWN_SPLIT" '$0 == m { print n + 0; exit } { n += length($0) + 1 }' "$1")"
  [ -n "$at" ] || return 1
  # The newline before the split line, and the one that ends it, are the kit's.
  : >"$2"; [ "$at" -le 1 ] || head -c "$((at - 1))" "$1" >"$2"
  tail -c "+$((at + ${#LIB_OWN_SPLIT} + 1 + 1))" "$1" >"$3"
}

# An agent file with its frontmatter "tier:" line replaced by "model: MODEL", and "effort: EFFORT" after it when given.
render_agent() {   # render_agent SRC MODEL [EFFORT]
  awk -v m="$2" -v e="${3:-}" '
    NR == 1 && $0 == "---" { fm = 1; print; next }
    fm && $0 == "---"      { fm = 0; print; next }
    fm && /^model:/        { next }
    fm && /^tier:/         { print "model: " m; if (e != "") print "effort: " e; next }
    { print }' "$1"
}

# --- release copies -----------------------------------------------------------------
# Where release copies live: RELEASES/<tag>/{kit,RELEASE}. The env var lets tests use a temp dir.
releases_dir() { echo "${AGENT_KIT_RELEASES:-$HOME/$LIB_RELEASES_SUBDIR}"; }

# The git working tree that holds KIT-DIR as its kit/ folder; fails for a release copy or a plain copy.
checkout_root() {   # checkout_root KIT-DIR
  local top
  [ ! -e "$1/../$LIB_RELEASE_FILE" ] || return 1
  top="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
  [ "$(cd "$1/.." && pwd -P)" = "$(cd "$top" && pwd -P)" ] || return 1
  echo "$top"
}

# Checks one release folder (RELEASES/<tag>): RELEASE is readable and kit/ still has the hash it was
# built with. Prints the reason and fails otherwise.
release_check() {   # release_check RELEASE-DIR
  local d="$1"
  [ -d "$d" ] || { echo "release copy $d is missing"; return 1; }
  [ -f "$d/$LIB_RELEASE_FILE" ] || { echo "release copy $d has no RELEASE file"; return 1; }
  jq -e '[.tag, .sha, .hash] | all(type == "string" and length > 0)' "$d/$LIB_RELEASE_FILE" >/dev/null 2>&1 ||
    { echo "release copy $d: RELEASE is not valid (needs tag, sha, hash)"; return 1; }
  [ -d "$d/$LIB_KIT_DIR" ] || { echo "release copy $d has no kit folder"; return 1; }
  [ "$(tree_hash "$d/$LIB_KIT_DIR")" = "$(jq -r '.hash' "$d/$LIB_RELEASE_FILE")" ] ||
    { echo "release copy $d: kit/ has changed since it was built (its hash differs from RELEASE)"; return 1; }
}

# A release tag as update takes it: v1.2.3 or v1.2.3-rc1, with no slash. A tag read from a profile is checked
# with this before it becomes part of a path.
tag_name() {   # tag_name TEXT
  case "$1" in v[0-9]*) ;; *) return 1 ;; esac
  plain_name "$1"
}

# Compares two tags like v1.10.0 and v1.9.0-rc1 by version: prints -1, 0 or 1 (A older, same, newer).
# A release candidate sorts before the same version without the suffix.
version_cmp() {   # version_cmp A B
  awk -v a="$1" -v b="$2" '
    function parse(s, out,   core, n, i) {
      sub(/^v/, "", s); out["suffix"] = ""
      i = index(s, "-"); if (i) { out["suffix"] = substr(s, i + 1); s = substr(s, 1, i - 1) }
      n = split(s, core, "."); out["n"] = n
      for (i = 1; i <= n; i++) out[i] = core[i] + 0
    }
    BEGIN {
      parse(a, x); parse(b, y); n = (x["n"] > y["n"]) ? x["n"] : y["n"]
      for (i = 1; i <= n; i++) {
        xv = (i in x) ? x[i] : 0; yv = (i in y) ? y[i] : 0
        if (xv != yv) { print (xv < yv) ? -1 : 1; exit }
      }
      if (x["suffix"] == y["suffix"]) print 0
      else if (x["suffix"] == "") print 1
      else if (y["suffix"] == "") print -1
      else {
        # rc84 is newer than rc9: compare the letters, then the number, so the suffix does not sort as text.
        xs = x["suffix"]; ys = y["suffix"]; xn = ""; yn = ""
        if (match(xs, /[0-9]+$/)) { xn = substr(xs, RSTART) + 0; xs = substr(xs, 1, RSTART - 1) }
        if (match(ys, /[0-9]+$/)) { yn = substr(ys, RSTART) + 0; ys = substr(ys, 1, RSTART - 1) }
        if (xs != ys) print (xs < ys) ? -1 : 1
        else if (xn == yn) print 0
        else print (xn < yn) ? -1 : 1
      }
    }'
}

# --- machine-local secrets list -------------------------------------------------------
# Same file and format as bin/with-secret: one `ITEM[@ACCOUNT]  what it is for` per line, `#` comments. Names only.
secrets_list() { echo "${AGENT_KIT_SECRETS:-$HOME/$LIB_SECRETS_SUBDIR}"; }

# The listed specs (first word of each non-comment line), one per line. Nothing if the file is missing.
secrets_items() {
  local line first
  [ -f "$(secrets_list)" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    read -r first _ <<<"$line" || true
    [ -z "$first" ] || echo "$first"
  done <"$(secrets_list)"
}

# --- words of a shell command ---------------------------------------------------------------------------------
# shell_words STRING: print the words of STRING the way a shell reads plain, 'single-quoted' and "double-quoted"
# words (quotes removed, spaces inside quotes kept; a backslash escapes the next character outside quotes and before
# \ " $ ` inside double quotes), each ended by a NUL so a word may hold spaces, tabs or newlines. A word that holds a
# $ or a backtick is left out. Nothing is expanded or run. An unfinished quote runs to the end.
shell_words() {
  local s="$1" i=0 n c q="" w="" has=0
  local nl=$'\n' tab=$'\t'
  n=${#s}
  while [ "$i" -lt "$n" ]; do
    c="${s:i:1}"; i=$((i + 1))
    if [ "$q" = "'" ]; then
      if [ "$c" = "'" ]; then q=""; else w="$w$c"; fi
    elif [ "$q" = '"' ]; then
      if [ "$c" = '"' ]; then q=""
      elif [ "$c" = "\\" ] && [ "$i" -lt "$n" ]; then
        case "${s:i:1}" in
          '\'|'"'|'$'|'`') w="$w${s:i:1}"; i=$((i + 1)) ;;
          *) w="$w$c" ;;
        esac
      else w="$w$c"; fi
    else
      case "$c" in
        ' '|"$tab"|"$nl")
          if [ "$has" -eq 1 ]; then
            case "$w" in *'$'*|*'`'*) ;; *) printf '%s\0' "$w" ;; esac
          fi
          w=""; has=0 ;;
        "'"|'"') q="$c"; has=1 ;;
        '\')
          if [ "$i" -lt "$n" ]; then w="$w${s:i:1}"; i=$((i + 1)); else w="$w$c"; fi
          has=1 ;;
        *) w="$w$c"; has=1 ;;
      esac
    fi
  done
  if [ "$has" -eq 1 ]; then
    case "$w" in *'$'*|*'`'*) ;; *) printf '%s\0' "$w" ;; esac
  fi
}

# --- the owner's typed word ------------------------------------------------------------------------------------------
# T3 Code records the owner's messages and the ones agents send into a thread with the same fields (entrypoint t3-code,
# promptSource and turnOrigin sdk, as a headless prompt has), so its database says who wrote one.
readonly LIB_T3_DB_REL=userdata/statev2.sqlite
readonly LIB_T3_HOME_REL=.t3
readonly LIB_T3_BUSY_MS=2000
readonly LIB_T3_SESSION_ID='^[0-9A-Za-z-]+$'
readonly LIB_NONE=-
readonly LIB_T3_EARLY_S=600   # how long before a transcript's first record its first message may have been written
readonly LIB_T3_MARK='"t3-code"'   # what every T3 record of a transcript holds
readonly LIB_T3_NO_SESSIONS='{"ok":true,"sessions":{}}'
# What owner_remember keeps of one transcript, for a caller that asks about it many times within seconds (merge-word's
# check). Nothing is kept without that call, so a long-running tool reads a growing transcript anew each time. Assigned
# here, whatever the environment holds.
LIB_SEEN_FILE="" LIB_SEEN_T3="" LIB_SEEN_STATE="" LIB_SEEN_AT="" LIB_SEEN_TEXT=""
readonly LIB_SEEN_NONE=none   # the transcript holds no message of the owner's
readonly LIB_SEEN_ONE=one
readonly LIB_SEEN_END=x   # behind the message, so that a command substitution keeps its trailing newlines
owner_seen() { [ -n "$LIB_SEEN_FILE" ] && [ "${1:-}" = "$LIB_SEEN_FILE" ]; }   # owner_seen FILE
owner_forget() { LIB_SEEN_FILE=""; }   # the readers read their file again
# owner_remember FILE: from now on t3_authors, owner_last_message and owner_last_time answer for FILE, an absolute path, from
# memory. Call it in the shell whose subshells will ask, not in a substitution. It keeps nothing, and they read as before,
# when FILE cannot be read or the message holds what a shell variable cannot.
owner_remember() {   # owner_remember FILE
  local t3 row state="" at="" text=""
  LIB_SEEN_FILE=""
  case "$1" in /*) ;; *) return 0 ;; esac
  [ -f "$1" ] && [ -r "$1" ] || return 0
  t3="$(t3_authors "$1")" && [ -n "$t3" ] || return 0
  row="$(jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(printf '%s\n' "$t3") \
    --arg none "$LIB_SEEN_NONE" --arg one "$LIB_SEEN_ONE" --arg end "$LIB_SEEN_END" "$LIB_OWNER_JQ"'
    def held: type == "string" and (explode | any(. == 0) | not);
    [inputs | fromjson? | select(type == "object")] | owner_marks($t3[0])
    | if length == 0 then $none
      else last | (.at // "") as $at | .text as $text
        | if ($text | held) and ($at | held and (contains("\n") | not)) then "\($one)\n\($at)\n\($text)\($end)" else empty end
      end' -r "$1" 2>/dev/null)" || return 0
  { IFS= read -r state; IFS= read -r at; IFS= read -r -d '' text; } <<<"$row"
  case "$state" in "$LIB_SEEN_NONE"|"$LIB_SEEN_ONE") ;; *) return 0 ;; esac
  LIB_SEEN_STATE="$state" LIB_SEEN_AT="$at" LIB_SEEN_TEXT="${text%"$LIB_SEEN_END"$'\n'}" LIB_SEEN_T3="$t3" LIB_SEEN_FILE="$1"
}
# t3_authors FILE: one JSON object, {ok, sessions}. `sessions` maps each T3 session of transcript FILE that T3's database
# knows to its user messages ({by, text, at}). ok is false when FILE has T3 records and the database cannot be read.
t3_authors() {   # t3_authors FILE
  local db="${T3CODE_HOME:-$HOME/$LIB_T3_HOME_REL}/$LIB_T3_DB_REL" ids rows
  ! owner_seen "$1" || { printf '%s\n' "$LIB_SEEN_T3"; return 0; }
  # Without a T3 record there is nothing to look up, and one program says so instead of five.
  grep -qF "$LIB_T3_MARK" "$1" 2>/dev/null || { printf '%s\n' "$LIB_T3_NO_SESSIONS"; return 0; }
  ids="$(grep -F "$LIB_T3_MARK" "$1" 2>/dev/null | jq -rR 'fromjson? | select(.entrypoint == "t3-code") | .sessionId // empty' 2>/dev/null \
    | sort -u | grep -E "$LIB_T3_SESSION_ID" | sed "s/.*/'&'/" | paste -sd, -)"
  [ -n "$ids" ] || { printf '%s\n' "$LIB_T3_NO_SESSIONS"; return 0; }
  if [ -f "$db" ] && command -v sqlite3 >/dev/null 2>&1 && rows="$(sqlite3 -readonly -cmd ".timeout $LIB_T3_BUSY_MS" "$db" "
      SELECT json_object('session', s.native, 'by', json_extract(m.payload_json, '\$.createdBy'),
          'text', json_extract(m.payload_json, '\$.text'), 'at', m.created_at)
      FROM (SELECT json_extract(payload_json, '\$.appThreadId') AS thread, json_extract(payload_json, '\$.nativeThreadRef.nativeId') AS native
            FROM orchestration_v2_projection_provider_threads) s
      LEFT JOIN orchestration_v2_projection_messages m ON m.thread_id = s.thread AND m.role = 'user'
      WHERE s.native IN ($ids);" 2>/dev/null)"; then
    jq -sc '{ok: true, sessions: (group_by(.session) | map({key: .[0].session, value: map(select(.text != null))}) | from_entries)}' <<<"$rows"
  else
    printf '{"ok":false,"sessions":{}}\n'
  fi
}
# jq: `owner_marks($t3)` on the records of a transcript gives [{i, text, at}], the owner's messages with their record index and
# the time they were typed (null where the record has none).
# A T3 record takes one database row of the same text, written before it: the latest one not yet taken, and a row the user
# wrote only if it is newer than the floor. The floor starts LIB_T3_EARLY_S before the transcript and moves to each row
# taken, or to the time of a record that matched none. So no record can borrow an earlier message of the owner's. A record left without a row gives "": it approves nothing and still ends an earlier approval. A session T3
# does not know is a headless or loop run started from a T3 shell (it inherits the entrypoint) and counts as nothing.
# T3 Code's composer writes a skill as $name, and its database keeps that, while Claude Code records the command as /name:
# a row that starts with $name also has the same text as a record that starts with /name.
# shellcheck disable=SC2016  # $t3 is a jq variable
readonly LIB_OWNER_JQ='
  def text_of: if type == "string" then . elif type == "array" and all(.[]; .type != "tool_result")
      then ([.[] | select(.type == "text") | .text] | if length > 0 then join(" ") else empty end) else empty end;
  def injected: test("^\\s*(<(command-|local-command|task-notification|system-reminder)|Another Claude session)");
  def trimmed: gsub("^\\s+|\\s+$"; "");
  def as_slash: sub("^\\$(?<n>[A-Za-z][A-Za-z0-9:_-]*)(?=\\s|$)"; "/\(.n)");
  def t3_text:
    select(.isCompactSummary != true and .isMeta != true and .isSidechain != true and ((.origin == null) or .origin.kind == "human"))
    | (if .type == "user" then .message.content
       elif .type == "attachment" and .attachment.type == "queued_command" and .attachment.commandMode == "prompt" then .attachment.prompt
       else empty end) | text_of
    | select((injected or startswith("[T3 Code: the agent in T3 thread ")) | not);
  def plain_text:
    select(.type == "user" and .isCompactSummary != true and .isSidechain != true and .entrypoint != "sdk-cli" and .turnOrigin != "sdk")
    | select(if .origin then .origin.kind == "human"
             else (.isMeta != true) and ((.message.content | type) == "string") and (.message.content | injected | not)
             end)
    | .message.content
    | if type == "string" then . else ([.[]? | select(.type == "text") | .text] | join(" ")) end;
  def owner_marks($t3):
    . as $all
    | (first($all[] | .timestamp // empty | sub("\\.[0-9]+Z$"; "Z") | fromdate - $early | todate) // "") as $start
    | reduce range(0; $all | length) as $i ({marks: [], taken: {}, seen: {}, floor: $start};
        $all[$i] as $r
        | if $r.entrypoint != "t3-code" then reduce ($r | plain_text) as $t (.; .marks += [{i: $i, text: $t, at: $r.timestamp}])
          else reduce ($r | t3_text) as $t (.;
            if $r.uuid != null and .seen[$r.uuid] then .
            else .seen[$r.uuid // "-"] = true
            | if $t3.ok | not then .marks += [{i: $i, text: ""}]
              else ($r.sessionId // "") as $s
                | ($t3.sessions[$s]) as $rows
                | if $rows == null then .
                  else . as $state
                    | ([range(0; $rows | length) as $n | $rows[$n]
                        | select((.text | trimmed | . == ($t | trimmed) or as_slash == ($t | trimmed)) and .at <= ($r.timestamp // ""))
                        | select($state.taken["\($s) \($n)"] | not)
                        | select(.by != "user" or .at > $state.floor)
                        | {n: $n, by, at}] | max_by(.at)) as $row
                    | if $row == null then .floor = ([.floor, $r.timestamp // ""] | max) | .marks += [{i: $i, text: ""}]
                      else .taken["\($s) \($row.n)"] = true | .floor = ([.floor, $row.at] | max)
                        | if $row.by == "user" then .marks += [{i: $i, text: $t, at: $row.at}]
                          elif $row.by == "agent" then .
                          else .marks += [{i: $i, text: ""}] end
                      end
                  end
              end
            end)
          end)
    | .marks;
'
# One JSON string per owner message of transcript FILE, newlines kept. Outside T3 Code the owner messages counted are:
# `origin.kind` human when the field exists, else a plain text turn that is not meta, a compaction summary, command
# output, a task notice or a message from another session; a record with entrypoint sdk-cli or turnOrigin sdk (a headless
# `claude -p` prompt) never counts, nor does a report from a subagent. In T3 Code a message, typed between turns or while
# the agent works, counts when T3's database says the user wrote exactly that text (owner_marks above).
owner_texts() {   # owner_texts FILE
  jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(t3_authors "$1") "$LIB_OWNER_JQ"'
    [inputs | fromjson? | select(type == "object")] | owner_marks($t3[0])[] | .text | tojson' -r "$1" 2>/dev/null
}

# The text of every message the owner typed in transcript FILE, one per line.
owner_messages() {   # owner_messages FILE
  owner_texts "$1" | jq -r 'gsub("\n"; " ")' 2>/dev/null
}

# The text of the owner's latest message in transcript FILE, newlines kept; nothing when there is none.
owner_last_message() {   # owner_last_message FILE
  if owner_seen "$1"; then [ "$LIB_SEEN_STATE" = "$LIB_SEEN_NONE" ] || printf '%s\n' "$LIB_SEEN_TEXT"; return 0; fi
  owner_texts "$1" | tail -n 1 | jq -r . 2>/dev/null
}

# The time the owner typed their latest message in transcript FILE, as the record has it (T3 Code: the database row's); nothing
# when there is no message or no time. kit-bin/gates/reviewed decides with it which reviewed commit their word was about.
owner_last_time() {   # owner_last_time FILE
  if owner_seen "${1:-}"; then [ -z "$LIB_SEEN_AT" ] || printf '%s\n' "$LIB_SEEN_AT"; return 0; fi
  [ -n "${1:-}" ] && [ -r "$1" ] || return 0
  jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(t3_authors "$1") "$LIB_OWNER_JQ"'
    [inputs | fromjson? | select(type == "object")] | owner_marks($t3[0]) | last | .at // empty' -r "$1" 2>/dev/null
}

# agent_tool_session: names the agent tool this process runs in and its session. Prints `NAME PID SURE ID`: NAME is claude, codex,
# grok or antigravity; PID is that tool's process, or - when none was seen; SURE is 1 when a process of that tool is above this
# one (the tool's variables, which a tool started from another inherits, cannot fake that) and 0 when only the variables say so;
# ID is that tool's own session id, or -. Exit 1 in the owner's own terminal, where no agent's session is around this process.
# Exit 0 and no output when an agent is around but cannot be named.
agent_tool_session() (
  here="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
  # the caller may have read it already (agent_word_time), and it holds readonly names
  # shellcheck source=landing/owner-record.sh
  declare -F or_processes >/dev/null || source "$here/landing/owner-record.sh"
  unreadable=0; sure=1
  above="$(or_processes above "" "" "$OR_NEVER")" || unreadable=1
  read -r name pid _ <<<"${above:-}"
  [ "${name:-}" != agy ] || name="$OR_ANTIGRAVITY"
  case "${name:-}" in
    "$OR_CODEX") id="${CODEX_THREAD_ID:-}" ;;
    "$OR_GROK") id="${GROK_SESSION_ID:-}" ;;
    "$OR_ANTIGRAVITY") id="${ANTIGRAVITY_CONVERSATION_ID:-}" ;;
    "$LIB_TOOL_CLAUDE") id="${CLAUDE_CODE_SESSION_ID:-}" ;;
    *)
      sure=0
      if [ -n "${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}" ]; then name="$OR_CODEX" id="${CODEX_THREAD_ID:-}"
      elif [ -n "${GROK_SESSION_ID:-}" ] || [ "${GROK_AGENT:-}" = "$LIB_GROK_MARKER_ON" ]; then name="$OR_GROK" id="${GROK_SESSION_ID:-}"
      elif [ -n "${ANTIGRAVITY_CONVERSATION_ID:-}" ]; then name="$OR_ANTIGRAVITY" id="$ANTIGRAVITY_CONVERSATION_ID"
      elif [ "${CLAUDECODE:-}" = "$LIB_CLAUDE_MARKER_ON" ]; then name="$LIB_TOOL_CLAUDE" id="${CLAUDE_CODE_SESSION_ID:-}"
      elif [ -n "${name:-}" ] || [ "$unreadable" = 1 ]; then return 0
      else return 1; fi ;;
  esac
  printf '%s %s %s %s\n' "$name" "${pid:-$LIB_NONE}" "$sure" "${id:-$LIB_NONE}"
)

# agent_word_time: exit 1 in the owner's own terminal, where no agent's session is around this process. In a Claude Code, Codex,
# Grok or Antigravity session exit 0 and print the time of the owner's latest message there, or nothing when no record gives it.
agent_word_time() (
  here="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
  # shellcheck source=landing/owner-record.sh
  source "$here/landing/owner-record.sh"
  tool="$(agent_tool_session)" || return 1
  [ -n "$tool" ] || return 0
  read -r name pid _ id <<<"$tool"
  [ "$pid" != "$LIB_NONE" ] || pid=""
  [ "$id" != "$LIB_NONE" ] || id=""
  [[ "$id" =~ $LIB_T3_SESSION_ID ]] || return 0
  if [ "$name" = "$LIB_TOOL_CLAUDE" ]; then
    for file in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$id.jsonl"; do
      [ -f "$file" ] || continue
      owner_last_time "$file"
      return 0
    done
    return 0
  fi
  record="$(mktemp "${TMPDIR:-/tmp}/word-time.XXXXXX")" || return 0
  if or_homes_hold "${pid:-}" && owner_record "$name" "$id" "" "$record"; then owner_last_time "$record"; fi
  rm -f "$record"
  return 0
)

# require_reviewed REV SELECTOR...: a landing tool calls it with the commit it is about to put on the target, and with the
# selector of kit-bin/gates/reviewed (--branch B, --cr N) plus --base REF. In an agent's session REV must be covered by the
# record of what the owner was shown; in their own terminal nothing is asked. Exit 1, the reason on stderr.
require_reviewed() {
  local word why
  word="$(agent_word_time)" || return 0
  why="$("$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/gates/reviewed" check --rev "$1" "${@:2}" --word "$word" 2>&1)" && return 0
  printf '%s: %s\n' "${0##*/}" "${why:-kit-bin/gates/reviewed could not check the commit the owner was shown}" >&2
  return 1
}

# session_activity FILE: prints one JSON object read from session transcript FILE: `owner_last` (the time of the last
# owner message, as owner_messages counts one, in UTC as YYYY-MM-DDTHH:MM:SSZ, else null) and `open_question` (true when no
# owner message comes after the session's last agent message and that last agent turn asks the owner something). The turn
# is every record after the last owner message; a record of a subagent (isSidechain), a meta record and an API error are
# not the agent's. A turn asks only when it has an AskUserQuestion tool call with no tool result for its id later in the
# file. A question in the text never counts: most are ordinary follow-ups, and they kept finished requests from merging. An
# empty or unreadable file gives null and false. The owner test is the one in owner_messages; keep both alike.
session_activity() {   # session_activity FILE
  jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(t3_authors "$1") "$LIB_OWNER_JQ"'
    [inputs | fromjson? | select(type == "object")] as $r
    |       def agent: .type == "assistant" and .isSidechain != true and .isMeta != true and .isApiErrorMessage != true;
      def blocks: (.message.content | if type == "array" then . else [] end);
    ([$r | owner_marks($t3[0])[] | .i] | last) as $o
    | ([range(0; $r | length) | select($r[.] | agent)] | last) as $a
    | (if $o == null then 0 else $o + 1 end) as $from
    | [$r[$from:][] | select(agent)] as $turn
    | [$r[$from:][] | blocks[]? | select(.type == "tool_result") | .tool_use_id] as $answered
    | ([$turn[] | blocks[]? | select(.type == "tool_use" and .name == "AskUserQuestion") | .id]
        | map(select(. as $id | $answered | index($id) | not)) | length > 0) as $ask
    | {owner_last: (if $o == null then null else ($r[$o].timestamp // null | if . then sub("\\.[0-9]+Z$"; "Z") else . end) end),
       open_question: (($a != null) and (($o == null) or ($o < $a)) and $ask)}' "$1" 2>/dev/null \
    || printf '{"owner_last":null,"open_question":false}\n'
}

# owner_said_merge FILE [BRANCH...]: exit 0 when the owner's latest message in transcript FILE gives explicit approval to
# land. Only the latest message counts: an earlier "merge" is stale once the owner has typed anything else, so withdrawal
# needs no parsing of its own. An approving sentence has one of two anchored shapes, after a short lead-in (yes, ok, please,
# go ahead and, you can, let's, looks good): the verb "merge" as the whole word (not merged, merge-base, "the merge", "merge
# conflict") with an optional item id (#6, ENG-42) and a short tail (it, now, please, then push); or a delivery verb (deliver, ship, land, push, release, bring,
# take, in any form), at most a few words, then to, into, up to, onto or on, then develop, dev, main, master, production,
# prod or one of the BRANCH names (the adapter's dev and production branches): "ship it to develop". Any other text around
# the verb ("avoid merge", "I refuse to merge", "I am worried about merge") is no approval: the allowlist is the rule, not a
# list of refusals. It does not approve either when the sentence is a question, a hedge (if, unless, whether, until, later),
# a negation (don't, do not, never, without, not yet) or a report of what was said or typed; when the word is inside
# quotation marks, a code span, a fenced block, a block quote or pasted content; or when anywhere in the message the owner
# holds off, stops, cancels or withdraws, or a sentence reverses ("Actually no", "wait", a bare "no"). An odd number of
# mark of a quotation (straight, curly, low or angle, mixed pairs too) that nothing closes is no approval; an apostrophe
# inside a word is none. A line that ends unfinished in a negation, a hedge or a condition ("please do not", "tell me if",
# "should I") is one sentence with the next, but for a line that is a whole answer ("12. no"; "#12 no" forbids item 12). A
# clause about how the merge went ("After the merge, run /release", "If the merge fails, tell me") holds nothing back. A
# later sentence that holds the merge back ("Wait until I approve", "Not
# now", "Only after I approve", "Please don't") takes it away. A sentence that forbids a merge or a delivery (a negation beside such a verb) blocks the
# approval of another one when it names no id, or an id the message approves: "merge #5. Do not merge #5." approves
# nothing, "merge #5. Don't merge #6" approves 5. A missing or unreadable transcript is no proof: exit 1. The merge-word
# and push-guard hooks both call it.
#
# owner_merge_items FILE [BRANCH...]: the same test, and prints the item ids that the approval names, one per line,
# upper case, without "#"; nothing for a bare "merge". An approval that names items approves those only, so each
# caller holds what it lands against this list (items_cover). An id is digits or a tracker key (ENG-42), each with an
# optional slice part (5.2), or the id in a `<type>/<id>-<slug>` branch name. Ids are read from every approving sentence;
# only when none of those holds one, from a sentence that holds nothing but ids ("merge !5", "merge. Only #5."). A
# delivery sentence names what stands before its branch, else what follows it. Ids match exactly: 42 is not ENG-42,
# and 5 is neither 5.2 nor 66.
owner_said_merge() {   # owner_said_merge FILE [BRANCH...]
  owner_merge_items "$@" >/dev/null
}

# owner_merge_items reads the strict shapes above: push-guard, the tag rules and /auto-ship ask it.
owner_merge_items() { owner_verb_items "$LIB_OSM_MERGE" "$@"; }   # owner_merge_items FILE [BRANCH...]

# owner_said_release FILE: exit 0 when the owner's latest message is only the word "release", with the lead-in and the tail
# that a bare "merge" may have ("yes, release", "release it please"). The whole message counts: an id, a version, a branch,
# a question, a quotation, pasted text, a command such as /release or any other sentence makes it no approval, and so does
# praise of a release ("good release"). Only push-guard's tag rule asks it (hooks/push-guard/tags.sh), for one version tag:
# it approves no merge and no push of a branch.
owner_said_release() {   # owner_said_release FILE
  owner_verb_items "$LIB_OSM_RELEASE" "${1:-}" >/dev/null
}

# owner_verb_items VERB FILE [BRANCH...]: the reader behind the two above. VERB is the word that approves.
owner_verb_items() {
  [ -n "${2:-}" ] && [ -f "$2" ] && [ -r "$2" ] || return 1
  local verb="$1" f="$2"; shift "$LIB_OSM_FIXED_ARGS"
  owner_last_message "$f" | OSM_VERB="$verb" OSM_RELEASE="$LIB_OSM_RELEASE" OSM_BRANCHES="$*" OSM_MIDDLE_WORDS="$LIB_OSM_MIDDLE_WORDS" OSM_DENIED_WORDS="$LIB_OSM_DENIED_WORDS" perl -e '
    my @n = (qw(develop dev main master production prod), grep { length } split(" ", $ENV{OSM_BRANCHES} // ""));
    my $names = join "|", map { quotemeta } sort { length($b) <=> length($a) } @n;
    my $apos = "(?:\x27|\xe2\x80\x99)";
    my $PAIR = () = qw(text terminator);   # split keeps each terminator beside its text
    local $/; my $t = <STDIN>; exit 1 unless defined $t && length $t;
    my $verb = quotemeta $ENV{OSM_VERB};
    my $whole = $ENV{OSM_VERB} eq $ENV{OSM_RELEASE};   # the message has to be the word and nothing else
    # Letters, blanks and plain punctuation (a curly apostrophe, a dash and an ellipsis too): no digit, "?", "/", mark of a
    # quotation, tag of pasted text, emoji or letter of another alphabet.
    exit 1 if $whole && $t !~ /\A(?:[A-Za-z\s.,:;!\x27-]|\xe2\x80[\x93\x94\x99\xa6])+\z/;
    exit 1 if $whole && $t =~ /[A-Za-z]-|-[A-Za-z]/;   # "release-please" is a tool and "--release" a flag
    exit 1 if $whole && $t =~ /(?<!\blook\s)(?<!\blooks\s)\b(?:good|great|fine|perfect)\s+$verb\b/i;
    $t =~ s{<pasted_content\b[^>]*>.*?</pasted_content[^>]*>}{ }gs;
    $t =~ s{```.*?```}{ }gs;
    $t =~ s{^[ \t]*>.*$}{ }gm;
    my $id = qr/(?:[A-Z][A-Z0-9]*-)?\d+(?:\.\d+)*/i;
    # Every quotation mark: the straight two, \x{2018} to \x{201F}, and the angle ones.
    my $mark = qr/\x27|"|\xe2\x80[\x98-\x9f\xb9\xba]|\xc2[\xab\xbb]/;
    # A quoted id is still the owner naming it: "merge `#5`". So is a quoted branch after "to".
    $t =~ s{(?<![A-Za-z0-9])(?:$mark|`)[ \t]*(#?$id)[ \t]*(?:$mark|`)(?![A-Za-z0-9])}{ $1 }g;
    $t =~ s{\b(to|into|onto|on)(\s+(?:the\s+)?)(?:$mark|`)($names)(?:$mark|`)(?![A-Za-z0-9])}{$1$2$3}gi;
    # Quoted text is not the owner asking: it becomes a word of its own, so that "merge \x{2018}the other one\x{2019}" is
    # no bare "merge". An apostrophe inside a word, or after a plural, is no quotation mark.
    my @q = split /($mark)/, $t;
    my ($kept, $open) = ("", 0);
    for (my $i = 0; $i < @q; $i++) {
      my $part = $q[$i];
      if ($i % $PAIR) {
        my ($before, $after) = ($q[$i - 1], $q[$i + 1] // "");
        if (!(($part eq "\x27" || $part eq "\xe2\x80\x99") && $before =~ /[A-Za-z0-9]\z/
            && ($after =~ /^[A-Za-z0-9]/ || (!$open && $before =~ /[sS]\z/)))) {
          $kept .= " QUOTED_TEXT " unless $open;
          $open = !$open;
          next;
        }
      }
      $kept .= $part unless $open;
    }
    exit 1 if $open;
    $t = $kept;
    $t =~ s{`[^`]*\b(?:merge|deliver|ship|land|push|release|bring|take)\w*\b[^`]*`}{ QUOTED_TEXT }gi;
    $t =~ s{\b(?:don$apos?t|do not|no need to|without)\s+(?:wait|hesitat|worr|ask|forget)\w*}{ }gi unless $whole;
    # A line that stops in the middle of a refusal, a hedge or a condition is one sentence with the next one.
    my $unfinished = qr/(?:\b\w+n${apos}t|\b(?:dont|not|never|no|nor|cannot|if|unless|until|before|after|once|when|while|whether|without|maybe|perhaps|only|to|yet|should\s+(?:i|we)|(?:can|could|would|will)\s+you))/i;
    # A line that is a whole answer ("no", "12. no", "#12 nope") is finished, so the next line is not part of it.
    my $answer = qr/^\W*(?:#?$id\W+)?(?:no|nope|nah|nor)\W*$/i;
    $t =~ s{^([^\n]*?$unfinished)[ \t\r]*\n\s*}{my ($whole, $line) = ($&, $1); $line =~ $answer ? $whole : "$line "}gme;
    $t =~ s{^([^\n]*(?:\b\w+n${apos}t\b|\b(?:not|never|if|unless|until|before|after|once|when)\b)[^\n]*[,:])[ \t\r]*\n\s*}{$1 }gim;
    exit 1 if $t =~ /\b(?:hold\s+(?:off|on)|stop|cancel\w*|abort\w*|withdr[ae]w\w*|revok\w+|retract\w*|rescind\w*|never\s*mind|scratch\s+that|second\s+thoughts?|not\s+yet|call\s+it\s+off|take\s+(?:it|that)\s+back)\b/i;
    # An approving sentence is anchored: a short lead-in (yes, ok, please, go ahead and, you can ...), the verb, a short tail
    # (it, now, please, then push). Anything else around the verb ("avoid merge", "I refuse to merge", "worried about merge",
    # "the merge") is no approval, so no list of refusals has to be kept.
    my $lead = qr/(?:(?:yes|yeah|yep|yup|ok|okay|sure|alright|all\s+right|fine|good|great|perfect|lgtm|approved?|please|pls|now|just|and|so|then|thanks|thank\s+you|go\s+ahead(?:\s+and)?|you\s+(?:can|may|could)(?:\s+now)?|feel\s+free\s+to|let${apos}?s|looks?\s+good)\b\W*)*/i;
    my $item = qr/(?:\W+$id\b)?/i;   # "merge #6", "merge ENG-42", "merge 5.2"
    # A sentence that holds only ids, which punctuation split off its verb.
    my $only = qr/^\W*(?:(?:only|just|and|also|the|items?|pr|mr|number)\W+)*$id(?:\W+(?:(?:and|only)\W+)*$id)*\W*$/i;
    my $tail = qr/$item(?:\W+(?:it|this|that|them|these|all|everything|now|please|pls|then|too|thanks|thank\s+you)\b)*(?:\W+(?:and|then)\W+(?:push|ship|land|release|deploy|deliver)\w*(?:\W+(?:it|this|them)\b)*)?\W*/i;
    my $MIDDLE_WORDS = $ENV{OSM_MIDDLE_WORDS};   # most words between a delivery verb and "to <branch>"
    my $DENIED_WORDS = $ENV{OSM_DENIED_WORDS};   # most words between "no" and the merge it denies
    my $merge = qr/^\W*$lead\b$verb\b$tail$/i;
    my $only_lead = qr/^\W*$lead$/i;   # "Yes." before the word, "Thanks!" after it
    my $deliver = qr/^\W*$lead(?:deliver|ship|land|push|release|bring|take)\w*\b(?:\s+[^\s.]+){0,$MIDDLE_WORDS}?\s+(?:up\s+to|into|onto|to|on)\s+(?:the\s+)?[`"\x27]?(?:$names)(?![\w\/-])/i;
    my $said = qr/\b(?:said|says|say|saying|told|wrote|typed?|quot\w+|called|means?|meant|word|asked?|asking)\b/i;
    my $neg = qr/(?:\b\w+n${apos}t\b|\b(?:not|never|without|cannot|dont|nor)\b)/i;
    my $hedge = qr/\b(?:if|unless|whether|until|later|maybe|perhaps|might)\b/i;
    my $ask = qr/^\W*(?:(?:so|and|ok|okay|hmm|well|then)\W+)*(?:can|could|should|shall|would|will|may|might|do|does|did|is|are|am|was|were|have|has|what|when|where|why|how|who|which|whether|want|ready)\b/i;
    my $reverse = qr/(?:^\W*(?:(?:actually|oh|well|wait|hmm)\W+)*(?:no|nope|nah|wait|hmm)\W*$)|\bactually\W+(?:no|nope|nah|wait|hold|stop|cancel|never|not|don|do\s+not|scratch)/i;
    my $doing = qr/\b(?:merg|deliver|ship|land|push|releas)\w*|\b(?:bring|take)\b.*\b(?:to|into|onto)\s+(?:the\s+)?(?:$names)\b/i;
    my $denial = qr/(?:\b\w+n${apos}t\b|\b(?:not|never|cannot|dont|nor)\b)/i;
    # A later sentence that holds the merge back. After one of the conditions it starts with a main clause may follow ("If CI
    # fails, tell me"): then it counts only when it is about the approval or the merge itself. "After that" and "once it is
    # merged" speak of what comes after the merge.
    my $first = qr/^\W*(?:(?:please|pls|but|and|also|just|no|oh|actually|ok|okay)\W+)*/i;
    my $held = qr/$first(?:wait\b|hold\b|only\s+(?:after|when|once|if)\b|not\s+(?:before|until|now|yet|today|so\s+fast|right\s+now|just\s+yet)\b|(?:(?:don${apos}?t|do\s+not|not)\W*(?:please\W*)?$))/i;
    my $after_merge = qr/(?:that|this|which|merg\w*|done|finished|it(?:\W+is|${apos}s)?\W+(?:merged|done|in|landed)|you(?:\W+are|${apos}re)?\W+(?:done|finished))\b/i;
    my $condition = qr/$first(?:(?:before|until|unless|if)\b|(?:after|once|when)\b(?!\s+$after_merge))/i;
    # A clause about how the merge went ("After the merge, run /release", "If the merge fails, tell me") says what to do
    # next, and holds nothing back.
    my $done = qr/(?:done|finished|completed?|through|landed|merged|in)/i;
    my $went = qr/(?:after|once|when)\s+(?:the\s+merge(?:\s+(?:is|has\s+been|has)\s+$done)?|(?:it|that)(?:\s+(?:is|has\s+been|has)|${apos}s)\s+$done|you(?:\s+(?:have|are)|${apos}(?:ve|re))?\s+$done(?:\s+(?:it|that))?)/i;
    my $failed = qr/if\s+(?:the\s+merge|merging|it|that)\s+(?:fails|failed|breaks|errors(?:\s+out)?|goes\s+wrong)/i;
    my $follow_up = qr/$first(?:$went|$failed)\s*,\s*\S/i;
    # "#12 no": the answer no, for that item.
    my $item_no = qr/^\W*#?$id\W+(?:no|nope|nah|nor)\W*$/i;
    my $main_clause = qr/,\s*\S/;
    my $about_approval = qr/\bI\s+(?:approve|say|ok|okay|confirm|review|check|look|have)\b|\b(?:merg|ship|land)\w*|\bdo\s+(?:it|so|that)\b/i;
    my $none_of = qr/\b(?:no|without)\W+(?:\w+\W+){0,$DENIED_WORDS}?(?:merg(?!\w*\W+conflict)|deliver|ship|land|push|releas)/i;
    my ($ok, $blocked) = (0, 0);
    my %forbidden;   # ids of the sentences that forbid a merge or a delivery
    my (%named, %loose);   # ids of approving sentences; ids of id-only sentences, which count only when those have none
    my $ids = sub {
      my ($s) = @_;
      $s =~ s{(?:up\s+to|into|onto|to|on)\s+(?:the\s+)?[`"\x27]?(?:$names)(?![\w\/-])}{ }gi;
      return map { uc } $s =~ m{\b[a-z]+/($id)(?=-)}gi, $s =~ m{(?<![\w.\/-])($id)(?![\w\/-])}g;
    };
    my @p = split /((?:[!?;]|(?<!\d)\.|\.(?!\d))+|\n+)/, $t;   # a dot inside 5.2 ends no sentence
    for (my $i = 0; $i < @p; $i += $PAIR) {
      my ($s, $term) = ($p[$i], $p[$i + 1] // "");
      exit 1 if $whole && $s !~ $merge && $s !~ $only_lead;
      if ($s =~ $reverse) { $blocked = 1; next }
      my $hit = ($s =~ $merge || $s =~ $deliver) ? 1 : 0;
      if (!$hit) {
        $blocked = 1 if $s =~ $held || ($s =~ $condition && $s !~ $follow_up && ($s !~ $main_clause || $s =~ $about_approval));
        if ($s =~ $item_no) { $forbidden{$_} = 1 for $ids->($s) }
        elsif ($s =~ $only) { $loose{$_} = 1 for $ids->($s) }
        elsif (($s =~ $denial && $s =~ $doing) || $s =~ $none_of) {
          my @no = $ids->($s);
          $blocked = 1 unless @no;
          $forbidden{$_} = 1 for @no;
        }
        next;
      }
      # A delivery sentence names what stands before its branch; only with no id there, what follows it.
      my ($head, $rest) = $s =~ $deliver ? (substr($s, 0, $+[0]), substr($s, $+[0])) : ($s, "");
      my @found = $ids->($head);
      @found = $ids->($rest) unless @found;
      $named{$_} = 1 for @found;
      if ($term =~ /\?/ || $s =~ $ask || $s =~ $said || $s =~ $neg || $s =~ $hedge) { $blocked = 1; next }
      $ok = 1;
    }
    my $out = %named ? \%named : \%loose;
    # A bare "merge" approves every id, the forbidden one too. A request and an item of one number are held against each
    # other: merge-word marks a number that names a request (REQUESTNO-12, LINK0-12).
    my $plain = sub { my ($i) = @_; $i =~ s/^(?:REQUESTNO|LINK\d+)-//; return $i };
    my %out_plain = map { $plain->($_) => 1 } keys %$out;
    exit 1 unless $ok && !$blocked && !(%forbidden && (!%$out || grep { $out_plain{$plain->($_)} } keys %forbidden));
    print "$_\n" for sort keys %$out;
    exit 0'
}

# The reading for the merge of a request and a land command (merge-word, owner-word): the whole message in a short list of
# forms, which hooks/merge-word/rest.pl holds. Same output and exit code as owner_merge_items.
owner_order_items() {   # owner_order_items FILE [BRANCH...]
  [ -n "${1:-}" ] && [ -f "$1" ] && [ -r "$1" ] || return 1
  local here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || return 1
  owner_last_message "$1" | perl "$here/../hooks/merge-word/rest.pl"
}

# items_cover NAMED ID...: exit 0 when there is at least one ID and every ID is in NAMED, the lines owner_merge_items
# printed, whatever the case. No ID is no proof, so it fails. So does a tr that fails: its empty answer would match the
# empty NAMED of the same failure, and every ID would count as named.
items_cover() {   # items_cover NAMED ID...
  local named id
  named="$(printf '%s\n' "$1" | tr '[:lower:]' '[:upper:]')" || return 1
  shift
  [ $# -gt 0 ] || return 1
  for id in "$@"; do
    id="$(printf '%s' "${id#\#}" | tr '[:lower:]' '[:upper:]')" && [ -n "$id" ] || return 1
    grep -qxF -- "$id" <<<"$named" || return 1
  done
}

# --- the project adapter: agent-kit.json (B-factory) ---------------------------------------------------------------
# Where a project tells kit tools its commands. First hit wins: $AGENT_KIT_PROJECT (a path), then
# <git toplevel>/agent-kit.json, then <main worktree>/private/agent-kit.json (the folder holding the git common dir,
# so a linked worktree finds it). Prints the path, or nothing.
project_config() {
  local top common main
  if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then echo "$AGENT_KIT_PROJECT"; return 0; fi
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  if [ -f "$top/$LIB_ADAPTER_FILE" ]; then echo "$top/$LIB_ADAPTER_FILE"; return 0; fi
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 0
  main="$(dirname "$common")"
  if [ -f "$main/$LIB_PRIVATE_DIR/$LIB_ADAPTER_FILE" ]; then echo "$main/$LIB_PRIVATE_DIR/$LIB_ADAPTER_FILE"; fi
  return 0
}

# The value of a jq path (".coverage.command") in the adapter, as written; nothing when there is no adapter or key.
project_key() {   # project_key KEY
  local f
  f="$(project_config)"
  [ -n "$f" ] || return 0
  jq -r "$1 | select(. != null)" "$f" 2>/dev/null || true
}

# dev_branch: environments.dev.branch, default main. A checkout with no adapter at all asks the one committed on the
# remote's default branch, else on main, so that a branch from before the setup still finds the development branch.
dev_branch() {
  local dev ref
  dev="$(project_key "$LIB_KEY_DEV_BRANCH")"
  if [ -z "$dev" ] && [ -z "$(project_config)" ]; then
    for ref in "${LIB_ORIGIN_REFS}HEAD" "$LIB_ORIGIN_REFS$LIB_DEFAULT_BRANCH"; do
      dev="$(GIT_NO_LAZY_FETCH=1 git cat-file blob "$ref:$LIB_ADAPTER_FILE" 2>/dev/null | jq -r "$LIB_KEY_DEV_BRANCH // empty" 2>/dev/null)"
      [ -z "$dev" ] || break
    done
  fi
  printf '%s\n' "${dev:-$LIB_DEFAULT_BRANCH}"
}

# committed_dev_adapter: agent-kit.json as committed on the development branch, as last fetched. Exit 1 when there is none
# there: no remote branch, or the file is not committed on it or is no JSON object. Nothing is fetched.
committed_dev_adapter() {
  local json
  json="$(GIT_NO_LAZY_FETCH=1 git cat-file blob "$LIB_ORIGIN_REFS$(dev_branch):$LIB_ADAPTER_FILE" 2>/dev/null)" || return 1
  jq -e 'type == "object"' <<<"$json" >/dev/null 2>&1 || return 1
  printf '%s\n' "$json"
}

# dev_adapter: the same, and none when $AGENT_KIT_PROJECT names an adapter, which then stands for it.
dev_adapter() {
  [ -z "${AGENT_KIT_PROJECT:-}" ] || [ ! -f "$AGENT_KIT_PROJECT" ] || return 1
  committed_dev_adapter
}

# feature_docs_mode: `feature_docs` of the development branch, so that a checkout that is behind cannot skip the rule; the
# checkout's own when the development branch has no adapter. Nothing when the key is not set.
feature_docs_mode() {
  local json
  if json="$(dev_adapter)"; then jq -r "$LIB_KEY_FEATURE_DOCS | select(. != null)" <<<"$json" 2>/dev/null || true
  else project_key "$LIB_KEY_FEATURE_DOCS"; fi
}

# feature_docs_unset: exit 0 when the committed adapter (development branch, else HEAD) names a tracker and no feature_docs.
feature_docs_unset() {
  local json
  json="$(dev_adapter)" || json="$(git cat-file blob "HEAD:$LIB_ADAPTER_FILE" 2>/dev/null)" || return 1
  jq -e 'type == "object" and (.tracker | type) == "object" and (has("feature_docs") | not)' <<<"$json" >/dev/null 2>&1
}

# The ref a change is diffed against: FLAG (a --base value, may be empty), else the adapter's `base`, else
# origin/<environments.dev.branch> when set, else origin/main. A repo with no remote named origin and no
# refs/remotes/origin/* has no origin to diff against: there it is the local branch, without the origin/ prefix.
project_base() {   # project_base [FLAG]
  local b="${1:-}" dev prefix="$LIB_ORIGIN/"
  [ -n "$b" ] || b="$(project_key "$LIB_KEY_BASE")"
  if [ -z "$b" ]; then
    dev="$(project_key "$LIB_KEY_DEV_BRANCH")"
    if [ -z "$(git remote get-url "$LIB_ORIGIN" 2>/dev/null)" ] && [ -z "$(git for-each-ref --count=1 "$LIB_ORIGIN_REFS" 2>/dev/null)" ]; then
      prefix=
    fi
    b="$prefix${dev:-$LIB_DEFAULT_BRANCH}"
  fi
  echo "$b"
}

# local_dev_ref: refs/heads/<environments.dev.branch, default main> when that local branch exists, else nothing.
local_dev_ref() {
  local dev
  dev="$(project_key "$LIB_KEY_DEV_BRANCH")"; dev="$LIB_HEADS_PREFIX${dev:-$LIB_DEFAULT_BRANCH}"
  git show-ref --verify --quiet "$dev" && echo "$dev"
  return 0
}

# --- evidence that the project's full check passed ---------------------------------------------------------------------
# One definition for check-commit, test-first, auto-land, playtest-verdict and catch-up. A pass belongs to the declared
# `check`, not to a commit alone: its identity is the sha256 of the policy version, this platform, the adapter's check,
# check_passed, parts and check_inputs, and the content of each file or folder check_inputs names (a path relative to the
# adapter's folder, or absolute: a schema, a fixture, a toolchain pin outside the tree). Two evidence stores hold it: the
# marker <git common dir>/agent-kit/checks/<sha> (stamp, identity, epoch) and a tree pass in check-ledger with the same
# identity. A legacy marker or ledger row has no identity and proves nothing. A pass older than LIB_PASS_MAX_AGE proves
# nothing, and a copy of a pass keeps the time of the run that earned it (check_pass_record ORIGIN), so no reader renews it. A
# later failure of the same tree and identity in the ledger cancels an earlier pass in both stores. A commit that changes the
# check's own settings has its pass under its own identity, which check_pass_valid also takes from another folder.

# tree_clean: exit 0 only when `git status --porcelain` ran and printed nothing. A status that fails (no repository, a
# locked or broken index) is not a clean tree: it exits 1, so a caller never reads an error as "nothing changed".
tree_clean() {
  local status
  status="$(git status --porcelain 2>/dev/null)" || return 1
  [ -z "$status" ]
}

# check_inputs_valid ADAPTER: exit 0 when the adapter's `check_inputs` is absent or an array of non-empty one-line strings.
check_inputs_valid() {
  jq -e --arg inputs "$LIB_KEY_CHECK_INPUTS" '
    if has($inputs) then
      .[$inputs] | type == "array" and all(.[]; type == "string" and length > 0 and (contains("\n") | not))
    else true end' "$1" >/dev/null 2>&1
}

# check_identity [ADAPTER]: prints the identity of the declared check; exit 1, printing nothing, when the adapter (default:
# the one in use) has no `check`, when `check_inputs` is not an array of non-empty one-line strings, or when an input that
# exists cannot be read.
check_identity() {
  local adapter dir doc entry path digest lines=""
  adapter="${1:-$(project_config)}"; [ -n "$adapter" ] || return 1
  check_inputs_valid "$adapter" || return 1
  doc="$(jq -S -c --argjson policy "$LIB_CHECK_POLICY" --arg inputs "$LIB_KEY_CHECK_INPUTS" '
    def norm: if type == "string" then gsub("^\\s+|\\s+$"; "") else . end;
    select((.check | type) == "string" and ((.check | norm) != ""))
    | {policy: $policy, check: (.check | norm), check_passed: ((.check_passed // null) | norm), parts: (.parts // null),
       inputs: (.[$inputs] // [])}' "$adapter" 2>/dev/null)" || return 1
  [ -n "$doc" ] || return 1
  dir="$(cd "$(dirname "$adapter")" && pwd)"
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    case "$entry" in /*) path="$entry" ;; \~/*) path="$HOME/${entry#\~/}" ;; *) path="$dir/$entry" ;; esac
    if [ -e "$path" ]; then digest="$(tree_hash "$path")" || return 1; [ -n "$digest" ] || return 1; else digest="$LIB_INPUT_MISSING"; fi
    lines="$lines$entry $digest"$'\n'
  done < <(jq -r '.inputs[]' <<<"$doc")
  printf '%s\n%s\n%s' "$doc" "$(uname -sm)" "$lines" | shasum -a "$LIB_SHA_BITS" | cut -d' ' -f1
}

# check_marker_file SHA: the marker path for the full commit SHA, in the git common dir shared by every linked worktree.
check_marker_file() {
  local common
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  printf '%s/%s/%s/%s\n' "$common" "$LIB_PASS_STATE_DIR" "$LIB_PASS_CHECKS_DIR" "$1"
}

# check_epoch_fresh EPOCH: exit 0 when EPOCH is whole seconds, less than LIB_PASS_MAX_AGE old and not in the future.
check_epoch_fresh() {
  local now
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  now="${AGENT_KIT_LEDGER_NOW:-$(date +%s)}"
  [ $((now - $1)) -lt "$LIB_PASS_MAX_AGE" ] && [ "$1" -le $((now + LIB_PASS_MAX_SKEW)) ]
}

# check_ledger_last REV IDENTITY: prints `RESULT EPOCH` of the latest ledger row for REV's tree and IDENTITY; exit 1 with none,
# another status when the ledger tool could not run (a caller that needs a clean answer treats that as no proof).
check_ledger_last() {
  [ -n "$2" ] || return "$LIB_LEDGER_RC_ERROR"
  "$(kit_tool "$LIB_PASS_LEDGER_TOOL")" last --tree --identity "$2" --rev "$1" 2>/dev/null
}

# check_marker_valid REV IDENTITY: exit 0 when REV has a marker made for IDENTITY less than LIB_PASS_MAX_AGE old, and the
# ledger holds no failure of that tree and identity at or after the marker's time.
check_marker_valid() {
  local sha file id epoch last result at rc
  sha="$(git rev-parse --verify --quiet "$1^{commit}")" || return 1
  file="$(check_marker_file "$sha")" || return 1
  [ -s "$file" ] || return 1
  { IFS= read -r _; IFS= read -r id; IFS= read -r epoch; } <"$file"
  [ -n "$2" ] && [ "$id" = "$LIB_PASS_IDENTITY_PREFIX$2" ] || return 1
  epoch="${epoch#"$LIB_PASS_EPOCH_PREFIX"}"
  check_epoch_fresh "$epoch" || return 1
  last="$(check_ledger_last "$sha" "$2")"; rc=$?
  case "$rc" in
    0) read -r result at <<<"$last"
       case "$at" in ''|*[!0-9]*) return 1 ;; esac
       { [ "$result" != "$LIB_LEDGER_FAIL" ] || [ "$at" -lt "$epoch" ]; } || return 1 ;;
    1) ;;           # the ledger has no row for this tree and identity
    *) return 1 ;;  # the ledger could not be read: a failure may be recorded there, so the marker proves nothing
  esac
  return 0
}

# check_ledger_pass_epoch REV IDENTITY: prints the epoch of the pass that is the latest ledger row for REV's tree and
# IDENTITY, when that pass is fresh; exit 1 otherwise (no row, a later failure, too old).
check_ledger_pass_epoch() {
  local last result at
  last="$(check_ledger_last "$1" "$2")" || return 1
  read -r result at <<<"$last"
  [ "$result" = "$LIB_LEDGER_PASS" ] && check_epoch_fresh "$at" || return 1
  echo "$at"
}

# check_ledger_valid REV IDENTITY: exit 0 when check-ledger holds a fresh tree pass for REV's tree made for IDENTITY, and no
# later failure.
check_ledger_valid() {
  check_ledger_pass_epoch "$1" "$2" >/dev/null
}

# check_checkout PATH...: writes the files at or under each PATH of the index into the work tree, as a checkout does (line
# endings and filters; unlike `git archive`, no export attributes). Runs in check_commit_identity, at its work tree's root.
check_checkout() {
  local path specs=()
  for path in "$@"; do specs+=(":(literal)$path"); done
  git ls-files -z -- "${specs[@]}" >../list 2>/dev/null && git checkout-index -f -z --stdin <../list >/dev/null 2>&1
}

# check_commit_identity REV: check_identity as commit REV has it: its agent-kit.json and relative check_inputs (missing there
# = missing), absolute and ~ inputs from disk. Exit 1 when that cannot be worked out, or an input holds `..`. A subshell, so
# its EXIT trap removes the temp folder and leaves the caller's trap alone; the repository's own index is not touched.
check_commit_identity() (
  git_dir="$(git rev-parse --absolute-git-dir 2>/dev/null)" && rev="$(git rev-parse --verify --quiet "$1^{commit}")" || exit 1
  tmp="$(mktemp -d 2>/dev/null)" || exit 1
  trap 'cd / && rm -rf "$tmp"' EXIT
  mkdir "$tmp/tree" && cd "$tmp/tree" || exit 1
  export GIT_DIR="$git_dir" GIT_WORK_TREE="$tmp/tree" GIT_INDEX_FILE="$tmp/index"
  git read-tree "$rev" 2>/dev/null && git ls-files -s >../list || exit 1
  # A link may point anywhere in the tree: with one, the whole commit is written.
  if awk -v mode="$LIB_GIT_LINK_MODE" '$1 == mode { found = 1 } END { exit !found }' ../list; then
    git checkout-index -a -f >/dev/null 2>&1 || exit 1
  else
    check_checkout "$LIB_ADAPTER_FILE" || exit 1
  fi
  jq -e -s 'length == 1 and (.[0] | type == "object")' "$LIB_ADAPTER_FILE" >/dev/null 2>&1 && check_inputs_valid "$LIB_ADAPTER_FILE" || exit 1
  while IFS= read -r entry; do
    case "$entry" in /* | \~/*) continue ;; esac
    case "/$entry/" in */../*) exit 1 ;; esac
    check_checkout "$entry" || exit 1
  done < <(jq -r --arg inputs "$LIB_KEY_CHECK_INPUTS" '.[$inputs] // [] | .[]' "$LIB_ADAPTER_FILE")
  check_identity "$tmp/tree/$LIB_ADAPTER_FILE"
)

# check_pass_for REV IDENTITY: exit 0 when either store holds a valid pass.
check_pass_for() { check_marker_valid "$1" "$2" || check_ledger_valid "$1" "$2"; }

# check_own_pass_valid REV: exit 0 when REV has a valid pass under its own identity, and that counts: the adapter in use is
# the checked-in one without uncommitted edits, and origin's dev branch has the settings REV branched off with (merge base identity = tip identity).
check_own_pass_valid() {
  local top dev ref tip base id there
  [ -z "${AGENT_KIT_PROJECT:-}" ] && top="$(git rev-parse --show-toplevel 2>/dev/null)" \
    && [ "$(project_config)" = "$top/$LIB_ADAPTER_FILE" ] && git -C "$top" diff --quiet HEAD -- "$LIB_ADAPTER_FILE" 2>/dev/null || return 1
  id="$(check_commit_identity "$1")" && check_pass_for "$1" "$id" || return 1
  dev="$(project_key "$LIB_KEY_DEV_BRANCH")"; ref="$LIB_ORIGIN_REFS${dev:-$LIB_DEFAULT_BRANCH}"
  tip="$(git rev-parse --verify --quiet "$ref^{commit}")" && base="$(git merge-base "$tip" "$1" 2>/dev/null)" || return 1
  there="$(check_commit_identity "$tip")" || return 1
  [ "$base" = "$tip" ] || [ "$(check_commit_identity "$base")" = "$there" ]
}

# The pipeline as the check. A project whose agent-kit.json has `check_pipeline` (docs/check-pipeline.md) lets its pipeline
# decide: a recorded pass on this computer proves nothing there, and the full check is not started here.

# check_pipeline_dev_refs: the remote-tracking ref of the development branch. The adapter on origin's default branch names it when
# it has one, else private/agent-kit.json of the main folder when it or the branch it names has `check_pipeline`, so that a branch cannot point the kit at another one by its own
# edit. With neither, every branch of origin whose own adapter names that branch counts, those with `check_pipeline` first and
# alone: a pushed branch can add itself, never take the real one away. More than one line: nobody can tell which it is.
check_pipeline_dev_refs() {
  local json ref common blob branch branches with="" without=""
  for ref in "${LIB_ORIGIN_REFS}HEAD" "$LIB_ORIGIN_REFS$LIB_DEFAULT_BRANCH"; do
    json="$(GIT_NO_LAZY_FETCH=1 git cat-file blob "$ref:$LIB_ADAPTER_FILE" 2>/dev/null)" || continue
    printf '%s%s\n' "$LIB_ORIGIN_REFS" "$(jq -r --arg d "$LIB_DEFAULT_BRANCH" "$LIB_KEY_DEV_BRANCH // \$d" <<<"$json" 2>/dev/null)"
    return 0
  done
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  json="$(dirname "$common")/$LIB_PRIVATE_DIR/$LIB_ADAPTER_FILE"
  if [ -n "$common" ] && [ -f "$json" ]; then
    ref="$LIB_ORIGIN_REFS$(jq -r --arg d "$LIB_DEFAULT_BRANCH" "$LIB_KEY_DEV_BRANCH // \$d" "$json" 2>/dev/null)"
    # A file that only this computer has may switch the setting on, never off.
    for blob in "$(cat "$json")" "$(GIT_NO_LAZY_FETCH=1 git cat-file blob "$ref:$LIB_ADAPTER_FILE" 2>/dev/null)"; do
      if jq -e '.check_pipeline != null' <<<"$blob" >/dev/null 2>&1; then printf '%s\n' "$ref"; return 0; fi
    done
  fi
  # Each different adapter on origin once, with the branches that hold it.
  branches="$(git for-each-ref --format="%(refname):$LIB_ADAPTER_FILE" "$LIB_ORIGIN_REFS" 2>/dev/null | while IFS= read -r ref; do printf '%s %s\n' "$ref" "$ref"; done \
    | GIT_NO_LAZY_FETCH=1 git cat-file --batch-check='%(objectname) %(objecttype) %(rest)' 2>/dev/null | grep ' blob ')" || branches=""
  while IFS= read -r blob; do
    [ -n "$blob" ] || continue
    json="$(git cat-file blob "$blob" 2>/dev/null)"
    branch="$(jq -r "$LIB_KEY_DEV_BRANCH // empty" <<<"$json" 2>/dev/null)"
    [ -n "$branch" ] && grep -Fxq "$blob blob $LIB_ORIGIN_REFS$branch:$LIB_ADAPTER_FILE" <<<"$branches" || continue
    if jq -e '.check_pipeline != null' <<<"$json" >/dev/null 2>&1; then with+="$LIB_ORIGIN_REFS$branch"$'\n'; else without+="$LIB_ORIGIN_REFS$branch"$'\n'; fi
  done < <(cut -d' ' -f1 <<<"$branches" | sort -u)
  if [ -n "$with" ]; then printf '%s' "$with"; return 0; fi
  if [ -n "$without" ]; then printf '%s' "$without"; return 0; fi
  printf '%s%s\n' "$LIB_ORIGIN_REFS" "$(dev_branch)"
}
check_pipeline_dev_ref() { check_pipeline_dev_refs | head -n 1; }

# check_pipeline_adapter: the adapter whose `check_pipeline` counts: the one committed on origin's development branch, as
# last fetched, so a branch, an edit here or $AGENT_KIT_PROJECT cannot drop or change the key. Only when none is committed
# there, private/agent-kit.json of the main folder, which no branch holds; and without that one, the adapter in use when it
# is outside the worktree.
check_pipeline_adapter() {
  local top config ref common
  ref="$(check_pipeline_dev_ref)"
  if GIT_NO_LAZY_FETCH=1 git cat-file -e "$ref:$LIB_ADAPTER_FILE" 2>/dev/null; then git cat-file blob "$ref:$LIB_ADAPTER_FILE"; return; fi
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 1
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  config="$(dirname "$common")/$LIB_PRIVATE_DIR/$LIB_ADAPTER_FILE"
  [ -f "$config" ] || config="$(project_config)"
  [ -n "$config" ] && [ "$config" != "$top/$LIB_ADAPTER_FILE" ] || return 1
  cat "$config"
}

# check_pipeline_on: exit 0 when the project's pipeline is its check. A value that cannot be used counts as on: it never
# passes (check-pipeline says why), and it never lets the full check start here.
check_pipeline_on() {
  local adapter
  adapter="$(check_pipeline_adapter 2>/dev/null)" || return 1
  jq -e '.check_pipeline != null' <<<"$adapter" >/dev/null 2>&1
}

# check_pass_valid REV: exit 0 when the project's full check passed on REV. Where the pipeline is the check, its state is
# read live from the code host (check-pipeline passed) and CHECK_PASS_WHY gets its one line. Else REV needs a valid recorded
# pass of the declared check: under the identity of this folder, else under REV's own (check_own_pass_valid). No declared
# check, or an unreadable one: exit 1.
# shellcheck disable=SC2034  # CHECK_PASS_WHY is read by the gates that source this file
check_pass_valid() {
  local id
  CHECK_PASS_WHY=""
  if check_pipeline_on; then
    CHECK_PASS_WHY="$("$(kit_tool "$LIB_PIPELINE_TOOL")" passed "$1" 2>&1)" || return 1
    return 0
  fi
  if id="$(check_identity)" && check_pass_for "$1" "$id"; then return 0; fi
  check_own_pass_valid "$1"
}

# check_pass_record SHA IDENTITY [ORIGIN]: record a pass of the declared check for SHA, which must be this worktree's HEAD.
# After the check ran the worktree must be clean and the check's identity (the adapter, check_inputs and their content) must
# still be IDENTITY: a check that edited the tree or an input, or a checkout that moved, leaves no pass. The marker is
# written whole or not at all. ORIGIN is the epoch of the pass this one is copied from (a ledger pass for a tree that
# another commit earned): the marker keeps that time and the ledger gets no new row, so a copy never makes a pass younger.
# Without ORIGIN the pass is new: marker and ledger row carry now. Exit 1 and nothing written otherwise.
check_pass_record() {
  local file tmp epoch now stamp
  [ "$(git rev-parse HEAD 2>/dev/null)" = "$1" ] && tree_clean || return 1
  [ -n "$2" ] && [ "$(check_identity)" = "$2" ] || return 1
  now="${AGENT_KIT_LEDGER_NOW:-$(date +%s)}"
  epoch="${3:-$now}"
  case "$epoch" in ''|*[!0-9]*) return 1 ;; esac
  file="$(check_marker_file "$1")" || return 1
  mkdir -p "$(dirname "$file")" || return 1
  tmp="$(mktemp "$file.XXXXXX")" || return 1
  stamp="$(date -u -d "@$epoch" "$LIB_PASS_STAMP" 2>/dev/null || date -u -r "$epoch" "$LIB_PASS_STAMP")"
  printf '%s\n%s%s\n%s%s\n' "$stamp" "$LIB_PASS_IDENTITY_PREFIX" "$2" "$LIB_PASS_EPOCH_PREFIX" "$epoch" >"$tmp" \
    && mv -f "$tmp" "$file" || { rm -f "$tmp"; return 1; }
  [ -z "${3:-}" ] || return 0
  "$(kit_tool "$LIB_PASS_LEDGER_TOOL")" record --tree --identity "$2" >/dev/null 2>&1 || true
}

# check_fail_record SHA IDENTITY: the declared check failed on SHA, this worktree's HEAD. Remove SHA's marker and record a
# failure of the tree for IDENTITY in the ledger, so no earlier pass of that tree and identity counts in either store. The
# ledger row needs a clean worktree at HEAD; a check that left it dirty writes no row, and the marker is gone either way.
check_fail_record() {
  local file
  file="$(check_marker_file "$1")" && rm -f "$file"
  [ -n "$2" ] || return 0
  "$(kit_tool "$LIB_PASS_LEDGER_TOOL")" record --tree --identity "$2" --result "$LIB_LEDGER_FAIL" >/dev/null 2>&1 || true
}

# merges_only REPO FROM TIP REF...: exit 0 when FROM is TIP, or FROM is an ancestor of TIP and every commit on the
# first-parent path from TIP down to FROM (FROM excluded) is a merge whose other parents are all ancestors of one of the
# REFs. That is "FROM plus merges from the base": a later merge of the dev branch is not work after FROM. Exit 1
# otherwise, with the reason in $merges_why.
# shellcheck disable=SC2034  # merges_why is read by the scripts that source this file
merges_only() {
  local repo="$1" from="$2" tip="$3" c p ok r parents
  shift "$LIB_MERGES_ONLY_ARGS"
  merges_why=""
  [ "$from" != "$tip" ] || return 0
  git -C "$repo" merge-base --is-ancestor "$from" "$tip" 2>/dev/null || { merges_why="${from:0:$LIB_SHORT_SHA} is not an ancestor of ${tip:0:$LIB_SHORT_SHA}"; return 1; }
  c="$tip"
  while [ "$c" != "$from" ]; do
    read -ra parents < <(git -C "$repo" rev-list --parents -n 1 "$c")   # the commit, then its parents
    [ "${#parents[@]}" -ge "$LIB_MERGE_MIN_WORDS" ] || { merges_why="${c:0:$LIB_SHORT_SHA} is not a merge, so it is work after ${from:0:$LIB_SHORT_SHA}"; return 1; }
    for p in "${parents[@]:LIB_FIRST_MERGED_PARENT}"; do
      ok=0
      for r in "$@"; do
        [ -n "$r" ] || continue
        git -C "$repo" merge-base --is-ancestor "$p" "$r" 2>/dev/null && { ok=1; break; }
      done
      [ "$ok" -eq 1 ] || { merges_why="merge ${c:0:$LIB_SHORT_SHA} brings in ${p:0:$LIB_SHORT_SHA}, which is not in $*"; return 1; }
    done
    c="${parents[1]}"
  done
  return 0
}

# glob_to_regex GLOB: the glob as an anchored extended regular expression, as templates/project/check-tests.sh reads
# `test_paths`: `**` any depth, `*` within one path segment, `?` one character.
glob_to_regex() {
  local g="$1" out="" c i=0 n=${#1}
  while [ "$i" -lt "$n" ]; do
    c="${g:$i:1}"
    case "$c" in
      '*')
        if [ "${g:$((i + 1)):1}" = '*' ]; then
          if [ "${g:$((i + LIB_GLOBSTAR_LEN)):1}" = '/' ]; then out="$out(.*/)?"; i=$((i + LIB_GLOBSTAR_SLASH_LEN)); else out="$out.*"; i=$((i + LIB_GLOBSTAR_LEN)); fi
          continue
        fi
        out="${out}[^/]*" ;;
      '?') out="${out}[^/]" ;;
      '.' | '[' | ']' | '(' | ')' | '{' | '}' | '+' | '^' | '$' | '|' | '\') out="$out\\$c" ;;
      *) out="$out$c" ;;
    esac
    i=$((i + 1))
  done
  printf '^%s$' "$out"
}

# --- handoff folders (delivery flow) -------------------------------------------------------------------------------------
# handoff_dir TOOL N: print the one folder <private_dir>/features/N-*/ of the main worktree (the folder holding the git
# common dir; private_dir from the adapter, default private). N is matched literally and must be followed by a dash, so
# 12 never finds 123-x. Return 1 and print nothing when no folder matches. Return 2 with a line on stderr, named after
# TOOL, when jq is missing, the cwd is not in a git worktree, or several folders match.
handoff_dir() {
  local tool="$1" n="$2" common pd d name matches=()
  command -v jq >/dev/null 2>&1 || { echo "$tool: jq is required (the adapter is JSON)" >&2; return "$LIB_RC_ERROR"; }
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || { echo "$tool: not in a git worktree" >&2; return "$LIB_RC_ERROR"; }
  pd="$(project_key "$LIB_KEY_PRIVATE_DIR")"
  for d in "$(dirname "$common")/${pd:-$LIB_PRIVATE_DIR}/$LIB_FEATURES_DIR"/*/; do
    [ -d "$d" ] || continue
    name="${d%/}"; name="${name##*/}"
    [[ $name == "$n"-* ]] && matches+=("${d%/}")
  done
  case "${#matches[@]}" in
    0) return 1 ;;
    1) printf '%s\n' "${matches[0]}" ;;
    *) echo "$tool: more than one folder matches $n-*: ${matches[*]##*/}" >&2; return "$LIB_RC_ERROR" ;;
  esac
}

# handoff_file DIR NAME: prints DIR/NAME and returns 0 when that handoff file exists, else returns 1.
handoff_file() {
  printf '%s\n' "$1/$2"
  [ -f "$1/$2" ]
}

# final_door FILE: the last final door line of an item.md as `<line number>:<line>`; returns 1 when there is none.
final_door() { tr -d '\r' 2>/dev/null <"$1" | sed 's/[[:space:]]*$//' | grep -nE "$LIB_FINAL_DOOR_RE" | tail -n 1 | grep .; }
# door_reason LINE: what a one-way door line says a revert does not restore; empty when it gives no reason.
door_reason() {
  local r="${1#"$LIB_DOOR_ONE_WAY"}"
  r="${r% (*}"; r="${r# (}"
  printf '%s\n' "${r%)}"
}

# --- outcome log (revert rate) -------------------------------------------------------------------------------------------
# outcome_log: the path of the outcome log ($AGENT_KIT_OUTCOME_LOG, else the state folder stage-log uses).
outcome_log() { echo "${AGENT_KIT_OUTCOME_LOG:-$HOME/$LIB_OUTCOME_LOG_SUBDIR}"; }

# main_worktree [DIR]: the absolute path of the main worktree of the repository DIR (default: the current one) is in.
main_worktree() {
  local common
  common="$(git -C "${1:-.}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  dirname "$common"
}

# plain_name TEXT: only letters, digits, `.`, `_` and `-`, or nothing. In a UTF-8 locale the bash 3.2 of macOS counts an
# accented letter as A-Z, so the letters are read as C has them.
plain_name() { local LC_ALL=C; case "$1" in *[!A-Za-z0-9._-]*) return 1 ;; esac; }
# valid_item_id ID: letters, digits, `.`, `_` and `-`, not starting with a dot.
valid_item_id() { case "$1" in '' | .*) return 1 ;; esac; plain_name "$1"; }

# outcome_record PROJECT ITEM EVENT DATE COMMIT VIA [EXTRA-JSON]: appends one JSON line to the outcome log, in one write.
outcome_record() {
  local log line extra='{}'
  [ $# -lt "$LIB_OUTCOME_EXTRA_ARG" ] || extra="$7"
  log="$(outcome_log)"
  line="$(jq -nc --arg p "$1" --arg i "$2" --arg e "$3" --arg d "$4" --arg c "$5" --arg v "$6" --argjson x "$extra" \
    '{project: $p, item: $i, event: $e, date: $d, commit: $c, via: $v} + $x')" || return 1
  mkdir -p "$(dirname "$log")" || return 1
  printf '%s\n' "$line" >>"$log"
}

# outcome_has PROJECT ITEM EVENT COMMIT: 0 when the log already holds that event for that item and commit.
outcome_has() {
  local log
  log="$(outcome_log)"
  [ -f "$log" ] || return 1
  jq -e -n --arg p "$1" --arg i "$2" --arg e "$3" --arg c "$4" \
    'any(inputs; .project == $p and .item == $i and .event == $e and .commit == $c)' "$log" >/dev/null 2>&1
}

# Each T3 Code Antigravity folder, one path per line; nothing when T3 Code has made none. T3CODE_HOME wins over ~/.t3 when set and not empty.
t3_antigravity_folders() {
  local base="${T3CODE_HOME:-$HOME/$LIB_T3_HOME}" state d
  for state in $LIB_T3_STATES; do
    for d in "$base/$state/$LIB_T3_PROVIDER_PATH"/*/; do
      d="${d%/}"
      [ -d "$d" ] && [[ "${d##*/}" =~ $LIB_T3_FOLDER_RE ]] && echo "$d"
    done
  done
  return 0
}

# A settings name is a file under the profile, or an absolute path (a T3 Code file).
settings_path() {   # settings_path PROFILE NAME
  case "$2" in /*) echo "$2" ;; *) echo "$1/$2" ;; esac
}

# Is command-guard registered for Grok in this hooks file, with this run.sh, the whole limit and a deny when it fails?
grok_guard_registered_in() {   # grok_guard_registered_in HOOKS-JSON RUN-SH
  local script="$2"
  if is_windows; then script="$(ps_quoted "$(win_path "$2")")"; script="${script#?}"; script="${script%?}"; fi
  jq -e -s --arg run "$script' $LIB_TARGET_GROK" --argjson limit "$LIB_GUARD_LIMIT_S" '
    length == 1 and any(.[0].hooks.PreToolUse[]?; has("matcher") == false and any(.hooks[]?;
      (.command // "" | contains($run)) and (.timeout // 0) >= $limit and .failClosed == true))
  ' "$1" >/dev/null 2>&1
}

# What Codex makes of command-guard in the home DIR: prints missing, untrusted, changed, off or trusted. Codex runs a hook
# only when config.toml holds, under the hooks file's path and the hook's place in it, the hash of the hook as it is now
# (codex-rs/hooks: discovery.rs): sha256 of the hook as compact JSON with its keys sorted.
codex_guard_state() {   # codex_guard_state DIR
  local dir="$1" found group handler hash trusted base key toml
  toml="$(dirname "${BASH_SOURCE[0]}")/$LIB_TOML_TOOL"
  found="$(jq -r --arg e "$LIB_CODEX_GUARD_EVENT" --arg run "/$LIB_GUARD_RUN' $LIB_TARGET_CODEX" --argjson limit "$LIB_GUARD_LIMIT_S" '
    [(.hooks[$e] // []) | to_entries[] | .key as $g | (.value.hooks // []) | to_entries[]
      | select((.value.command // "" | endswith($run)) and (.value.timeout // 0) >= $limit and .value.onFailure == "block")
      | "\($g) \(.key)"] | first // empty' "$dir/$LIB_CODEX_HOOKS_JSON" 2>/dev/null)"
  [ -n "$found" ] || { echo missing; return 0; }
  read -r group handler <<<"$found"
  hash="$LIB_HOOK_SHA_PREFIX$(jq -jcS --arg e "$LIB_CODEX_GUARD_EVENT" --arg name "$LIB_CODEX_GUARD_EVENT_KEY" \
    --argjson g "$group" --argjson h "$handler" --argjson limit "$LIB_CODEX_HOOK_DEFAULT_S" '
    .hooks[$e][$g] as $group | $group.hooks[$h] as $hook
    | {event_name: $name, hooks: [{type: $hook.type, command: $hook.command, timeout: ($hook.timeout // $limit), async: ($hook.async // false)}
        + ($hook | {onFailure, statusMessage} | with_entries(select(.value != null)))]}
      + ($group | {matcher} | with_entries(select(.value != null)))' "$dir/$LIB_CODEX_HOOKS_JSON" | shasum -a "$LIB_SHA_BITS" | cut -d' ' -f1)"
  # Codex names the file by the path of its home: as given, or with its links resolved when CODEX_HOME is set.
  local bases=("$dir" "$(cd "$dir" && pwd -P)") name="/$LIB_CODEX_HOOKS_JSON"
  # On Windows that is the Windows form of the path, with backslashes.
  if is_windows; then bases+=("$(cygpath -w "$dir")" "$(win_path "$dir")"); fi
  for base in "${bases[@]}"; do
    case "$base" in *\\*) name="\\$LIB_CODEX_HOOKS_JSON" ;; *) name="/$LIB_CODEX_HOOKS_JSON" ;; esac
    key="$base$name:$LIB_CODEX_GUARD_EVENT_KEY:$group:$handler"
    [ "$(perl "$toml" get "$dir/$LIB_CODEX_CONFIG" hooks state "$key" enabled 2>/dev/null)" != false ] || { echo off; return 0; }
    trusted="$(perl "$toml" get "$dir/$LIB_CODEX_CONFIG" hooks state "$key" trusted_hash 2>/dev/null)" || continue
    if [ "$trusted" = "$hash" ]; then echo trusted; else echo changed; fi
    return 0
  done
  echo untrusted
}

# Prints the key of CODEX_HOME's config.toml that turns every Codex hook off; nothing when hooks run. Codex applies the
# keys of [features] in name order, so features.hooks decides when it is there, else codex_hooks, its older name.
codex_hooks_off_key() {   # codex_hooks_off_key DIR
  local key value toml
  toml="$(dirname "${BASH_SOURCE[0]}")/$LIB_TOML_TOOL"
  for key in $LIB_CODEX_HOOKS_FEATURES; do
    value="$(perl "$toml" get "$1/$LIB_CODEX_CONFIG" "$LIB_CODEX_FEATURES_TABLE" "$key" 2>/dev/null)" || continue
    [ "$value" != false ] || echo "$LIB_CODEX_FEATURES_TABLE.$key"
    return 0
  done
}

# Codex's hooks.json keeps trust by the place of each group, so the kit's merge never moves another group: a new hook goes
# where the old one was, or to the end, and a removed one leaves an empty group while groups follow it. Same input and output
# as MERGE_JQ, for the fragments' hooks only.
# shellcheck disable=SC2016,SC2034  # jq variables, not shell ones; read by install
CODEX_HOOKS_JQ='
def list_at($p): (try getpath($p) catch null) | if type == "array" then . else [] end;
def show: (.path | join(".")) + " += " + (.item | tojson | if length > 90 then .[:87] + "..." else . end);
{hooks: []} as $empty
| ($frags | map(walk(if type == "string" then gsub("@KIT@"; $kit) else . end)
    | (.hooks // {}) | to_entries[] | .key as $event | .value[] | {path: ["hooks", $event], item: .}) | unique) as $want
| {s: ., owned: [], added: [], removed: [], left: [], conflicts: []}
# 1. the groups the kit added before and no longer wants: replaced in place by a new one, else left empty
| reduce ($had[] | . as $e | select($want | index([$e]) == null)) as $e (.;
    (.s | list_at($e.path)) as $list
    | ($list | index([$e.item])) as $i
    | if $i == null then .left += [$e | show]
      else .s |= setpath($e.path + [$i]; $empty) | .removed += [$e | show] end)
# 2. the groups it wants
| reduce $want[] as $e (.;
    (.s | (try getpath($e.path) catch null) // []) as $list
    | if (.s.hooks | type | IN("object", "null") | not) then .conflicts += ["hooks is not an object; write it as {...} or remove it"]
      elif ($list | type) != "array" then .conflicts += [($e.path | join(".")) + " is not a list"]
      elif $list | index([$e.item]) != null then (if $had | index([$e]) != null then .owned += [$e] else . end)
      else ($list | index([$empty])) as $i
        | .s |= setpath($e.path; if $i == null then $list + [$e.item] else ($list | .[$i] = $e.item) end)
        | .owned += [$e] | .added += [$e | show] end)
# 3. no empty group at the end of a list, no list the merge emptied, no empty "hooks"
| if .s != $orig and (.s.hooks | type) == "object" then
    .s.hooks |= with_entries(if (.value | type) == "array" then .value |= until(length == 0 or .[-1] != $empty; .[:-1]) else . end
      | select(.value != [] or $orig.hooks[.key] == []))
    | if .s.hooks == {} then del(.s.hooks) else . end
  else . end
| .conflicts |= unique
| .changed = (.s != $orig)
'

# --- hooks taken out of a hooks file ------------------------------------------------------------------------------
# drop_hooks_at PATH GONE HOLD: in the event list at PATH, the hooks whose command the filter GONE is true for go; every
# other hook and matcher stays. A group that loses its last hook goes, or with HOLD stays empty while groups follow it
# (Codex keeps trust by place). A list left with nothing goes, and so does the object that held only it.
# shellcheck disable=SC2016,SC2034  # jq variables, not shell ones; read by install and update
LIB_DROP_HOOKS_JQ='
# An exec-form hook (Claude Code on Windows) names its script in args.
def command_text: ([.command?] + (.args? | if type == "array" then . else [] end) | map(strings) | join(" "));
# In an event list: does a group hold a hook that must go beside one that stays?
def shared_group(gone): any(.[]?; type == "object" and (.hooks | type) == "array"
  and any(.hooks[]; command_text | gone) and any(.hooks[]; command_text | gone | not));
def drop_hooks(gone; $hold):
  [ .[]
    | if type == "object" and (.hooks | type) == "array" then
        (.hooks | map(select((type == "object" and (command_text | gone)) | not))) as $left
        | if ($left | length) == (.hooks | length) then . elif $left != [] then .hooks = $left elif $hold then {hooks: []} else empty end
      elif type == "object" and (command_text | gone) then empty
      else . end ];
def drop_hooks_at($path; gone; $hold):
  getpath($path) as $was
  | if ($was | type) != "array" then . else
      ($was | drop_hooks(gone; $hold)) as $now
      | if $now == $was then . else
          ($now | until(length == 0 or .[-1] != {hooks: []}; .[:-1])) as $kept
          | if $kept != [] then setpath($path; $kept)
            else delpaths([$path]) | if getpath($path[:-1]) == {} then delpaths([$path[:-1]]) else . end end
        end
    end;
'

# --- hook commands on Windows ---------------------------------------------------------------------------------------
# No shell runs a hook there by itself, so each `bash <script> [args]` command of a fragment names bash.exe and
# windows/run by full path. Claude Code gets the exec form; Codex and Grok run the text in PowerShell. A command of any
# other shape stays. @KIT@ and @PROFILE@ at the start of a script become the given Windows paths.
# shellcheck disable=SC2016,SC2034  # jq variables; read by install
LIB_WIN_HOOKS_JQ='
def ps_quote: "\u0027" + gsub("\u0027"; "\u0027\u0027") + "\u0027";
def bash_parts: capture("^bash (?:\u0027(?<q>[^\u0027]*)\u0027|(?<u>[^ \u0027\";&|<>$`()]+))(?<args>(?: [A-Za-z0-9._-]+)*)$");
def win_hooks($exec_form; $bash; $run; $kit; $profile):
  walk(if type == "object" and .type == "command" and (.command | type) == "string" then
    ((.command | [bash_parts] | first) // null) as $p
    | if $p == null then .
      else (($p.q // $p.u) | sub("^@KIT@"; $kit) | sub("^@PROFILE@"; $profile)) as $script
        | ($p.args | split(" ") | map(select(. != ""))) as $args
        | if $exec_form then .command = $bash | .args = [$run, $script] + $args
          else .command = "& " + ([$bash, $run, $script] | map(ps_quote) | join(" ")) + ($args | map(" " + .) | join("")) end
      end
    else . end);
'

# --- messages of a script that changes a profile ----------------------------------------------------------------------
# Shows one message, and never fails: under `set -e` a message that cannot be written would leave a half-done profile.
# bash 3.2 gives up a write when a signal arrives during it, so the write is tried once more. Each try is a subshell: the
# text of a failed write would otherwise stay in bash's buffer and turn up in a later $(...).
lib_say() { (printf '%s\n' "$*") 2>/dev/null || (printf '%s\n' "$*") 2>/dev/null || true; }

# --- replacing a file in one step ---------------------------------------------------------------------------------
# The temp file a replace_file has open, for the caller's exit trap: an interrupt leaves it otherwise.
LIB_REPLACE_TMP=""
# The file a path leads to, through every link.
link_target() {   # link_target PATH
  local path="$1" to hops=0
  while [ -L "$path" ]; do
    hops=$((hops + 1)); [ "$hops" -le "$LIB_LINK_HOPS_MAX" ] || return 1
    to="$(readlink "$path")"
    case "$to" in /*) path="$to" ;; *) path="$(dirname "$path")/$to" ;; esac
  done
  echo "$path"
}
# Gives DEST the text of SRC: a temp file beside the file DEST leads to (a link stays a link), then a rename, so a full
# disk or a kill never leaves it cut. The temp file starts owner-only (mktemp), takes the old file's mode, and is never
# more open than that; a new file stays owner-only. A failure leaves DEST as it was and no temp file.
replace_file() {   # replace_file SRC DEST
  local to
  to="$(link_target "$2")" || return 1
  LIB_REPLACE_TMP="$(mktemp "$to$LIB_REPLACE_SUFFIX")" || { LIB_REPLACE_TMP=""; return 1; }
  if { [ ! -f "$to" ] || { cp -p "$to" "$LIB_REPLACE_TMP" && chmod u+w "$LIB_REPLACE_TMP"; }; } &&
    cat "$1" >"$LIB_REPLACE_TMP" &&
    { [ ! -f "$to" ] || [ -w "$to" ] || chmod u-w "$LIB_REPLACE_TMP"; } &&
    mv -f "$LIB_REPLACE_TMP" "$to"; then
    LIB_REPLACE_TMP=""; return 0
  fi
  rm -f "$LIB_REPLACE_TMP"; LIB_REPLACE_TMP=""; return 1
}

# Is the guard registered in this hooks file with this run.sh, and enabled?
guard_registered_in() {   # guard_registered_in HOOKS-JSON RUN-SH
  jq -e -s --arg n "$LIB_ANTIGRAVITY_GUARD" --arg run "$2" '
    length == 1 and (.[0][$n] | .enabled != false and any(.PreToolUse[]?; .matcher == "*" and any(.hooks[]?; .command | contains($run))))
  ' "$1" >/dev/null 2>&1
}

# --- settings merge ------------------------------------------------------------------------------------------------
# Adds and removes the kit's entries in a JSON settings object (see install's "Settings merge"). Run as
# jq --argjson frags [..] --argjson had [..] --arg kit DIR --argjson orig {..} --argjson soft [KEY..] "$SUGGESTED_JQ$MERGE_JQ" <<<CURRENT
# shellcheck disable=SC2016,SC2034  # jq variables, not shell ones; read by the scripts that source this file
# The single values the kit only suggests, and why: a value of the person at one of these keys stays, whatever it is.
SUGGESTED_JQ='def suggested: {cleanupPeriodDays: "Claude Code deletes transcripts after that many days, and stage-log and retro read them"};
'
# shellcheck disable=SC2016,SC2034  # the same
MERGE_JQ='
# The first part of a path that holds something other than an object, so nothing can be set below it; null when none does.
def blocked($p): . as $s
  | [range(1; $p | length) as $i | $p[:$i] | select(. as $q | $s | (try getpath($q) catch null) | type | IN("object", "null") | not)][0];
# A key the person set to null is a value of theirs, not a missing one.
def set_to_null($p): (try getpath($p[:-1]) catch null) as $o | ($o | type) == "object" and ($o | has($p[-1])) and $o[$p[-1]] == null;
def entries(p):
  if type == "object" then to_entries[] | .key as $k | .value | entries(p + [$k])
  elif type == "array" then .[] | {path: p, item: .}
  else {path: p, value: .} end;
def show: (.path | join(".")) + (if has("item") then " += " else " = " end)
  + ((if has("item") then .item else .value end) | tojson | if length > 90 then .[:87] + "..." else . end);
def prune(p): reduce range(p | length; 0; -1) as $i (.;
  if getpath(p[:$i]) == {} then delpaths([p[:$i]]) else . end);
def drop(e):
  if (e | has("item")) then
    (try getpath(e.path) catch null) as $cur
    | if ($cur | type) == "array" and any($cur[]; . == e.item) then
        setpath(e.path; [$cur[] | select(. != e.item)])
        | if getpath(e.path) == [] then delpaths([e.path]) else . end | prune(e.path)
      else . end
  elif (try getpath(e.path) catch null) == e.value then delpaths([e.path]) | prune(e.path)
  else . end;

($frags | map(walk(if type == "string" then gsub("@KIT@"; $kit) else . end) | entries([])) | unique) as $want
| {s: ., owned: [], added: [], removed: [], left: [], kept: [], conflicts: []}
# 1. take out what the kit added before and no longer wants
| reduce ($had[] | . as $e | select(($want | index([$e])) == null)) as $e (.;
    (.s | drop($e)) as $after
    | if $after != .s then .s = $after | .removed += [$e | show]
      else .left += [$e | show] end)
# 2. add what it wants
| reduce $want[] as $e (.;
    (.s | blocked($e.path)) as $bad
    | (if $bad then null else .s | getpath($e.path) end) as $cur
    | ($had | index([$e]) != null) as $mine
    | if $bad then .conflicts += [($bad | join(".")) + " is not an object; write it as {...} or remove it"]
      elif ($e | has("item")) then
        if $cur == null then .s |= setpath($e.path; [$e.item]) | .owned += [$e] | .added += [$e | show]
        elif ($cur | type) != "array" then .conflicts += [($e.path | join(".")) + " is not a list; write it as [...] or remove it"]
        elif any($cur[]; . == $e.item) then (if $mine then .owned += [$e] else . end)
        else .s |= setpath($e.path; $cur + [$e.item]) | .owned += [$e] | .added += [$e | show] end
      else
        (.s | if ($e.path | length) == 1 and has($e.path[0]) and ($e.path[0] | IN($soft[])) then suggested[$e.path[0]] else null end) as $why
        | if $why and $cur != $e.value then
            .kept += [($e.path | join(".")) + ": kept " + ($cur | tojson) + "; the kit suggests " + ($e.value | tojson) + ", because " + $why]
          elif $cur == null and (.s | set_to_null($e.path) | not) then .s |= setpath($e.path; $e.value) | .owned += [$e] | .added += [$e | show]
          elif $cur == $e.value then (if $mine then .owned += [$e] else . end)
          else .conflicts += [($e.path | join(".")) + " is already set to " + ($cur | tojson) + "; the kit wants " + ($e.value | tojson) + ". Change or remove yours"] end
      end)
| .conflicts |= unique
| .changed = (.s != $orig)
'

# A skill goes to a tool when its frontmatter has "tools: [.., TOOL, ..]" (docs/metadata.md).
skill_for_tool() {   # skill_for_tool SKILL.md TOOL
  [ -f "$1" ] && grep -Eq "^[[:space:]]+tools:[[:space:]]*\\[([^]]*[, ])?$2([, ][^]]*)?\\]" < <(frontmatter "$1")
}
skill_for_codex() { skill_for_tool "$1" "$LIB_TARGET_CODEX"; }   # skill_for_codex SKILL.md

skill_for_antigravity() { skill_for_tool "$1" "$LIB_TARGET_ANTIGRAVITY"; }   # skill_for_antigravity SKILL.md
skill_for_grok() { skill_for_tool "$1" "$LIB_TARGET_GROK"; }   # skill_for_grok SKILL.md

# Codex reads the invocation policy from the skill's own agents/openai.yaml.
codex_skill_policy_ok() {   # codex_skill_policy_ok SKILL.md
  [ "$(fm_value "$1" disable-model-invocation)" = true ] || return 0
  awk '
    /^policy:[[:space:]]*($|#)/ { policy = 1; next }
    /^[^[:space:]#]/ { policy = 0 }
    policy && /^[[:space:]]+allow_implicit_invocation:/ {
      count++
      if ($0 ~ /^[[:space:]]+allow_implicit_invocation:[[:space:]]*false([[:space:]]+#.*|[[:space:]]*)$/) valid++
    }
    END { exit !(count == 1 && valid == 1) }
  ' "${1%/*}/agents/openai.yaml" 2>/dev/null
}

# --- One full check at a time -------------------------------------------------------------------------------------
# The lock is flock(LOCK_EX) on one file, $AGENT_KIT_CHECK_LOCK_DIR/lock (the folder defaults to
# ~/.local/state/agent-kit/check.lock), taken by the system Perl through check-lock.pl (macOS has no flock command).
# The kernel drops the lock when the last process holding the open file ends, so nothing goes stale: there is no
# takeover, no grace period and no cleanup. The runner starts the check as a child that inherits the open file, so the
# lock outlives a killed runner for as long as the check runs. The file holds the holder's PID and time for the timeout
# message only. See check-lock.pl for the runner's contract.
#   AGENT_KIT_CHECK_LOCK=off              skip the lock
#   AGENT_KIT_CHECK_LOCK_TIMEOUT=SECONDS  default 7200; past it the waiter gives up
#   AGENT_KIT_CHECK_LOCK_RUN_LIMIT=SECONDS  default 2700 (45 minutes), 0 for none; a command that runs longer, counted from
#                                         the moment it has the lock, is stopped with all it started (not with the lock off)
#   AGENT_KIT_CHECK_LOCK_STOP_GRACE=SECONDS  default 30; the time between its TERM and its KILL
#   AGENT_KIT_CHECK_LOCK_POLL=SECONDS     poll interval, default 2
#   AGENT_KIT_CHECK_LOCK_PERL=PATH        the Perl to use; default /usr/bin/perl, else `perl` from PATH
# check_lock_run COMMAND runs `sh -c COMMAND` in the current folder under the lock and returns its exit status, with
# LIB_LOCK_WAITED set to the whole seconds waited (0 when it did not wait; on a timeout, the seconds waited) and
# LIB_LOCK_FAILED 0. When the check did not run (timeout, no Perl, lock file not openable) it returns 2, sets
# LIB_LOCK_FAILED to 1 and LIB_LOCK_REASON to lock-timeout or lock-error, and prints the reason on stderr; it never runs
# the check unlocked. The same with LIB_LOCK_REASON run-limit when the check ran past its limit and was stopped: it has no
# result, so it is neither a pass nor a red run. It kills nothing else.
# It also samples the machine right before and right after the command (after the wait, with or without the lock) into
# LIB_SAMPLE_START and LIB_SAMPLE_END, which load_fields reads; both stay empty when the command did not run.
LIB_LOCK_WAITED=0
LIB_LOCK_FAILED=0
LIB_LOCK_REASON=
LIB_SAMPLE_START=
LIB_SAMPLE_END=
# load_sample_start SAMPLER, load_sample_end SAMPLER: one `<epoch> <load> <cpus>` line taken before or after a run,
# SAMPLER being the path of machine-load.
load_sample_start() { sh -c "$LIB_SAMPLE_START_SH" sh "$1"; }
load_sample_end() { sh -c "$LIB_SAMPLE_END_SH" sh "$1"; }
# load_fields: the run time and load keys of a check log row as one JSON object, from the two samples of check_lock_run.
# ran_s comes from whole-second clock readings, so it can be one second off; it is null when the clock moved back. cpus is
# the end sample's, else the start one's; anything not a number is null.
load_fields() {
  local began load_start cpus_start ended load_end cpus ran=""
  read -r began load_start cpus_start <<<"$LIB_SAMPLE_START"
  read -r ended load_end cpus <<<"$LIB_SAMPLE_END"
  if [[ $began =~ $LIB_EPOCH_RE && $ended =~ $LIB_EPOCH_RE ]] && [ "$ended" -ge "$began" ]; then ran=$((ended - began)); fi
  case "$cpus" in ''|"$LIB_LOAD_UNKNOWN") cpus="$cpus_start" ;; esac
  jq -nc --arg ran "$ran" --arg load_start "$load_start" --arg load_end "$load_end" --arg cpus "$cpus" \
    'def num: (tonumber? // null); {ran_s: ($ran | num), load_start: ($load_start | num), load_end: ($load_end | num), cpus: ($cpus | num)}'
}
lock_dir() { echo "${AGENT_KIT_CHECK_LOCK_DIR:-$HOME/$LIB_LOCK_DEFAULT_SUBDIR}"; }
lock_perl() {
  if [ -n "${AGENT_KIT_CHECK_LOCK_PERL:-}" ]; then echo "$AGENT_KIT_CHECK_LOCK_PERL"
  elif [ -x "$LIB_LOCK_SYSTEM_PERL" ]; then echo "$LIB_LOCK_SYSTEM_PERL"
  else command -v perl 2>/dev/null; fi
}
# shellcheck disable=SC2034  # LIB_LOCK_WAITED, _FAILED and _REASON are read by check-commit and test-first
check_lock_run() {
  # a LIB_ name: a local named like a variable the caller exported would replace its value for the command
  local perl statusfile word n rc timeout poll stopped="" LIB_SAMPLER_PATH LIB_QUEUE_FILE
  LIB_LOCK_WAITED=0; LIB_LOCK_FAILED=0; LIB_LOCK_REASON=; LIB_SAMPLE_START=; LIB_SAMPLE_END=
  LIB_SAMPLER_PATH="$(kit_tool "$LIB_LOAD_SAMPLER")"
  if [ "${AGENT_KIT_CHECK_LOCK:-}" = "$LIB_LOCK_OFF" ]; then
    LIB_SAMPLE_START="$(load_sample_start "$LIB_SAMPLER_PATH")"
    sh -c "$1"; rc=$?
    LIB_SAMPLE_END="$(load_sample_end "$LIB_SAMPLER_PATH")"
    return "$rc"
  fi
  timeout="${AGENT_KIT_CHECK_LOCK_TIMEOUT:-$LIB_LOCK_DEFAULT_TIMEOUT}"; poll="${AGENT_KIT_CHECK_LOCK_POLL:-$LIB_LOCK_DEFAULT_POLL}"
  LIB_LOCK_FAILED=1; LIB_LOCK_REASON="$LIB_LOCK_REASON_ERROR"
  perl="$(lock_perl)"
  if [ -z "$perl" ] || [ ! -x "$perl" ]; then
    echo "check lock: Perl not found (${perl:-no perl on PATH}); the check was not run. Install Perl, or set AGENT_KIT_CHECK_LOCK=off to run it without the lock." >&2
    return "$LIB_RC_ERROR"
  fi
  statusfile="$(mktemp)" || { echo "check lock: cannot make a temp file; the check was not run. Set AGENT_KIT_CHECK_LOCK=off to run it without the lock." >&2; return "$LIB_RC_ERROR"; }
  # the runner notes a wait in the git dir of the folder, which slices/slice-run reads as activity
  LIB_QUEUE_FILE="$(git rev-parse --absolute-git-dir 2>/dev/null)" && LIB_QUEUE_FILE="$LIB_QUEUE_FILE/$LIB_QUEUE_NAME" || LIB_QUEUE_FILE=""
  AGENT_KIT_CHECK_QUEUE_FILE="$LIB_QUEUE_FILE" "$perl" "$(kit_tool "$LIB_LOCK_RUNNER")" "$(lock_dir)/$LIB_LOCK_FILE" "$timeout" "$poll" "$statusfile" -- sh -c "$LIB_SAMPLE_THEN_RUN" sh "$LIB_SAMPLER_PATH" "$statusfile" "$1"
  rc=$?
  # the runner writes the first line, the command's wrapper the second
  { read -r word n; read -r LIB_SAMPLE_START; } <"$statusfile"
  [ "$rc" -ne "$LIB_LOCK_RC_STOPPED" ] || stopped="$(sed -n "/^$LIB_LOCK_STATUS_STOPPED /p" "$statusfile")"
  rm -f "$statusfile"
  case "$word" in
    "$LIB_LOCK_STATUS_RAN")
      LIB_SAMPLE_END="$(load_sample_end "$LIB_SAMPLER_PATH")"
      if [ -n "$stopped" ]; then LIB_LOCK_REASON="$LIB_LOCK_REASON_RUN_LIMIT"; LIB_LOCK_WAITED="$n"; return "$LIB_RC_ERROR"; fi
      LIB_LOCK_FAILED=0; LIB_LOCK_REASON=; LIB_LOCK_WAITED="$n"; return "$rc" ;;
    "$LIB_LOCK_STATUS_TIMEOUT") [ "$rc" -eq "$LIB_LOCK_RC_TIMEOUT" ] && LIB_LOCK_REASON="$LIB_LOCK_REASON_TIMEOUT"; LIB_LOCK_WAITED="$n" ;;
  esac
  [ "$LIB_LOCK_REASON" = "$LIB_LOCK_REASON_TIMEOUT" ] || echo "check lock: could not take the lock; the check was not run. Set AGENT_KIT_CHECK_LOCK=off to run it without the lock." >&2
  return "$LIB_RC_ERROR"
}

# --- change requests and items (auto-land) ---------------------------------------------------------------------------------
# item_from_name NAME: prints the item id a branch name `<type>/<id>-<slug>` or a handoff folder name `<id>-<slug>` starts
# with: digits (`7-x`), or a tracker key (`ABC-12-x`), the way kit/bin/landing/sweep reads it. Returns 1 and prints nothing otherwise.
item_from_name() {
  local rest="${1#*/}"
  if [[ $rest =~ $LIB_ITEM_NUMBER_RE ]]; then printf '%s\n' "${BASH_REMATCH[1]}"
  elif [[ $rest =~ $LIB_ITEM_KEY_RE ]]; then printf '%s\n' "${BASH_REMATCH[1]}"
  else return 1; fi
}

# text_line KEY TEXT: the first value that is not empty of a line `KEY: value`, without the spaces around it, or nothing.
text_line() {
  K="$1: " awk 'index($0, ENVIRON["K"]) == 1 { v = substr($0, length(ENVIRON["K"]) + 1); gsub(/^[ \t]+|[ \t\r]+$/, "", v); if (v != "") { print v; exit } }' <<<"$2"
}

# docs_request DESCRIPTION: prints `feature` when the change request publishes shared feature docs, `cleanup` when it removes
# them, and nothing for any other. Prose may start with `Feature:` too, so a publication also names its spec, and a cleanup
# names a request and a commit. The one test for open-request, auto-land and feature-docs.
docs_request() {
  local mode
  mode="$(feature_docs_mode)"
  [ -n "$mode" ] || return 0
  if [ "$mode" = "$LIB_FEATURE_DOCS_SHARED" ] && [ -n "$(text_line "$LIB_LINE_FEATURE" "$1")" ] && [[ "$(text_line "$LIB_LINE_SPEC" "$1")" == "$LIB_DOCS_ROOT/"* ]]; then
    printf '%s\n' "$LIB_DOCS_FEATURE"
  elif [[ "$(text_line "$LIB_LINE_CLEANUP" "$1")" =~ $LIB_CLEANUP_RE ]]; then
    printf '%s\n' "$LIB_DOCS_CLEANUP"
  fi
}

# request_flow_sign BRANCH: exit 0 when BRANCH shows a sign of the delivery flow, in the repository the cwd is in; either
# sign is enough: (1) <git common dir>/agent-kit/requests/<branch>.json has `.origin` `workflow`, or is not valid JSON; (2) some
# <private_dir>/features/*/playtest-handoff.md of the main worktree has the line `Integration branch: <branch>`. Sets
# LIB_FLOW_SIGN to one line naming the first sign found, and LIB_FLOW_HANDOFF to the handoff file of sign (2) (else empty).
# Exit 1 with both empty when there is none. Called by kit/bin/landing/auto-land and by `merge --outside-workflow` in kit/bin/host/code-host.
# shellcheck disable=SC2034  # LIB_FLOW_SIGN and LIB_FLOW_HANDOFF are read by the scripts that source this file
request_flow_sign() {
  local branch="$1" common file pd handoff
  LIB_FLOW_SIGN=""; LIB_FLOW_HANDOFF=""
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  file="$common/$LIB_REQUESTS_SUBDIR/$branch.json"
  if [ -f "$file" ]; then
    if ! jq -e -s 'length == 1 and .[0]' "$file" >/dev/null 2>&1; then LIB_FLOW_SIGN="$file is not valid JSON"
    elif [ "$(jq -r '.origin? // empty' "$file")" = "$LIB_ORIGIN_WORKFLOW" ]; then LIB_FLOW_SIGN="$file says origin $LIB_ORIGIN_WORKFLOW"; fi
  fi
  pd="$(project_key "$LIB_KEY_PRIVATE_DIR")"
  for handoff in "$(dirname "$common")/${pd:-$LIB_PRIVATE_DIR}/$LIB_FEATURES_DIR"/*/"$LIB_HANDOFF_FILE"; do
    [ -f "$handoff" ] || continue
    if B="$branch" awk -v k="$LIB_HANDOFF_KEY" 'index($0, k) == 1 { v = substr($0, length(k) + 1); gsub(/^[ \t]+|[ \t\r]+$/, "", v)
         if (v == ENVIRON["B"]) found = 1 } END { exit !found }' "$handoff"; then
      LIB_FLOW_HANDOFF="$handoff"
      [ -n "$LIB_FLOW_SIGN" ] || LIB_FLOW_SIGN="$handoff names the integration branch"
      break
    fi
  done
  [ -n "$LIB_FLOW_SIGN" ]
}

# landing_line REVISION...: the sha of each commit on the first-parent history of the revisions (they go to git log, so `A ^B` and
# `A..B` work), newest first. Directly before a merge whose second parent is a squash landing it prints that squash's sha, so the
# commits after the landing never include the landing's own merge. A host that merges with a merge commit on top of the squash
# leaves only the merge on the line; the squash with the `Refs:` trailer is the merge's second parent. That parent S of merge M
# (parents P1, S) is a squash landing only when all hold: M has two parents and S has one; S is the only commit M brought in (S's
# parent is an ancestor of P1); S has a `Refs:` trailer; and S's subject ends with the task id suffix of the landing rule for one
# of the trailer's ids (` (#12)` for digits, ` (ENG-42)` otherwise; a slice `12.1` carries its parent's id). A plan-only branch
# without the suffix is no landing. With LIB_LANDING_BY_SUBJECT=1 a commit S with no `Refs:` trailer counts too when its subject
# ends with a keyed id (` (ENG-42)`): a host that squashes drops the trailer and keeps the title. Git processes: one for the line, one for the candidates, one `git merge-base` for each
# candidate whose parent is neither P1 nor on the line.
LIB_LANDING_LINE_FORMAT='%H %P%x09%s%x09%(trailers:key=Refs,valueonly,separator=%x2C)'
LIB_LANDING_CHECK_MARK='?'
# The keyed id at the end of a subject. A bare number there (` (#12)`) is a request number on GitHub, so it is no id.
LIB_LANDING_KEYED_RE=' [(][A-Z][A-Z0-9]*-[0-9]+[)]$'
LIB_LANDING_MERGE_FIELDS=3   # sha and two parents on the line of a merge
LIB_LANDING_TWO_PARENTS=2
landing_line() {
  local lines seconds meta l
  lines="$(git log --first-parent --format='%H %P' "$@" 2>/dev/null)" || return 1
  [ -n "$lines" ] || return 0
  seconds="$(awk -v merge="$LIB_LANDING_MERGE_FIELDS" 'NF == merge { print $NF }' <<<"$lines")"
  if [ -z "$seconds" ]; then awk '{ print $1 }' <<<"$lines"; return 0; fi
  meta="$(git log --no-walk=unsorted --stdin --format="$LIB_LANDING_LINE_FORMAT" <<<"$seconds" 2>/dev/null)"
  # Awk marks a squash it cannot place by the line alone with a leading mark; the loop below asks git about those.
  LIB_LL_MARK="$LIB_LANDING_CHECK_MARK" LIB_LL_KEYED="${LIB_LANDING_BY_SUBJECT:+$LIB_LANDING_KEYED_RE}" awk -F'\t' -v two="$LIB_LANDING_TWO_PARENTS" '
    function suffixed(subj, ids,   n, a, i, id, key) {
      if (ids == "") return ENVIRON["LIB_LL_KEYED"] != "" && subj ~ ENVIRON["LIB_LL_KEYED"]
      n = split(ids, a, ",")
      for (i = 1; i <= n; i++) {
        id = a[i]; gsub(/^[ \t]+|[ \t\r]+$/, "", id); sub(/^#/, "", id)
        if (id == "") continue
        if (id ~ /^.+\.[0-9]+$/) sub(/\.[0-9]+$/, "", id)
        key = (id ~ /^[0-9]+$/) ? " (#" id ")" : " (" id ")"
        if (length(subj) >= length(key) && substr(subj, length(subj) - length(key) + 1) == key) return 1
      }
      return 0
    }
    BEGIN { mark = ENVIRON["LIB_LL_MARK"] }
    FILENAME == ARGV[1] { n = split($1, p, " "); if (n == two && suffixed($2, $NF)) par[p[1]] = p[two]; next }
    { n = split($0, q, " "); sha[++cnt] = q[1]; p1[cnt] = q[two]; p2[cnt] = (n > two ? q[n] : ""); online[q[1]] = 1 }
    END {
      for (i = 1; i <= cnt; i++) {
        if (p2[i] != "" && (p2[i] in par)) {
          if (par[p2[i]] == p1[i] || (par[p2[i]] in online)) print p2[i]
          else print mark p2[i] " " p1[i] " " par[p2[i]]
        }
        print sha[i]
      }
    }' <(printf "%s\n" "$meta") <(printf "%s\n" "$lines") |
    while IFS= read -r l; do
      case "$l" in
        "$LIB_LANDING_CHECK_MARK"*)
          set -- ${l#"$LIB_LANDING_CHECK_MARK"}
          git merge-base --is-ancestor "$3" "$2" 2>/dev/null && echo "$1" ;;
        *) echo "$l" ;;
      esac
    done
}
