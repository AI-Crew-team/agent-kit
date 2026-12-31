# shellcheck shell=bash
# The release page of bin/release: read it, complete the draft, check every file by its digest, publish it once.
readonly PAGE_NONE=none PAGE_DRAFT=draft PAGE_PUBLIC=published
readonly PAGE_NOT_THERE='release not found'
# more than the repository will ever have: gh lists 30 pages without a limit
readonly RELEASE_LIST_LIMIT=1000
readonly ARTIFACT_NAME=linux-release
readonly SUM_SUFFIX=.sha256
readonly DIGEST_PREFIX=sha256:
# The files the README's install lines link to; a release without one is not published.
readonly LINKED_FILES="agent-kit_amd64.deb agent-kit_arm64.deb agent-kit.x86_64.rpm agent-kit.aarch64.rpm"
readonly WINDOWS_NOTES=packaging/release/windows-notes.md

PAGE_STATE="" PAGE_URL="" PAGE_ASSETS="" EXPECTED=""

# page_listed: true when gh's list of releases has a page of VERSION.
page_listed() {
  gh_read release list -R "$REPOSITORY" --limit "$RELEASE_LIST_LIMIT" --json tagName,isDraft \
    --jq "\"$ANSWER_MARK\", (.[] | .tagName)"
  marked
  grep -qxF -- "$VERSION" <<<"$GH_OUT"
}

# read_page: the page of VERSION, draft or published. PAGE_ASSETS gets "name|digest" lines.
# gh says "not found" also when one of its two lookups failed, so there is no page only when the list agrees.
read_page() {
  local first flag unseen=0
  PAGE_ASSETS="" PAGE_URL="" PAGE_STATE="$PAGE_NONE"
  until gh_read -a "$PAGE_NOT_THERE" release view "$VERSION" -R "$REPOSITORY" --json isDraft,url,assets \
    --jq "\"$ANSWER_MARK\", \"\(.isDraft)|\(.url)\", (.assets[] | \"\(.name)|\(.digest)\")"; do
    page_listed || return 0
    unseen=$((unseen + 1))
    [ "$unseen" -lt "$GH_ERROR_LIMIT" ] ||
      fail "gh lists a release page of $VERSION but did not find it $unseen times in a row; look at $WEB/releases"
    poll_wait
  done
  marked
  first="${GH_OUT%%$'\n'*}"
  IFS='|' read -r flag PAGE_URL <<<"$first"
  case "$flag" in
    true) PAGE_STATE="$PAGE_DRAFT" ;;
    false) PAGE_STATE="$PAGE_PUBLIC" ;;
    *) fail "gh gave a release page that cannot be read: $GH_OUT" ;;
  esac
  case "$GH_OUT" in *$'\n'*) PAGE_ASSETS="${GH_OUT#*$'\n'}" ;; esac
}

# page_digest NAME: the digest of that file on the page, empty when it is not there.
page_digest() {
  local name digest
  while IFS='|' read -r name digest; do
    if [ "$name" = "$1" ]; then echo "$digest"; return 0; fi
  done <<<"$PAGE_ASSETS"
}

expected_digest() {
  local name digest
  while IFS='|' read -r name digest; do
    if [ "$name" = "$1" ]; then echo "$digest"; return 0; fi
  done <<<"$EXPECTED"
}

file_digest() { echo "$DIGEST_PREFIX$(sha256 "$1")"; }

# no_strangers: a file on the page that this release does not have is never deleted here.
no_strangers() {
  local name digest
  while IFS='|' read -r name digest; do
    [ -n "$name" ] || continue
    [ -n "$(expected_digest "$name")" ] ||
      fail "the release page has a file that is not part of this release: $name. Look at $PAGE_URL and remove it by hand"
  done <<<"$PAGE_ASSETS"
}

# fetch_artifact RUN_ID DIR: the Linux files of the run; EXPECTED gets their names and digests.
fetch_artifact() {
  local file name
  gh_write run download "$1" -R "$REPOSITORY" -n "$ARTIFACT_NAME" -D "$2"
  EXPECTED=""
  for file in "$2"/*; do
    [ -f "$file" ] || fail "the artifact $ARTIFACT_NAME of run $1 is empty"
    EXPECTED="$EXPECTED${file##*/}|$(file_digest "$file")"$'\n'
  done
  for name in $LINKED_FILES; do
    [ -f "$2/$name" ] || fail "the artifact $ARTIFACT_NAME of run $1 has no $name"
  done
}

# published_windows: stops unless the published page holds a zip and a .sha256 that agree; EXPECTED then gets them.
published_windows() {
  local zip sum zip_digest sum_digest written rest dir="$TMP/published"
  local wrong="the published page lacks the Windows zip or its .sha256, or they disagree; it is never edited here: $PAGE_URL"
  zip="$(windows_zip_name)"
  sum="$zip$SUM_SUFFIX"
  zip_digest="$(page_digest "$zip")"
  sum_digest="$(page_digest "$sum")"
  [ -n "$zip_digest" ] && [ -n "$sum_digest" ] || fail "$wrong"
  gh_write release download "$VERSION" -R "$REPOSITORY" -p "$sum" -D "$dir"
  [ -f "$dir/$sum" ] || fail "could not download $sum"
  read -r written rest <"$dir/$sum"
  [ "$DIGEST_PREFIX$written" = "$zip_digest" ] && [ "$(file_digest "$dir/$sum")" = "$sum_digest" ] || fail "$wrong"
  EXPECTED="$EXPECTED$zip|$zip_digest"$'\n'"$sum|$sum_digest"$'\n'
}

