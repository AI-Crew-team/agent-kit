#!/usr/bin/env bash
# spec-guard [session]: in a project with shared feature docs, deny a commit or a new change request that takes an item
# further while its spec or plan is only on this machine; say nothing otherwise.
# Registered on PreToolUse for Bash and for T3 Code's pull_request_create, and on SessionStart (with `session`), in
# Claude Code. Codex, Grok and Antigravity get the PreToolUse part through command-guard. It never answers "allow".
#
# Denied: `git commit` and `gh pr create` or `glab mr create` (commits.pl, next to this file, reads the command the way
# bash would) when `kit-bin/stages/feature-docs check` says the branch's item is blocked (kit-docs/feature-docs.md). The
# setting is the development branch's as last fetched; nothing is fetched. A check that fails, breaks off or passes its
# deadline lets the command through.
# Session start: in a project whose committed agent-kit.json names a tracker and no feature_docs, one line says that
# specs stay on this machine and how to choose. It blocks nothing and is not said in the headless loop.
# AGENT_KIT_SPEC_GUARD=off turns both off. No jq, perl or git, or bad JSON, means no output and exit 0. A command without
# "commit", "create" or "new" ends in bash builtins (../push-guard/guard.sh). Else the check runs under a deadline.
# AGENT_KIT_GUARD_DEADLINE: see guard.sh.
# Works with bash 3.2.

HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
case "$HERE" in /*) ;; *) HERE="$PWD/$HERE" ;; esac
readonly HERE
# First, so that the deadline counts from the start.
# shellcheck source=../push-guard/guard.sh
source "$HERE/../push-guard/guard.sh" || exit 0

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly LOOP_ON=1
readonly MODE_SESSION=session
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly READER=commits.pl
readonly KIT_BIN_REL=../../bin
readonly FEATURE_TOOL=stages/feature-docs
readonly EXIT_BLOCKED=3
readonly WORDS_RE='commit|create|[[:space:]]new([[:space:]]|$)'
readonly REQUEST_TOOL=mcp__t3-code__pull_request_create
readonly REQUEST_MARK=pull_request_create
readonly REQUEST_SCOPE=request
readonly UNIT_SEP=$'\x1f'
# shellcheck disable=SC2016  # jq variables
readonly PAYLOAD_JQ='fromjson? | objects | select(.tool_name == "Bash" or .tool_name == $request) | . as $p
  | ($p.tool_input | objects) as $in
  | [$p.tool_name, (($p.cwd | strings) // ""), (($in.head | strings) // ""), (($in.command | strings) // "")] | join("\u001f")'

# deny REASON: the PreToolUse deny of Claude Code.
deny() {
  jq -nc --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

check() {
  local fields tool="" cwd="" head="" cmd="" findings line
  guard_rest || exit 1
  fields="$(jq -Rsr --arg request "$REQUEST_TOOL" "$PAYLOAD_JQ" <<<"$GUARD_PAYLOAD")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' tool cwd head cmd <<<"$fields"
  cmd="${cmd%$'\n'}"
  [ -n "$tool" ] && [ -d "$cwd" ] || return 0
  if [ "${tool%$'\n'}" = "$REQUEST_TOOL" ]; then
    findings="$REQUEST_SCOPE$UNIT_SEP$UNIT_SEP${head%$'\n'}"
  else
    findings="$(SG_CMD="$cmd" SG_CWD="${cwd%$'\n'}" perl "$HERE/$READER")" || exit 1
  fi
  [ -n "$findings" ] || return 0
  local kit
  kit="$(cd -P "$HERE/$KIT_BIN_REL" && pwd)" || exit 1
  # shellcheck source=../../bin/lib.sh
  source "$kit/lib.sh" || exit 1
  while IFS= read -r line; do
    local scope dir branch rest out rc
    local paths=()
    IFS="$UNIT_SEP" read -r scope dir branch rest <<<"$line"
    [ -z "$rest" ] || IFS="$UNIT_SEP" read -r -a paths <<<"$rest"
    out="$(cd "$cwd" && { cd "${dir:-.}" 2>/dev/null || true; } && [ "$(feature_docs_mode)" = "$LIB_FEATURE_DOCS_SHARED" ] || exit 0
      # `git checkout NAME` names a branch only when there is one.
      if [ "${branch#\?}" != "$branch" ]; then
        branch="${branch#\?}"; git show-ref --verify --quiet "$LIB_HEADS_PREFIX$branch" || branch=""
      fi
      "$kit/$FEATURE_TOOL" check "$branch" "$scope" ${paths[@]+"${paths[@]}"} 2>&1)"
    rc=$?
    [ "$rc" -ne "$EXIT_BLOCKED" ] || { deny "spec-guard: $out"; return 0; }
  done <<<"$findings"
}

# The note at session start.
session() {
  local input cwd
  [ "${AGENT_KIT_LOOP:-}" != "$LOOP_ON" ] || return 0   # no person is there to read it
  input="$(cat)"
  cwd="$(jq -r 'objects | .cwd | strings' <<<"$input" 2>/dev/null)"
  [ -n "$cwd" ] && cd "$cwd" 2>/dev/null || return 0
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
  # shellcheck source=../../bin/lib.sh
  source "$HERE/$KIT_BIN_REL/lib.sh" || return 0
  ! in_loop && feature_docs_unset || return 0
  jq -nc --arg u "$LIB_FEATURE_DOCS_UNSET" \
    '{systemMessage: $u, hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: ("The person was shown this line: " + $u)}}'
}

main() {
  [ "${AGENT_KIT_SPEC_GUARD:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 && command -v git >/dev/null 2>&1 || return 0
  if [ "${1:-}" = "$MODE_SESSION" ]; then session; return 0; fi
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  if [[ "$GUARD_PAYLOAD" != *"$REQUEST_MARK"* ]]; then
    guard_command
    case $? in
      "$GUARD_RC_NONE") return 0 ;;
      0) guard_dollar_quoted || [[ "$GUARD_PLAIN" =~ $WORDS_RE ]] || return 0 ;;
    esac
  fi
  # A check that breaks off lets the command through: a project that does not share its docs is never blocked.
  guard_run check || true
}

main "${1:-}" 2>/dev/null || true
exit 0
