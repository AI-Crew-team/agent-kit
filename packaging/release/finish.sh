# shellcheck shell=bash
# `bin/release finish vX`: after the tag is pushed, the linux run, the package tests, the page.
readonly PUBLISH_JOB=publish
readonly HOMEBREW_FORMULA=Formula/agent-kit.rb

TAG_COMMIT="" LINUX_RUN="" LATEST=""

finish_tag() {
  local rc
  step "the tag $VERSION on origin"
  origin_tag_commit
  [ -n "$ORIGIN_COMMIT" ] || fail "origin has no tag $VERSION; run bin/release $COMMAND_CHECK $VERSION and push the tag first"
  TAG_COMMIT="$ORIGIN_COMMIT"
  PUBLIC_TAG="$VERSION is on origin; agent-kit update installs it from now"
  [ "$REHEARSAL" -eq 0 ] || PUBLIC_TAG="$VERSION is on origin; agent-kit update does not install a rehearsal"
  local_tag_commit
  [ -z "$LOCAL_COMMIT" ] || [ "$LOCAL_COMMIT" = "$TAG_COMMIT" ] ||
    fail "the local tag $VERSION ($LOCAL_COMMIT) and the one on origin ($TAG_COMMIT) are on different commits"
  git fetch --quiet origin "$BRANCH_MAIN" || fail "git fetch origin $BRANCH_MAIN failed"
  git fetch --quiet origin "$TAG_REFS$VERSION" || fail "git fetch of the tag $VERSION failed"
  git merge-base --is-ancestor "$TAG_COMMIT" "refs/remotes/origin/$BRANCH_MAIN"; rc=$?
  [ "$rc" -le 1 ] || fail "git cannot tell whether $TAG_COMMIT is on origin/main"
  [ "$rc" -eq 0 ] || fail "the commit of the tag ($TAG_COMMIT) is not on origin/main"
  git worktree add --quiet --detach "$TMP/$TAG_WORKTREE" "$TAG_COMMIT" || fail "could not make a worktree of the tag"
  step_done "$TAG_COMMIT"
}

finish_linux_run() {
  local poll id sha status conclusion title told=0
  step "the linux run of the tag"
  LINUX_RUN=""
  for ((poll = 0; poll < APPEAR_POLLS; poll++)); do
    list_runs "$LINUX_WORKFLOW" "$EVENT_PUSH" "$VERSION" --commit "$TAG_COMMIT"
    while IFS='|' read -r id sha status conclusion title; do
      [ -n "$id" ] && [ "$sha" = "$TAG_COMMIT" ] || continue
      LINUX_RUN="$id"
      break
    done <<<"$RUNS"
    [ -z "$LINUX_RUN" ] || break
    poll_wait
  done
  [ -n "$LINUX_RUN" ] || fail "no linux run of the push of $VERSION showed up; look at $WEB/actions/workflows/$LINUX_WORKFLOW"
  while :; do
    read_run "$LINUX_RUN"
    [ "$RUN_STATUS" != "$STATUS_COMPLETED" ] || break
    if [ "$RUN_STATUS" = "$STATUS_WAITING" ] && [ "$told" -eq 0 ]; then
      told=1
      say "the run waits for the approval: open $RUN_URL, click Review deployments, tick linux-packages, Approve and deploy"
      if [ "$WAIT" -eq 0 ]; then
        public_now
        say "next, start this now, in the background; it waits for the click: bin/release $COMMAND_FINISH $VERSION $WAIT_FLAG"
        exit "$EXIT_APPROVAL"
      fi
    fi
    poll_wait
  done
  [ "$RUN_CONCLUSION" = "$CONCLUSION_SUCCESS" ] ||
    fail "the linux run ended with $RUN_CONCLUSION. Failed jobs: $(failed_jobs). $RUN_URL
  Run them again with: gh run rerun $LINUX_RUN -R $REPOSITORY --failed"
  if [ "$REHEARSAL" -eq 0 ]; then
    [ "$(job_conclusion "$PUBLISH_JOB")" = "$CONCLUSION_SUCCESS" ] ||
      fail "the job $PUBLISH_JOB did not succeed (skipped when LINUX_PACKAGES is off). $RUN_URL
  Turn the variable on, then run it again with: gh run rerun $LINUX_RUN -R $REPOSITORY"
    PUBLIC_PACKAGES="published at $PACKAGES_WEB"
  else
    PUBLIC_PACKAGES="none, a rehearsal publishes no package"
  fi
  step_done "$RUN_URL"
}

finish_rehearsal() {
  step "the Windows package"
  build_windows "$TMP/$TAG_WORKTREE" "$TMP/windows"
  step_done
  say "rehearsal done. It could not prove:"
  say "  the upload of the packages"
  say "  the release page"
  say "  the README install commands of this version"
  say "  Homebrew"
}

run_finish() {
  say "nothing has to be merged into main until the end; main may move on"
  finish_tag
  finish_linux_run
  if [ "$REHEARSAL" -eq 1 ]; then finish_rehearsal; return 0; fi

  step "the install test of the published packages"
  published_test "$VERSION" "$FROM_REPOSITORY"
  step_done "$RUN_URL"

  make_draft "$TMP/$TAG_WORKTREE" "$LINUX_RUN"
  publish_page "$TAG_COMMIT"

  step "the README install commands of $VERSION"
  published_test "$VERSION" "$FROM_RELEASE"
  step_done "$RUN_URL"

  say "released $VERSION. Public now:"
  say "  the tag:            $WEB/tree/$VERSION"
  say "  the Linux packages: $PACKAGES_WEB"
  say "  the release page:   $WEB/releases/tag/$VERSION"
  say "  Homebrew:           not done here: point $HOMEBREW_FORMULA at $VERSION in a pull request"
}
