# shellcheck shell=bash
# `bin/release check vX`: everything that can be proved without publishing, cheapest first, then the local tag.
readonly UNRELEASED=Unreleased CHANGELOG_FILE=CHANGELOG.md
readonly RELEASE_TAG_RE='^v[0-9]+\.[0-9]+\.[0-9]+$'
readonly VERSION_PARTS=3
readonly PACKAGES_VARIABLE=LINUX_PACKAGES PACKAGES_ON=on
readonly VARIABLE_NOT_THERE='variable .* was not found'
readonly VARIABLE_FORBIDDEN='Resource not accessible'
readonly GATE=bin/release-gate ALL_HERE=1
# where the suites of the code checks look for oxlint and vue
readonly OXLINT_PATH=.bin/oxlint VUE_PATH=vue
readonly FORMULA_CHECK=bin/check-formula
readonly ZERO_SHA=0000000000000000000000000000000000000000

HEAD_SHA=""

check_machine() {
  step "the machine and the rights on GitHub"
  if [ "$(system_name)" != "$MAC_SYSTEM" ]; then
    [ "$REHEARSAL" -eq 1 ] || fail "a release needs a Mac (Darwin), for its bash 3.2"
    say "  not a Mac: whether the scripts run with the bash 3.2 of a Mac stays unproved"
  fi
  gh auth status --hostname github.com >/dev/null 2>&1 || fail "gh is not signed in; run: gh auth login"
  gh_read api "repos/$REPOSITORY" --jq .permissions.admin
  [ "$GH_OUT" = true ] || fail "gh has no admin right on $REPOSITORY, which the tag rule asks for"
  step_done
}

check_checkout() {
  local changed tip
  step "the checkout against origin/main"
  git fetch --quiet origin "$BRANCH_MAIN" --tags || fail "git fetch origin $BRANCH_MAIN --tags failed"
  changed="$(git status --porcelain)" || fail "git status failed"
  [ -z "$changed" ] || fail "the checkout is not clean: $changed"
  HEAD_SHA="$(git rev-parse --verify HEAD)" || fail "cannot read HEAD"
  tip="$(git rev-parse --verify "refs/remotes/origin/$BRANCH_MAIN")" || fail "cannot read origin/$BRANCH_MAIN"
  [ "$HEAD_SHA" = "$tip" ] || fail "HEAD ($HEAD_SHA) is not the tip of origin/main ($tip); the pre-push hook runs this checkout"
  step_done "$HEAD_SHA"
}

check_unused() {
  step "nothing of $VERSION exists yet"
  origin_tag_commit
  if [ -n "$ORIGIN_COMMIT" ]; then
    PUBLIC_TAG="$VERSION is on origin; agent-kit update installs it from now"
    [ "$REHEARSAL" -eq 0 ] || PUBLIC_TAG="$VERSION is on origin; agent-kit update does not install a rehearsal"
    [ "$ORIGIN_COMMIT" != "$HEAD_SHA" ] ||
      fail "$VERSION is on origin already; go on with: bin/release $COMMAND_FINISH $VERSION"
    fail "origin has the tag $VERSION on another commit ($ORIGIN_COMMIT)"
  fi
  PUBLIC_TAG="$VERSION is not on origin"
  read_page
  if [ "$PAGE_STATE" != "$PAGE_NONE" ]; then
    PUBLIC_PAGE="there is one ($PAGE_STATE): $PAGE_URL"
    fail "there is a release page of $VERSION already ($PAGE_STATE): $PAGE_URL"
  fi
  PUBLIC_PAGE="none"
  local_tag_commit
  [ -z "$LOCAL_COMMIT" ] || [ "$LOCAL_COMMIT" = "$HEAD_SHA" ] ||
    fail "the local tag $VERSION is on another commit ($LOCAL_COMMIT); remove it with: git tag -d $VERSION"
  step_done
}

# version_above A B: A is a higher X.Y.Z than B.
version_above() {
  awk -v a="${1#v}" -v b="${2#v}" -v parts="$VERSION_PARTS" 'BEGIN {
    split(a, x, "."); split(b, y, ".")
    for (i = 1; i <= parts; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 }
    exit 1 }'
}

# first_heading FILE [SKIP]: the title of the first "## " section, leaving out a section SKIP.
first_heading() {
  awk -v skip="${2:-}" '/^## / { title = substr($0, index($0, " ") + 1); if (title != skip) { print title; exit } }' "$1"
}

check_version_and_changelog() {
  local tags tag newest="" own="${VERSION%%$REHEARSAL_MARK*}" unreleased section
  step "the version and $CHANGELOG_FILE"
  tags="$(git tag --list 'v*')" || fail "cannot list the tags"
  while read -r tag; do
    [[ "$tag" =~ $RELEASE_TAG_RE ]] && [ "$tag" != "$VERSION" ] || continue
    if [ -z "$newest" ] || version_above "$tag" "$newest"; then newest="$tag"; fi
  done <<<"$tags"
  [ -z "$newest" ] || version_above "$own" "$newest" || fail "$VERSION is not newer than the newest release tag, $newest"
  unreleased="$(changelog_section "$CHANGELOG_FILE" "$UNRELEASED")" || fail "cannot read $CHANGELOG_FILE"
  if [ "$REHEARSAL" -eq 1 ]; then
    section="$unreleased"
    has_text "$section" || section="$(changelog_section "$CHANGELOG_FILE" "$(first_heading "$CHANGELOG_FILE")")"
    has_text "$section" || fail "$CHANGELOG_FILE has no section with text to rehearse with"
  else
    ! has_text "$unreleased" || fail "$CHANGELOG_FILE still has text under ## $UNRELEASED"
    section="$(changelog_section "$CHANGELOG_FILE" "$VERSION")"
    has_text "$section" || fail "$CHANGELOG_FILE has no section ## $VERSION with text"
    [ "$(first_heading "$CHANGELOG_FILE" "$UNRELEASED")" = "$VERSION" ] ||
      fail "$CHANGELOG_FILE does not have ## $VERSION on top"
  fi
  step_done
}

