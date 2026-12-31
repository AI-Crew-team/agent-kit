#!/usr/bin/env bash
# kit/bin/ship/prerequisites N: the prerequisites of feature N in other repositories, one `id name path landed|open` row each,
# tab-separated, in the listed order. Exit 0; 1 naming what is missing or does not match; 2 usage; 3 no such section.
# Also the order both ship in, and the line parent-command prints first while one is open. All names and ids are made up.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../prerequisites/two-repos-lib.sh
source "$src/tests/prerequisites/two-repos-lib.sh"
readonly OK=0 MISSING=1 USAGE=2 NO_SECTION=3
readonly FEATURE=40
readonly FIRST=13
readonly SECOND=ABC-7
readonly THIRD=12
readonly OTHER_ITEM=41
readonly NO_ITEM=99
readonly PLANNED_A=41 PLANNED_B=42
readonly WHY="adds the endpoint"
readonly TAB=$'\t'
readonly GATE="$src/kit/bin/ship/prerequisites"
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT

app=""; api=""; web=""; world=0
# trio: `app` with the approved feature, which needs FIRST and THIRD in api and SECOND in web. web knows app as `shop`.
trio() {
  local root
  world=$((world + 1)); root="$tmp/$world"; mkdir -p "$root"
  two_env "$root"
  app="$root/app"; api="$root/api"; web="$root/web"
  two_repo "$app" app "$TWO_APP_DEV" "$TWO_APP_PROD" "{\"api\": \"$(identity api)\", \"web\": \"$(identity web)\"}"
  two_repo "$api" api "$TWO_API_DEV" "$TWO_API_PROD" "{\"app\": \"$(identity app)\"}"
  two_repo "$web" web "$TWO_API_DEV" "$TWO_API_PROD" "{\"shop\": \"$(identity app)\"}"
  item_in "$app" "$FEATURE" "After: $FIRST, $SECOND, $THIRD ($WHY)"
  prerequisite_plan "$app" "$FEATURE" "- $FIRST in api ($WHY)" "- $SECOND in web ($WHY, then more)" "- $THIRD in api ($WHY)"
  # A later section is no part of the list.
  printf '\n## Build order\n\n- %s in api (%s)\n' "$OTHER_ITEM" "$WHY" >>"$(handoff "$app" "$FEATURE")/planning-handoff.md"
  item_in "$api" "$FIRST" "Needed by: $FEATURE in app ($WHY)"
  item_in "$api" "$THIRD" "Needed by: $FEATURE in app ($WHY)"
  item_in "$web" "$SECOND" "Needed by: $FEATURE in shop ($WHY)"
}
run() {   # run ARGS...: in DIR (default app), sets out, err and rc
  out="$(cd "${DIR:-$app}" && "$GATE" "$@" 2>"$tmp/err" </dev/null)"; rc=$?
  err="$(cat "$tmp/err")"
}
same() {   # same LABEL WANT GOT
  [ "$2" = "$3" ] || { printf '  %s: want\n%s\n  got\n%s\n' "$1" "$2" "$3"; fails=$((fails+1)); }
}
row() { printf '%s\t%s\t%s\t%s' "$1" "$2" "$3" "$4"; }   # row ID NAME PATH STATE
rows() {   # rows LABEL STATE-FIRST STATE-SECOND STATE-THIRD: exit 0 and exactly these rows
  run "$FEATURE"
  check "$1: exit" "$OK" "$rc"
  same "$1" "$(row "$FIRST" api "$api" "$2")"$'\n'"$(row "$SECOND" web "$web" "$3")"$'\n'"$(row "$THIRD" api "$api" "$4")" "$out"
}
missing() {   # missing LABEL TOKEN [ID]: exit 1, TOKEN named, no row
  run "${3:-$FEATURE}"
  check "$1: exit" "$MISSING" "$rc"
  contains "$1: names it" "$2" "$out$err"
  lacks "$1: no row" "$TAB" "$out"
}

# --- the rows -----------------------------------------------------------------------------------------------------------------
trio
rows "all open" open open open
same "all open: stderr" "" "$err"
git -C "$app" worktree add -q -b side "${app%/*}/wt/side" "$TWO_APP_DEV"
DIR="${app%/*}/wt/side" rows "from a linked worktree" open open open
for id in "$FIRST" "$SECOND" "$THIRD"; do land_on "$app" "$id"; done
rows "the same ids landed in this repository do not count" open open open

