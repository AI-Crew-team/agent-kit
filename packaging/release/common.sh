# shellcheck shell=bash
# shellcheck disable=SC2034  # the other parts read the names
# Constants, messages and the calls of gh for bin/release. Sourced after packaging/lib.sh. Works with macOS's bash 3.2.
readonly REPOSITORY=AI-Crew-team/agent-kit
readonly WEB=https://github.com/$REPOSITORY
readonly PACKAGES_WEB=https://packages.ai-crew.dev
readonly COMMAND_CHECK=check COMMAND_FINISH=finish WAIT_FLAG=--wait
readonly EXIT_STOP=1 EXIT_APPROVAL=3
readonly REHEARSAL_MARK=-rc
readonly POLL_SECONDS="${AGENT_KIT_RELEASE_POLL:-30}"
readonly GH_ERROR_LIMIT=10
readonly TAG_REFS=refs/tags/
readonly TEMP_PREFIX=agent-kit-release
readonly TAG_WORKTREE=tag
readonly MAC_SYSTEM=Darwin
# Every answer read through jq starts with this, so an empty or cut answer is never read as "nothing there".
readonly ANSWER_MARK=answer
readonly NOT_CHECKED="not looked at by this run"

STEP=start
GH_OUT=""
PUBLIC_TAG="$NOT_CHECKED" PUBLIC_PACKAGES="$NOT_CHECKED" PUBLIC_PAGE="$NOT_CHECKED"

say() { echo "release: $*"; }
step() { STEP="$1"; say "$STEP ..."; }
step_done() { say "$STEP: done${1:+, $1}"; }
step_done_before() { say "$STEP: done before${1:+, $1}"; }

public_now() {
  echo "public now:"
  echo "  the tag:            $PUBLIC_TAG"
  echo "  the Linux packages: $PUBLIC_PACKAGES"
  echo "  the release page:   $PUBLIC_PAGE"
}

# fail WHY: the step, why, what is public and the command that goes on; then exit 1.
fail() {
  {
    echo "release: FAILED at the step: $STEP"
    echo "  why: $*"
    public_now
    echo "go on with: bin/release $COMMAND $VERSION"
  } >&2
  exit "$EXIT_STOP"
}

cleanup() {
  [ ! -d "$TMP/$TAG_WORKTREE" ] || git -C "$root" worktree remove --force "$TMP/$TAG_WORKTREE" >/dev/null 2>&1
  rm -rf "$TMP"
}

system_name() { uname -s; }

# A sleeping Mac would stop the polling.
keep_awake() {
  [ "$(system_name)" = "$MAC_SYSTEM" ] || return 0
  command -v caffeinate >/dev/null || return 0
  caffeinate -i -w $$ >/dev/null 2>&1 &
}

poll_wait() { sleep "$POLL_SECONDS"; }

# gh_read [-a REGEX] ARGS...: a gh call that only reads; GH_OUT gets its output. It is tried again after an error, and the
# script stops after GH_ERROR_LIMIT errors in a row. With -a, an error that matches REGEX means "not there": return 1.
gh_read() {
  local absent="" errors=0
  if [ "$1" = -a ]; then absent="$2"; shift; shift; fi
  while :; do
    if GH_OUT="$(gh "$@" 2>"$TMP/gh.err")"; then return 0; fi
    if [ -n "$absent" ] && grep -qE -- "$absent" "$TMP/gh.err"; then GH_OUT=""; return 1; fi
    errors=$((errors + 1))
    [ "$errors" -lt "$GH_ERROR_LIMIT" ] || fail "gh failed $errors times in a row: $(tail -n 1 "$TMP/gh.err")"
    poll_wait
  done
}

# marked: stops unless GH_OUT starts with ANSWER_MARK, then drops that line from it.
marked() {
  case "$GH_OUT" in
    "$ANSWER_MARK") GH_OUT="" ;;
    "$ANSWER_MARK"$'\n'*) GH_OUT="${GH_OUT#*$'\n'}" ;;
    *) fail "gh gave an answer that cannot be read: $GH_OUT" ;;
  esac
}

# gh_write ARGS...: a gh call that changes something. Never tried again here, since the first try may have arrived.
gh_write() {
  gh "$@" >"$TMP/gh.out" 2>"$TMP/gh.err" || fail "gh $1 $2 failed: $(tail -n 1 "$TMP/gh.err")"
}

# origin_tag_commit: ORIGIN_COMMIT gets the commit of the tag VERSION on origin, empty when origin has none.
origin_tag_commit() {
  local refs sha name
  refs="$(git ls-remote origin "$TAG_REFS$VERSION" "$TAG_REFS$VERSION^{}")" || fail "could not read the tags of origin"
  ORIGIN_COMMIT=""
  while read -r sha name; do
    [ -n "$sha" ] || continue
    case "$name" in
      *'^{}') ORIGIN_COMMIT="$sha"; return 0 ;;
      *) ORIGIN_COMMIT="$sha" ;;
    esac
  done <<<"$refs"
}

# local_tag_commit: LOCAL_COMMIT gets the commit of the local tag VERSION, empty when there is none.
local_tag_commit() {
  local rc
  LOCAL_COMMIT="$(git rev-parse --verify --quiet "$TAG_REFS$VERSION^{commit}")"; rc=$?
  [ "$rc" -le 1 ] || fail "could not read the local tag $VERSION"
}

# changelog_section FILE TITLE: the lines below "## TITLE", up to the next section.
changelog_section() {
  awk -v heading="## $2" '$0 == heading { on = 1; next } /^## / { on = 0 } on' "$1"
}
has_text() { grep -q '[^[:space:]]' <<<"$1"; }
