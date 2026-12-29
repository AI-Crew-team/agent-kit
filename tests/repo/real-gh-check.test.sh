#!/usr/bin/env bash
# tests/lib/lib.sh real_gh_check: the check the gh adapter suites run on every call their fake gh recorded. It must catch a gh
# subcommand, flag or --json field the real gh does not have, and pass the forms the adapters use today. Needs the real gh;
# it runs offline (see the helper).
source "$(dirname "$0")/../lib/lib.sh"
readonly FIELD_SEP=$'\037' ISSUE_NUMBER=12 LIST_LIMIT=1000
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
calls() { local c; : >"$tmp/calls"; for c in "$@"; do printf '%s\n' "$c" | tr '|' "$FIELD_SEP" >>"$tmp/calls"; done; }
verdict() {   # verdict "label" want(pass|fail) want-text: run the check on $tmp/calls in a subshell, compare
  local out rc
  out="$(fails=0; real_gh_check "$tmp/calls"; echo "rc=$fails")"; rc="${out##*rc=}"
  if [ "$2" = pass ]; then [ "$rc" = 0 ] || { echo "  $1: expected a pass, got: $out"; fails=$((fails+1)); }
  else [ "$rc" != 0 ] || { echo "  $1: expected a failure, got a pass"; fails=$((fails+1)); }; contains "$1" "$3" "$out"; fi
}
calls 'issue|create|--title|--weird title|--label|status:to-do|--body-file|-' \
      "issue|view|$ISSUE_NUMBER|--json|number,title,body,state,url|--jq|.title" \
      "issue|list|--state|all|--limit|$LIST_LIMIT|--json|number,state,stateReason,body,labels" \
      'pr|create|--base|develop|--head|feat|--fill' 'label|create|size:S|--force' \
      'repo|create|fakeuser/x|--private|--source|/tmp/x|--remote|origin' 'pr|list|-H|feat|--json=number' \
      "label|list|--limit|$LIST_LIMIT|--json|name|--jq|.[].name" "issue|edit|$ISSUE_NUMBER|--add-label|status:done|--remove-label|status:review" \
      "issue|close|$ISSUE_NUMBER" "issue|reopen|$ISSUE_NUMBER"
verdict "today's forms, a value that looks like a flag, short and --flag=value forms" pass
calls "pr|merge|$ISSUE_NUMBER|--match-head-commit|0123456789abcdef0123456789abcdef01234567|--merge"
verdict "merge conditions on a commit SHA" pass
# The forms the tracker adapters use for `statuses` and `move` are real ones.
calls "label|list|--limit|$LIST_LIMIT|--json|name|--jq|.[].name" "issue|edit|$ISSUE_NUMBER|--add-label|status:done|--remove-label|status:review" "issue|close|$ISSUE_NUMBER" "issue|reopen|$ISSUE_NUMBER"
verdict "the statuses and move forms" pass
calls 'label|list|--json|nombre'; verdict "an unknown label list field" fail "has no --json field 'nombre'"
calls "issue|reopen|$ISSUE_NUMBER|--reason|x"; verdict "an unknown flag on issue reopen" fail "has no flag --reason" 
calls 'issue|create|--title|t|--labels|x'; verdict "unknown flag" fail "has no flag --labels"
calls 'issue|list|-Z'; verdict "unknown short flag" fail "has no flag -Z"
calls 'issue|view|1|--json|number,stateReasonX'; verdict "unknown --json field" fail "has no --json field 'stateReasonX'"
calls 'pr|list|--json=number,titel'; verdict "unknown --json field in --json=" fail "has no --json field 'titel'"
calls 'issue|frob|1'; verdict "unknown subcommand" fail "'gh issue frob' is not a gh command"
: >"$tmp/calls"; verdict "nothing recorded" fail "no gh calls were recorded"
[ "$fails" -eq 0 ] || exit 1
exit 0
