# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # the suites read what is set here, lib.sh and fixture.sh set the rest
# One request on GitLab and one on GitHub, of item KIT-20, sourced after fixture.sh by the suites of an answer that settles
# more than the merge.
readonly GH_HOST_URL=https://github.example.invalid
readonly LAND='kit-bin/landing/catch-up main'
readonly NAMED_SHA=8
readonly ITEM=KIT-20 OTHER_ITEM=KIT-21
readonly OTHER_COMMIT=0badc0de

# --- One request on each host, of item KIT-20. --------------------------------------------------------------------------
mk_repo gh "$GH_HOST_URL"
GH_LINK="$GH_HOST_URL/g/gh/pull/$A"
item_record() {   # item_record REPO LINK ITEM: the request record that ties the branch to its item
  request_record "$tmp/$1" "feat/$1" "$2"
  printf '{"cr":"%s","branch":"feat/%s","item":"%s"}\n' "$2" "$1" "$3" >"$tmp/$1/.git/agent-kit/requests/feat/$1.json"
}
on_host() {   # on_host gitlab|github: REPO, LINK, HEAD_SHA and MERGE, the command that merges the one request
  case "$1" in
    gitlab) REPO=ra LINK="$LA"; HEAD_SHA="$(head_of ra)"; MERGE="glab mr merge $A --sha $HEAD_SHA" ;;
    github) REPO=gh LINK="$GH_LINK"; HEAD_SHA="$(head_of gh)"; MERGE="gh pr merge $A --match-head-commit $HEAD_SHA" ;;
  esac
}
asked() {   # asked [QUESTION]: the request of on_host is on record, and the agent asks about it
  forget_records
  record_line "$tmp/$REPO" "feat/$REPO" "$HEAD_SHA" "$LINK"
  item_record "$REPO" "$LINK" "$ITEM"
  new_session; owner 'finish the change'; says "${1:-Can I merge $LINK?}"
}