# --- both ship in order: each lands in its own repository, the feature waits until the last one -------------------------------
trio
item_in "$app" "$FEATURE" "After: $FIRST, $SECOND, $THIRD ($WHY)"
waits_for() {   # waits_for LABEL EXIT
  ( cd "$app" && "$src/kit/bin/gates/may-merge" "$FEATURE" >/dev/null 2>&1 </dev/null ); check "$1: may-merge" "$2" "$?"
}
waits_for "nothing landed" "$MISSING"
land_remote api "$TWO_API_DEV" "$FIRST"; git -C "$api" fetch -q origin
rows "the first landed" landed open open
waits_for "the first landed" "$MISSING"
land_remote web "$TWO_API_DEV" "$SECOND"; git -C "$web" fetch -q origin
rows "the second landed" landed landed open
waits_for "two of three landed" "$MISSING"
release_remote api "$TWO_API_DEV" "$TWO_API_PROD" "$THIRD"; git -C "$api" fetch -q origin
run "$FEATURE"; contains "after a release the production branch counts" "$(row "$THIRD" api "$api" landed)" "$out"
waits_for "all landed" "$OK"

trio
mkdir -p "${app%/*}/far"
mv "$web" "${app%/*}/far/web-checkout"; web="${app%/*}/far/web-checkout"
printf '{"repository_paths": {"%s": "%s"}}\n' "$(identity web)" "$web" >"$AGENT_KIT_SETTINGS"
rows "a path from the machine settings" open open open

# --- exit 1: what is missing or does not match --------------------------------------------------------------------------------
trio
missing "no folder for the feature" "$NO_ITEM" "$NO_ITEM"

trio
perl -pi -e 's/^Spec: approved$/Spec: in progress/' "$(handoff "$app" "$FEATURE")/planning-handoff.md"
missing "the spec is not approved" "Spec"

trio
rm -rf "$(handoff "$web" "$SECOND")"
missing "the prerequisite has no handoff folder" "$SECOND"

trio
rm "$(handoff "$web" "$SECOND")/item.md"
missing "the prerequisite has no item.md" "$SECOND"

trio
item_in "$api" "$THIRD"
missing "no Needed by line" "$THIRD"

trio
item_in "$api" "$THIRD" "Needed by: $OTHER_ITEM in app ($WHY)"
missing "Needed by names another feature" "$THIRD"

trio
item_in "$web" "$SECOND" "Needed by: $FEATURE in app ($WHY)"
missing "Needed by uses a name that is not this repository's name there" "$SECOND"

trio
item_in "$api" "$THIRD"
item_in "$app" "$THIRD" "Needed by: $FEATURE in app ($WHY)"
missing "the line in this repository's item does not count" "$THIRD"

trio
prerequisite_plan "$app" "$FEATURE" "- $FIRST in nowhere ($WHY)"
missing "a name that agent-kit.json does not list" nowhere

trio
rm -rf "$web"
missing "a repository that is not there" web

trio
git -C "$web" remote set-url origin "$(origin_url other)"
missing "a repository with another origin" web

# --- exit 3: no such section --------------------------------------------------------------------------------------------------
trio
printf 'Spec: approved\n\n## Build order\n\n- %s One\n' "$OTHER_ITEM" >"$(handoff "$app" "$FEATURE")/planning-handoff.md"
run "$FEATURE"; check "no section" "$NO_SECTION" "$rc"; same "no section: stdout" "" "$out"

# --- exit 2: usage ------------------------------------------------------------------------------------------------------------
run; check "no argument" "$USAGE" "$rc"
run "$FEATURE" "$FIRST"; check "two arguments" "$USAGE" "$rc"
run ../x; check "a bad id" "$USAGE" "$rc"
run --nope; check "an unknown flag" "$USAGE" "$rc"
run -h; check "-h: exit" "$OK" "$rc"; contains "-h names the script" prerequisites "$out"

# --- --pairs: the same entries without the last column, from what is on this machine alone ---------------------------------------
pairs() {   # pairs LABEL: exit 0 and exactly the three rows of id, name and path
  run "$FEATURE" --pairs
  check "$1: exit" "$OK" "$rc"
  same "$1" "$(printf '%s\t%s\t%s\n%s\t%s\t%s\n%s\t%s\t%s' "$FIRST" api "$api" "$SECOND" web "$web" "$THIRD" api "$api")" "$out"
}
# counts_ssh: every fetch of the fixture goes through ssh, so this records any.
counts_ssh() {
  ssh_log="${app%/*}/ssh-calls"; : >"$ssh_log"
  printf '#!/usr/bin/env bash\necho "$*" >>"%s"\nexec "%s" "$@"\n' "$ssh_log" "${app%/*}/fake-ssh" >"${app%/*}/counting-ssh"
  chmod +x "${app%/*}/counting-ssh"; export GIT_SSH_COMMAND="${app%/*}/counting-ssh"
}

trio
counts_ssh
pairs "--pairs"
same "--pairs: stderr" "" "$err"
same "--pairs: no fetch" "" "$(cat "$ssh_log")"
run "$FEATURE"; check "without the option: exit" "$OK" "$rc"
[ -s "$ssh_log" ] || { echo "  the fetch counter records nothing, so it proves nothing"; fails=$((fails+1)); }
git -C "$app" worktree add -q -b pairs-side "${app%/*}/wt/pairs" "$TWO_APP_DEV"
DIR="${app%/*}/wt/pairs" pairs "--pairs from a linked worktree"
land_remote api "$TWO_API_DEV" "$FIRST"; git -C "$api" fetch -q origin
pairs "--pairs lists a landed prerequisite like any other"