check_variable() {
  step "the repository variable $PACKAGES_VARIABLE"
  if gh_read -a "$VARIABLE_FORBIDDEN|$VARIABLE_NOT_THERE" variable get "$PACKAGES_VARIABLE" -R "$REPOSITORY"; then
    [ "$GH_OUT" = "$PACKAGES_ON" ] || fail "$PACKAGES_VARIABLE is '$GH_OUT', not $PACKAGES_ON: the linux run would not publish"
    step_done "$PACKAGES_ON"
  elif grep -qE -- "$VARIABLE_FORBIDDEN" "$TMP/gh.err"; then
    step_done "$PACKAGES_VARIABLE may not be read with this sign-in; going on without it"
  else
    fail "$PACKAGES_VARIABLE is not set: the linux run would not publish"
  fi
}

# Without oxlint or vue the suites of the code checks end as SKIP and the gate refuses, for a rehearsal too: said here, before
# the long steps. The gate runs them in another folder, so a relative path finds nothing there.
check_node_modules() {
  local dir="${AGENT_KIT_TEST_NODE_MODULES:-}" missing=""
  step "oxlint and vue for the suites of the code checks"
  case "$dir" in
    /*)
      [ -x "$dir/$OXLINT_PATH" ] || missing="$dir has no oxlint"
      [ -d "$dir/$VUE_PATH" ] || missing="${missing:-$dir has no vue}" ;;
    *) missing="AGENT_KIT_TEST_NODE_MODULES is not set to the full path of a node_modules folder" ;;
  esac
  [ -z "$missing" ] || fail "$missing; set AGENT_KIT_TEST_NODE_MODULES to a node_modules folder with oxlint and vue"
  step_done
}

check_formula() {
  local said
  step "the Homebrew formula"
  said="$("$FORMULA_CHECK" "$HEAD_SHA" 2>&1)" || fail "$said"
  step_done
}

run_check() {
  local newest linux macos="" macos_left_out="" windows published id
  check_machine
  check_checkout
  check_unused
  check_version_and_changelog
  check_variable
  check_node_modules
  check_formula

  step "the runs on $BRANCH_MAIN for $HEAD_SHA"
  gh_read release view -R "$REPOSITORY" --json tagName --jq "\"$ANSWER_MARK\", .tagName"
  marked
  newest="$GH_OUT"
  [[ "$newest" =~ $RELEASE_TAG_RE ]] || fail "cannot read the newest public release: $newest"
  ensure_run "$LINUX_WORKFLOW" "" "$HEAD_SHA"; linux="$RUN_ID"
  # when every suite runs on this computer, the gate asks nothing of GitHub's Macs, so their run must not stop the release
  if [ "${AGENT_KIT_RELEASE_ALL_HERE:-}" = "$ALL_HERE" ]; then macos_left_out=yes
  else ensure_run "$MACOS_WORKFLOW" "" "$HEAD_SHA"; macos="$RUN_ID"; fi
  ensure_run "$WINDOWS_WORKFLOW" "" "$HEAD_SHA"; windows="$RUN_ID"
  ensure_run "$PUBLISHED_WORKFLOW" "$(published_title "$newest" "$FROM_RELEASE")" "$HEAD_SHA" \
    "version=$newest" "from=$FROM_RELEASE"
  published="$RUN_ID"
  step_done

  step "the Windows package"
  build_windows "$root" "$TMP/windows"
  step_done

  step "the release gate"
  printf '%s%s %s %s%s %s\n' "$TAG_REFS" "$VERSION" "$HEAD_SHA" "$TAG_REFS" "$VERSION" "$ZERO_SHA" | AGENT_KIT_RELEASE_WAIT=1 "$GATE" ||
    fail "the release gate ($GATE) refused $HEAD_SHA"
  step_done

  step "waiting for the runs"
  for id in "$linux" $macos "$windows" "$published"; do
    wait_run "$id"
    [ "$RUN_SHA" = "$HEAD_SHA" ] || fail "the run $RUN_URL is of $RUN_SHA, not of $HEAD_SHA"
    run_succeeded
  done
  step_done

  step "the local tag $VERSION"
  git fetch --quiet origin "$BRANCH_MAIN" --tags || fail "git fetch origin $BRANCH_MAIN --tags failed"
  [ "$(git rev-parse --verify "refs/remotes/origin/$BRANCH_MAIN")" = "$HEAD_SHA" ] ||
    fail "main moved on while $HEAD_SHA was checked; start again on the new tip of main"
  local_tag_commit
  if [ -z "$LOCAL_COMMIT" ]; then
    git tag -a -m "$VERSION" "$VERSION" "$HEAD_SHA" || fail "git tag failed"
    step_done
  elif [ "$LOCAL_COMMIT" = "$HEAD_SHA" ]; then
    step_done_before
  else
    fail "the local tag $VERSION is on another commit ($LOCAL_COMMIT); remove it with: git tag -d $VERSION"
  fi

  say "ready. Next, as a call of its own: git push origin $VERSION"
  say "The push needs the owner's latest message to be: release $VERSION"
  # the push guard takes the plain push only, so the switch cannot stand on its line
  [ -z "$macos_left_out" ] || say "AGENT_KIT_RELEASE_ALL_HERE=$ALL_HERE has to be in the environment of that push too: a person runs it in a terminal that has it, or an agent that was started with it"
  say "After it: bin/release $COMMAND_FINISH $VERSION"
}
