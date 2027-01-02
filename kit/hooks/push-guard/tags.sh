# shellcheck shell=bash
# May a tag be published? push-guard asks for a push that creates a tag on the remote, merge-word for a host command that
# publishes one (`gh release create`). Source it after kit/bin/lib.sh and ../merge-word/request.sh. A tag opens when
#   - the word: the owner's latest message approves with a bare "merge" or a delivery to production, or names this tag
#     ("release v1.2.3", "tag v1.2.3", "push the tag v1.2.3", "merge and tag v1.2.3", read as "merge" is: no question,
#     negation, quotation or condition). A message that names items or a request opens it only when what it names is what
#     was reviewed for the tagged commit: a request ("PR 12") as a request only, a link in its own repository only.
#   - or the word alone: a latest message that is only "release" (owner_said_release in lib.sh) opens a push of one version
#     tag, when it is the only version tag here on that commit and production and dev are different branches, so that there
#     is a review to hold it against. A second version tag there, published or not, could ride on the same word. It opens
#     no host command: after the push, `gh release create --verify-tag` needs no word.
#   - the commit: the tip of the production branch as last fetched (environments.prod.branch; without an adapter the
#     remote's default branch, else main or master; the local branch when there is no remote-tracking ref).
#   - the review, when production and dev are different branches: that tip holds the reviewed dev commit in force for the
#     word, as its second parent (kit-bin/gates/reviewed says what covers it) or, squashed to one parent, as its tree.

readonly TAG_REVIEWED="${BASH_SOURCE[0]%/*}/../../bin/gates/reviewed"
readonly TAG_PROD_KEY=.environments.prod.branch
readonly TAG_DEV_KEY=.environments.dev.branch
readonly TAG_FALLBACK_BRANCHES="main master"
readonly TAG_FIXED_ARGS=2   # tag_names' MESSAGE and TAG, before the branches
readonly TAG_VERSION_RE='^v[0-9]+(\.[0-9]+)+(-[0-9A-Za-z.-]+)?$'
readonly TAG_ALONE=alone   # tag_refusal's last argument: the push publishes this tag and no other
readonly TAG_ONE_PARENT=1
readonly TAG_TWO_PARENTS=2

# tag_names MESSAGE TAG BRANCH...: what MESSAGE approves for TAG, as named_requests prints it; exit 1 when it approves
# nothing. A phrase that names TAG is read as "merge".
tag_names() {
  local message="$1" tag="$2" rewritten; shift "$TAG_FIXED_ARGS"
  rewritten="$(TAG="$tag" perl -0pe 's/(?:\bmerge\s+and\s+)?\b(?:release|tag|push\s+the\s+tag)\s+\Q$ENV{TAG}\E(?![\w\/-]|\.\w)/merge/gi' <<<"$message")" || return 1
  named_requests "$rewritten" "$@"
}

# The branch production is, in folder DIR for remote REMOTE, when the adapter names none.
tag_default_branch() {   # tag_default_branch DIR REMOTE
  local head name
  if head="$(git -C "$1" symbolic-ref -q "refs/remotes/$2/HEAD")"; then printf '%s\n' "${head#"refs/remotes/$2/"}"; return 0; fi
  for name in $TAG_FALLBACK_BRANCHES; do
    if git -C "$1" show-ref --verify --quiet "refs/remotes/$2/$name" || git -C "$1" show-ref --verify --quiet "refs/heads/$name"; then
      printf '%s\n' "$name"; return 0
    fi
  done
  return 1
}

# release_unclear DIR TAG SHA PROD DEV ALONE: prints why a bare "release" does not say that TAG on SHA is the one meant,
# nothing when it does.
release_unclear() {
  local dir="$1" tag="$2" sha="$3" prod="$4" dev="$5" alone="$6" others
  if [ "$alone" != "$TAG_ALONE" ]; then printf 'it covers a push of one tag, and nothing else'
  elif [[ ! "$tag" =~ $TAG_VERSION_RE ]]; then printf '%s is no version tag' "$tag"
  elif [ "$dev" = "$prod" ]; then printf 'this project releases from %s itself, so no reviewed release is on record' "$prod"
  else
    others="$(git -C "$dir" tag --no-column --points-at "$sha" | grep -E "$TAG_VERSION_RE" | paste -sd ' ' -)"
    [ "$others" = "$tag" ] || printf 'the version tags here on that commit are: %s' "${others:-none}"
  fi
}