# No remote to reach and no branch to look in: only the landed lookup needs either.
trio
rm -rf "$(bare_of api)" "$(bare_of web)"
for r in "$api" "$web"; do git -C "$r" remote set-head origin --delete; git -C "$r" for-each-ref --format='delete %(refname)' refs/remotes | git -C "$r" update-ref --stdin; done
pairs "--pairs with no remote and no remote branch"
same "no remote ref is left" "" "$(git -C "$api" for-each-ref refs/remotes)$(git -C "$web" for-each-ref refs/remotes)"
run "$FEATURE"; check "without the option that fails" "$MISSING" "$rc"

trio
perl -pi -e 's/^Spec: approved$/Spec: in progress/' "$(handoff "$app" "$FEATURE")/planning-handoff.md"
run "$FEATURE" --pairs; check "--pairs, not approved: exit" "$MISSING" "$rc"; contains "--pairs, not approved" "Spec" "$err"; lacks "--pairs, not approved: no row" "$TAB" "$out"

trio
item_in "$api" "$THIRD"
run "$FEATURE" --pairs; check "--pairs, no Needed by: exit" "$MISSING" "$rc"; contains "--pairs, no Needed by" "$THIRD" "$err"; lacks "--pairs, no Needed by: no row" "$TAB" "$out"

trio
git -C "$web" remote set-url origin "$(origin_url other)"
run "$FEATURE" --pairs; check "--pairs, another origin: exit" "$MISSING" "$rc"; contains "--pairs, another origin" web "$err"; lacks "--pairs, another origin: no row" "$TAB" "$out"

trio
printf 'Spec: approved\n\n## Build order\n\n- %s One\n' "$OTHER_ITEM" >"$(handoff "$app" "$FEATURE")/planning-handoff.md"
run "$FEATURE" --pairs; check "--pairs, no section" "$NO_SECTION" "$rc"; same "--pairs, no section: stdout" "" "$out"

trio
run --pairs; check "--pairs with no id" "$USAGE" "$rc"
run "$FEATURE" "$FIRST" --pairs; check "--pairs with two ids" "$USAGE" "$rc"
run ../x --pairs; check "--pairs with a bad id" "$USAGE" "$rc"
run -h; contains "-h names --pairs" "--pairs" "$out"

# --- parent-command: the open prerequisite comes first, and is no slice -------------------------------------------------------
readonly PARENT="$src/kit/bin/slices/parent-command"
parent() { out="$(cd "$app" && "$PARENT" "$FEATURE" 2>"$tmp/err" </dev/null)"; rc=$?; err="$(cat "$tmp/err")"; }
first_line() { printf 'First `%s` in %s, then #%s: the same command does both.' "$1" "$2" "$FEATURE"; }
readonly SHIP='`/approve-ship 40` builds the full scope of #40: all 2 slices, one change request that waits for your merge.'
readonly SLICE='Slice by slice instead: `/build 40 slice:41` builds the first slice, One.'
with_slices() {
  item_in "$app" "$FEATURE" "Size: L"
  printf "\\n## Build order\\n\\n- ${PLANNED_A} One\\n- ${PLANNED_B} Two\\n" >>"$(handoff "$app" "$FEATURE")/planning-handoff.md"
}

trio
prerequisite_plan "$app" "$FEATURE" "- $FIRST in api ($WHY)" "- $SECOND in web ($WHY)"
with_slices
parent; check "parent-command, open prerequisites: exit" "$OK" "$rc"
same "parent-command, open prerequisites: the first line" "$(first_line "$FIRST" api)" "$(head -n 1 <<<"$out")"
contains "parent-command: the ship line still counts two slices" "$SHIP" "$out"
contains "parent-command: the slice line stays" "$SLICE" "$out"
land_remote api "$TWO_API_DEV" "$FIRST"; git -C "$api" fetch -q origin
parent; same "parent-command names the first open one" "$(first_line "$SECOND" web)" "$(head -n 1 <<<"$out")"
land_remote web "$TWO_API_DEV" "$SECOND"; git -C "$web" fetch -q origin
parent; check "parent-command, all landed: exit" "$OK" "$rc"
same "parent-command, all landed: as without prerequisites" "$SHIP"$'\n'"$SLICE" "$out"

trio
prerequisite_plan "$app" "$FEATURE" "- $FIRST in api ($WHY)"
item_in "$app" "$FEATURE" "Size: M"
parent; check "parent-command, no slices: exit" "$OK" "$rc"
same "parent-command, no slices: the line still comes" "$(first_line "$FIRST" api)" "$(head -n 1 <<<"$out")"

[ "$fails" -eq 0 ] && echo "prerequisites: all tests pass"
exit "$fails"