# build_windows_pair SOURCE_DIR DIR: a new zip and its .sha256; EXPECTED gets them. A draft always gets a new pair:
# one that is there may agree with itself and still come from another commit.
build_windows_pair() {
  local zip sum
  zip="$(windows_zip_name)"
  sum="$zip$SUM_SUFFIX"
  build_windows "$1" "$2"
  printf '%s  %s\n' "$(sha256 "$2/$zip")" "$zip" >"$2/$sum" || fail "cannot write $sum"
  EXPECTED="$EXPECTED$zip|$(file_digest "$2/$zip")"$'\n'"$sum|$(file_digest "$2/$sum")"$'\n'
}

write_notes() {   # write_notes SOURCE_DIR FILE
  local section windows
  section="$(changelog_section "$1/$CHANGELOG_FILE" "$VERSION")" || fail "cannot read $CHANGELOG_FILE of the tag"
  has_text "$section" || fail "$CHANGELOG_FILE of the tag has no section ## $VERSION with text"
  windows="$(cat "$1/$WINDOWS_NOTES")" || fail "cannot read $WINDOWS_NOTES of the tag"
  printf '%s\n\n%s\n' "$section" "${windows//VERSION/$VERSION}" >"$2" || fail "cannot write the notes"
}

# page_matches: stops unless the page holds exactly the expected files, each with its digest.
page_matches() {
  local name digest
  no_strangers
  while IFS='|' read -r name digest; do
    [ -n "$name" ] || continue
    [ -n "$(page_digest "$name")" ] || fail "the release page lacks the file $name"
    [ "$(page_digest "$name")" = "$digest" ] || fail "the release page has a wrong digest for $name"
  done <<<"$EXPECTED"
}

# upload_missing DIRS...: uploads each expected file that the draft lacks or has with another digest.
upload_missing() {
  local name digest dir
  while IFS='|' read -r name digest; do
    [ -n "$name" ] && [ "$(page_digest "$name")" != "$digest" ] || continue
    for dir in "$@"; do
      [ ! -f "$dir/$name" ] || break
    done
    say "  uploading $name"
    # A here-string feeds the loop, so gh must not read it.
    gh_write release upload "$VERSION" "$dir/$name" -R "$REPOSITORY" --clobber </dev/null
  done <<<"$EXPECTED"
}

# make_draft SOURCE_DIR RUN_ID: the page as a draft, complete and checked, or checked only when it is published.
make_draft() {
  local notes="$TMP/notes.md"
  step "the release page"
  read_page
  if [ "$PAGE_STATE" = "$PAGE_PUBLIC" ]; then PUBLIC_PAGE="published: $PAGE_URL"
  elif [ "$PAGE_STATE" = "$PAGE_DRAFT" ]; then PUBLIC_PAGE="a draft, seen only by the team: $PAGE_URL"
  else PUBLIC_PAGE="none"
  fi
  fetch_artifact "$2" "$TMP/artifact"
  if [ "$PAGE_STATE" = "$PAGE_PUBLIC" ]; then
    published_windows
    page_matches
    step_done_before "it is published and its files are right"
    return 0
  fi
  write_notes "$1" "$notes"
  build_windows_pair "$1" "$TMP/windows"
  # A stranger's file stops the run before anything on the page changes.
  no_strangers
  if [ "$PAGE_STATE" = "$PAGE_NONE" ]; then
    gh_write release create "$VERSION" -R "$REPOSITORY" --verify-tag --draft --title "$VERSION" --notes-file "$notes"
  else
    gh_write release edit "$VERSION" -R "$REPOSITORY" --title "$VERSION" --notes-file "$notes"
  fi
  read_page
  [ "$PAGE_STATE" = "$PAGE_DRAFT" ] || fail "the draft of $VERSION is not there after it was made"
  PUBLIC_PAGE="a draft, seen only by the team: $PAGE_URL"
  upload_missing "$TMP/artifact" "$TMP/windows"
  read_page
  [ "$PAGE_STATE" = "$PAGE_DRAFT" ] || fail "the draft of $VERSION is gone or was published by someone else"
  page_matches
  step_done "a draft with the right files"
}

latest_release() {
  gh_read release view -R "$REPOSITORY" --json tagName --jq "\"$ANSWER_MARK\", .tagName"
  marked
  LATEST="$GH_OUT"
}

# publish_page COMMIT
publish_page() {
  local url
  step "publishing the page"
  if [ "$PAGE_STATE" = "$PAGE_PUBLIC" ]; then
    latest_release
    [ "$LATEST" = "$VERSION" ] || fail "the page is published, but the newest release is $LATEST"
    step_done_before
    return 0
  fi
  origin_tag_commit
  [ "$ORIGIN_COMMIT" = "$1" ] || fail "the tag $VERSION on origin is gone or on another commit now; nothing is published"
  gh_write release edit "$VERSION" -R "$REPOSITORY" --draft=false --latest --tag "$VERSION" --verify-tag
  url="$WEB/releases/tag/$VERSION"
  PUBLIC_PAGE="published: $url"
  read_page
  [ "$PAGE_STATE" = "$PAGE_PUBLIC" ] || fail "the page is not published after gh said it was"
  latest_release
  [ "$LATEST" = "$VERSION" ] || fail "the page is published, but the newest release is $LATEST"
  step_done "$PAGE_URL"
}
