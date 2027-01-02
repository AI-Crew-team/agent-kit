# Shared set-up of the kit/bin/update suites: the fixture checkout, its profile and the helpers. Sourced, not run.
# shellcheck shell=bash
# shellcheck disable=SC2034 # the suites read these
source "$(dirname "${BASH_SOURCE[0]}")/../lib/release-lib.sh"
source "$(dirname "${BASH_SOURCE[0]}")/../lib/dead-run.sh"
dead_run_tools "$tmp/tools"
readonly EXIT_USAGE=2
readonly SHA_BITS=256
readonly RC_REFUSED="1 2"
readonly KIT_V2=2
readonly SHIFT_REFUSE_ARGS=3
readonly KIT_REV_MIN_LENGTH=7
readonly KIT_REV_MAX_LENGTH=12
readonly LISTED_ENTRIES=3
readonly PERM_OWNER_WRITE="-200"
readonly PERM_GROUP_WRITE="-020"
readonly PERM_OTHER_WRITE="-002"

fx() {   # fx NAME: checkout + origin + tags, and a profile installed from the checkout at v1
  d="$tmp/$1"; mkdir -p "$d"
  repo="$d/checkout"; origin="$d/origin.git"; brain="$d/brain"
  export AGENT_KIT_RELEASES="$d/releases"; rel="$AGENT_KIT_RELEASES"
  git init -q --bare -b main "$origin"; git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
  git -C "$repo" config commit.gpgsign false; git -C "$repo" config tag.gpgsign false
  git -C "$repo" config core.hooksPath /dev/null
  git -C "$repo" remote add origin "$origin"
  write_kit "$repo" 1
  mkdir -p "$repo/brain"; echo private >"$repo/brain/private.md"; echo '# fixture' >"$repo/README.md"
  git -C "$repo" add -A; git -C "$repo" commit -q -m v1; git -C "$repo" tag v1
  git -C "$repo" push -q origin main v1 >/dev/null 2>&1
  mkdir -p "$brain/settings/claude"; echo '# index' >"$brain/index.md"; echo '- local rule' >"$brain/rules.local.md"
  echo '{"env": {"BRAIN_NOTE": "@BRAIN@/note"}}' >"$brain/settings/claude/mine.json"
  new_profile "$1/profile"
  "$repo/kit/bin/install" --profile "$prof" --brain "$brain" >/dev/null 2>&1 || fail "fixture: first install from the checkout failed"
  write_kit "$repo" "$KIT_V2"
  git -C "$repo" add -A; git -C "$repo" commit -q -m v2; git -C "$repo" tag -a v2 -m v2
  git -C "$repo" push -q origin main v2 >/dev/null 2>&1
}
# Run from outside the checkout: the script must find its checkout from its own path.
upd() { local o r; o="$(cd "$tmp" && "$repo/kit/bin/update" --profile "$prof" "$@" 2>&1)"; r=$?; { echo "\$ update $*  ($(basename "$d"), exit $r)"; echo "$o"; } >>"$tmp/upd.log"; echo "$o"; return "$r"; }
man() { echo "$prof/.agent-kit/manifest.json"; }
writable_entries() { find "$1" \( -perm "$PERM_OWNER_WRITE" -o -perm "$PERM_GROUP_WRITE" -o -perm "$PERM_OTHER_WRITE" \); }
state() {   # the kit's footprint in the profile, as the owner sees it
  local l
  for l in "$prof"/skills/*; do if [ -L "$l" ]; then echo "link $(basename "$l") -> $(readlink "$l")"; fi; done
  echo "settings: $(jq -S -c . "$prof/settings.json")"
  echo "AGENTS.md: $(cat "$prof/AGENTS.md" 2>&1)"; echo "CLAUDE.md: $(cat "$prof/CLAUDE.md" 2>&1)"
  echo "finder: $(cat "$prof/agents/finder.md" 2>&1)"
}
sha_of() { git -C "$repo" rev-parse "$1^{commit}"; }
refuse() {   # refuse LABEL REGEX1 REGEX2 ARGS...: exit 1 or 2, a message, and nothing changed
  local label="$1" r1="$2" r2="$3" out rc bp br; shift "$SHIFT_REFUSE_ARGS"
  bp="$(snap "$prof")"; br="$(snap "$rel")"
  out="$(upd "$@")"; rc=$?
  rc_in "$label" "$RC_REFUSED" "$rc"; matches "$label (message)" "$r1" "$out"; matches "$label (message)" "$r2" "$out"
  same_snap "$label: profile" "$bp" "$(snap "$prof")"; same_snap "$label: releases" "$br" "$(snap "$rel")"
}
tamper() {   # tamper TAG FILE-IN-COPY: change one file of a release copy and keep it read-only
  chmod -R u+w "$rel/$1"; echo tampered >>"$rel/$1/kit/$2"; chmod -R a-w "$rel/$1"
}