# tag_refusal DIR TAG SHA TRANSCRIPT [REMOTE [ALONE]]: prints why TAG on commit SHA of the repository in DIR waits, nothing
# when it may be published. ALONE is TAG_ALONE for a push of this one tag. Exit 1 when it cannot be checked.
tag_refusal() {
  local dir="$1" tag="$2" sha="$3" transcript="$4" remote="${5:-$LIB_ORIGIN}" alone="${6:-}" unclear="" again=""
  local prod dev tip message named word parents line id selector reviewed out
  local -a parent kinds
  prod="$(cd "$dir" && project_key "$TAG_PROD_KEY")" || return 1
  dev="$(cd "$dir" && project_key "$TAG_DEV_KEY")" || return 1
  [ -n "$prod" ] || prod="$(tag_default_branch "$dir" "$remote")" || { printf 'tag %s: the hook cannot tell which branch production is (no environments.prod.branch, no default branch of %s, no main)' "$tag" "$remote"; return 0; }
  [ -n "$dev" ] || dev="$prod"
  message=""
  [ -z "$transcript" ] || message="$(owner_last_message "$transcript")"
  if [ -z "$message" ] || ! named="$(tag_names "$message" "$tag" "$prod" "$dev")"; then
    if [ -z "$message" ] || ! owner_said_release "$transcript"; then
      printf 'publishing tag %s waits for the owner: their latest message does not approve it. Ask them to type "merge", or "release %s", as their latest message' "$tag" "$tag"
      return 0
    fi
    unclear="$(release_unclear "$dir" "$tag" "$sha" "$prod" "$dev" "$alone")" || return 1
    if [ -n "$unclear" ]; then
      printf 'the owner'\''s "release" does not say that tag %s is meant: %s. Ask them to type "release %s" as their latest message, and push that tag by itself' "$tag" "$unclear" "$tag"
      return 0
    fi
    named="" again=". If you then ask the owner again, the word is \"release $tag\""
  fi
  tip="$(git -C "$dir" rev-parse --verify --quiet "refs/remotes/$remote/$prod^{commit}")" ||
    tip="$(git -C "$dir" rev-parse --verify --quiet "refs/heads/$prod^{commit}")" || { printf 'tag %s: there is no branch %s here to tag; fetch it first' "$tag" "$prod"; return 0; }
  if [ "$sha" != "$tip" ]; then
    printf 'tag %s is on %s, but the tip of %s as last fetched is %s: a release tag goes on that commit. Fetch %s, put the tag there, then push it%s' \
      "$tag" "${sha:0:$LIB_SHORT_SHA}" "$prod" "${tip:0:$LIB_SHORT_SHA}" "$prod" "$again"
    return 0
  fi
  word="$(owner_last_time "$transcript")"
  reviewed="$tip"
  if [ "$dev" != "$prod" ]; then
    read -ra parent <<<"$(git -C "$dir" rev-list --parents -n 1 "$tip")"
    parents=$((${#parent[@]} - 1))
    if [ "$parents" -eq "$TAG_TWO_PARENTS" ]; then
      reviewed="${parent[$TAG_TWO_PARENTS]}"
      out="$(cd "$dir" && "$TAG_REVIEWED" check --rev "$reviewed" --branch "$dev" --word "$word" 2>&1)" ||
        { printf 'tag %s holds a commit of %s the owner was not shown: %s%s' "$tag" "$dev" "${out%.}" "$again"; return 0; }
    else
      reviewed="$(cd "$dir" && "$TAG_REVIEWED" show --branch "$dev" --word "$word" --head 2>/dev/null)" || reviewed=""
      if [ "$parents" -ne "$TAG_ONE_PARENT" ] || [ -z "$reviewed" ] || [ "$(git -C "$dir" rev-parse --verify --quiet "$reviewed^{tree}")" != "$(git -C "$dir" rev-parse "$tip^{tree}")" ]; then
        printf 'tag %s: the tip of %s does not hold the %s commit the owner was shown. Show them %s, record it with: kit-bin/gates/reviewed set --branch %s --rev <that commit>, release it, then tag%s' \
          "$tag" "$prod" "$dev" "$dev" "$dev" "$again"
        return 0
      fi
    fi
  fi
  # Named items and requests: each must be what was reviewed for this commit, and keeps its kind: a request is no item, and
  # a link names its repository.
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    out=1 kinds=(--cr --item) id="$line"
    case "$line" in
      "$LINK_PREFIX"*)
        id="${line##*#}" kinds=(--cr)
        line="${line#"$LINK_PREFIX"}"
        ! other_repo "$dir" "$id" "${line%#*}" || kinds=() ;;
      "$REQUEST_NAMED"*) id="${line#"$REQUEST_NAMED"}" kinds=(--cr) ;;
    esac
    for selector in ${kinds[@]+"${kinds[@]}"}; do
      if (cd "$dir" && "$TAG_REVIEWED" check --rev "$reviewed" "$selector" "$id" --word "$word" >/dev/null 2>&1); then out=0; break; fi
    done
    [ "$out" = 0 ] || { printf 'the owner'\''s latest message names %s, which is not what was reviewed for tag %s. Ask them to type "merge", or "release %s"' "$id" "$tag" "$tag"; return 0; }
  done <<<"$named"
}
