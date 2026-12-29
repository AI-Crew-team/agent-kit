#!/usr/bin/env bash
# kit/bin/landing/landed-refs N [REF]: exit 0 when a first-parent commit of REF (default the dev branch) has a `Refs:` trailer
# listing N; 1 when none does; 2 on bad input. Fixture repo and ids are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly ID_SQUASH=669
readonly ID_PAIR=700
readonly ID_PAIR_SECOND_NUMBER=12
readonly ID_PARTIAL=69
readonly ID_SUBJECT_MENTION=800
readonly ID_BODY_MENTION=801
readonly ID_BODY_REFS=802
readonly ID_LOWER_KEY=803
readonly ID_MERGE=900
readonly ID_SLICE=901
readonly BEHIND_COMMITS=3
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
lr="$src/kit/bin/landing/landed-refs"

repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
git init -q -b develop "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$repo/agent-kit.json"
g add -A; g commit -q -m first
commit() { g commit -q --allow-empty -m "$1"; }   # commit MESSAGE
run() { ( cd "${DIR:-$repo}" && "$lr" "$@" 2>&1 ); }

# A squash whose subject and body have no number, then the trailer.
commit $'The release scripts fix the defects\n\nBody text.\n\nRefs: #'"$ID_SQUASH"
commit $'Two items at once\n\nRefs: #'"$ID_PAIR"', ABC-'"$ID_PAIR_SECOND_NUMBER"
commit $'Mentions #'"$ID_SUBJECT_MENTION"' in the subject only'
commit $'Body mentions it\n\nSee #'"$ID_BODY_MENTION"' for context.'
commit $'Refs in the middle of the body\n\nRefs: #'"$ID_BODY_REFS"' is not a trailer here\nmore text after it'
commit $'Lower-case key\n\nrefs: #'"$ID_LOWER_KEY"

out="$(run "$ID_SQUASH")"; rc=$?; check "squash with Refs: #669" 0 "$rc"; contains "prints the subject" "The release scripts fix the defects" "$out"
out="$(run "#$ID_SQUASH")"; rc=$?; check "N given as #669" 0 "$rc"
out="$(run "$ID_PAIR")"; rc=$?; check "first of two ids" 0 "$rc"
out="$(run "ABC-$ID_PAIR_SECOND_NUMBER")"; rc=$?; check "second id, not numeric" 0 "$rc"
out="$(run "$ID_PARTIAL")"; rc=$?; check "69 is not 669" 1 "$rc"
out="$(run "$ID_PAIR_SECOND_NUMBER")"; rc=$?; check "12 is not ABC-12" 1 "$rc"
out="$(run "$ID_SUBJECT_MENTION")"; rc=$?; check "subject mention is not a landing" 1 "$rc"; contains "miss names the ref" "develop" "$out"
out="$(run "$ID_BODY_MENTION")"; rc=$?; check "body mention is not a landing" 1 "$rc"
out="$(run "$ID_BODY_REFS")"; rc=$?; check "Refs line inside the body is not a trailer" 1 "$rc"
out="$(run "$ID_LOWER_KEY")"; rc=$?; check "trailer key is case-insensitive in git" 0 "$rc"

# Ids are text, not numbers: an id that reads as the same number is another item.
readonly ID_DOT_SHORT=30.1
readonly ID_DOT_LONG=30.10
readonly ID_DOT_SHORT_ASKED=31.1
readonly ID_DOT_LONG_LANDED=31.10
readonly ID_PLAIN=1
readonly ID_PADDED=01
readonly ID_PLAIN_ASKED=02
readonly ID_PLAIN_LANDED=2
txt="$tmp/text-ids"
x() { git -C "$txt" "$@"; }
git init -q -b develop "$txt"
x config user.email t@example.com; x config user.name t; x config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$txt/agent-kit.json"
x add -A; x commit -q -m first
for id in "$ID_DOT_SHORT" "$ID_DOT_LONG_LANDED" "$ID_PADDED" "$ID_PLAIN_LANDED"; do
  x commit -q --allow-empty -m "feat: item $id" -m "Refs: #$id"
done
xrun() { ( cd "$txt" && "$lr" "$@" 2>&1 ); }
for id in "$ID_DOT_SHORT" "$ID_DOT_LONG_LANDED" "$ID_PADDED" "$ID_PLAIN_LANDED"; do
  out="$(xrun "$id")"; rc=$?; check "the exact id $id is found" 0 "$rc"
done
out="$(xrun "$ID_DOT_LONG")"; rc=$?; check "30.10 is not 30.1" 1 "$rc"
out="$(xrun "$ID_DOT_SHORT_ASKED")"; rc=$?; check "31.1 is not 31.10" 1 "$rc"
out="$(xrun "$ID_PLAIN")"; rc=$?; check "1 is not 01" 1 "$rc"
out="$(xrun "$ID_PLAIN_ASKED")"; rc=$?; check "02 is not 2" 1 "$rc"
# The same for a trailer that lists the id with no `#`.
readonly BARE_DOT_SHORT=40.1
readonly BARE_DOT_LONG=40.10
readonly BARE_DOT_SHORT_ASKED=41.1
readonly BARE_DOT_LONG_LANDED=41.10
readonly BARE_PLAIN=3
readonly BARE_PADDED=03
readonly BARE_PLAIN_ASKED=04
readonly BARE_PLAIN_LANDED=4
for id in "$BARE_DOT_SHORT" "$BARE_DOT_LONG_LANDED" "$BARE_PADDED" "$BARE_PLAIN_LANDED"; do
  x commit -q --allow-empty -m "feat: item $id" -m "Refs: $id"
  out="$(xrun "$id")"; rc=$?; check "the exact bare id $id is found" 0 "$rc"
done
out="$(xrun "$BARE_DOT_LONG")"; rc=$?; check "bare: 40.10 is not 40.1" 1 "$rc"
out="$(xrun "$BARE_DOT_SHORT_ASKED")"; rc=$?; check "bare: 41.1 is not 41.10" 1 "$rc"
out="$(xrun "$BARE_PLAIN")"; rc=$?; check "bare: 3 is not 03" 1 "$rc"
out="$(xrun "$BARE_PLAIN_ASKED")"; rc=$?; check "bare: 04 is not 4" 1 "$rc"

# Only first-parent history: a commit inside a merged side branch does not count; the merge commit does.
g checkout -q -b feature/900-x; commit $'Slice work\n\nRefs: #'"$ID_SLICE"; g checkout -q develop
g merge -q --no-ff -m "Merge feature/900-x" -m "Refs: #$ID_MERGE" feature/900-x
out="$(run "$ID_MERGE")"; rc=$?; check "the landing merge" 0 "$rc"
out="$(run "$ID_SLICE")"; rc=$?; check "a slice commit inside the merge" 1 "$rc"

# REF: a remote-tracking ref after a fetch; the local dev branch by default.
g update-ref refs/remotes/origin/develop HEAD~$BEHIND_COMMITS
out="$(run "$ID_MERGE" origin/develop)"; rc=$?; check "origin/develop behind: not landed there" 1 "$rc"
out="$(run "$ID_SQUASH" origin/develop)"; rc=$?; check "origin/develop has $ID_SQUASH" 0 "$rc"
out="$(cd "$repo" && AGENT_KIT_PROJECT="$tmp/none.json" "$lr" "$ID_SQUASH" 2>&1)"; rc=$?; check "adapter in the repo still read" 0 "$rc"
printf '{}\n' >"$tmp/empty.json"
out="$(cd "$repo" && AGENT_KIT_PROJECT="$tmp/empty.json" "$lr" "$ID_SQUASH" 2>&1)"; rc=$?; check "no dev key: main, which is missing" "$EXIT_USAGE" "$rc"

# After a release: the squash commits sit on the second-parent side of the release merge on the production branch, the
# remote dev branch is gone and the local branches are stale.
readonly ID_REL=751
readonly ID_REL_LATE=752
readonly ID_REL_NONE=999
readonly ID_REL_FEATURE=753
readonly REL_SECOND_PARENT=origin/main^2
rel="$tmp/rel"
r() { git -C "$rel" "$@"; }
git init -q -b develop "$rel"
r config user.email t@example.com; r config user.name t; r config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$rel/agent-kit.json"
r add -A; r commit -q -m first
base="$(r rev-parse HEAD)"
r branch main
rcommit() { r commit -q --allow-empty -m "$1"; }
rcommit $'feat: first release item\n\nBody.\n\nRefs: #'"$ID_REL"
r checkout -q -b feature/753-x; rcommit $'Slice work\n\nRefs: #'"$ID_REL_FEATURE"; r checkout -q develop
r merge -q --no-ff -m "Merge feature/753-x" feature/753-x
r update-ref refs/remotes/origin/develop develop
relrun() { ( cd "$rel" && "$lr" "$@" 2>&1 ); }
out="$(relrun "$ID_REL")"; rc=$?; check "before the release: found on origin/develop" 0 "$rc"; contains "names origin/develop" "origin/develop" "$out"
r checkout -q main; r merge -q --no-ff -m "chore(release): one" develop
r update-ref refs/remotes/origin/main main
r update-ref -d refs/remotes/origin/develop
r update-ref refs/heads/develop "$base"; r update-ref refs/heads/main "$base"; r checkout -q develop
out="$(relrun "$ID_REL")"; rc=$?; check "after the release: found through the release merge" 0 "$rc"
contains "names the commit" "feat: first release item" "$out"; contains "names origin/main as the holder" "origin/main" "$out"
out="$(relrun "$ID_REL" origin/main)"; rc=$?; check "explicit origin/main, the production branch" 0 "$rc"
out="$(relrun "$ID_REL" develop)"; rc=$?; check "explicit stale local develop alone" 1 "$rc"
out="$(relrun "$ID_REL_NONE")"; rc=$?; check "no trailer anywhere" 1 "$rc"; contains "names every ref searched" "origin/main" "$out"
out="$(relrun "$ID_REL_FEATURE")"; rc=$?; check "a feature commit under a feature merge on the dev line stays hidden" 1 "$rc"
r update-ref refs/remotes/origin/develop "$(r rev-parse "$REL_SECOND_PARENT")"
out="$(relrun "$ID_REL")"; check "origin/develop wins when it holds the item" 0 "$?"; contains "names origin/develop again" "origin/develop" "$out"
r update-ref -d refs/remotes/origin/develop
rcommit $'feat: second\n\nRefs: #'"$ID_REL_LATE"
out="$(relrun "$ID_REL_LATE")"; rc=$?; check "landed on the local dev branch, not released" 0 "$rc"; contains "names the local branch" "(on develop)" "$out"
out="$(relrun --oldest "$ID_REL")"; rc=$?; check "--oldest" 0 "$rc"; contains "--oldest prints the commit" "feat: first release item" "$out"
out="$(relrun --later "$ID_REL" origin/main)"; rc=$?; check "--later" 0 "$rc"
check "--later lists the commits after the landing on the line, oldest first" "$(r rev-parse "$REL_SECOND_PARENT")"$'\n'"$(r rev-parse origin/main)" "$out"
out="$(relrun --oldest --later "$ID_REL")"; rc=$?; check "--oldest and --later together" "$EXIT_USAGE" "$rc"
# release-items agrees: the released item is on origin/main, the unreleased one is what dev holds ahead of it.
rm="$(cd "$rel" && "$src/kit/bin/landing/release-items" --dev develop --prod origin/main 2>&1)"
check "release-items lists the unreleased item only" "$ID_REL_LATE (no handoff folder)" "$rm"

# The default search reads every default ref: the landing is the newest hit, not the first ref that holds the item.
readonly ID_RELAND=5
readonly ID_DIVERGED=6
readonly ID_STALE=7
readonly EARLY_DATE="2020-01-01T00:00:00 +0000"
readonly LATE_DATE="2020-02-01T00:00:00 +0000"
two="$tmp/two"
t() { git -C "$two" "$@"; }
git init -q -b develop "$two"
t config user.email t@example.com; t config user.name t; t config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$two/agent-kit.json"
t add -A; t commit -q -m first
tcommit() { t commit -q --allow-empty -m "$1"; }
tdated() { GIT_AUTHOR_DATE="$2" GIT_COMMITTER_DATE="$2" t commit -q --allow-empty -m "$1"; }
tcommit $'feat: first landing\n\nRefs: #'"$ID_RELAND"
l1="$(t rev-parse HEAD)"
t update-ref refs/remotes/origin/develop HEAD
tcommit $'fix: re-landing\n\nRefs: #'"$ID_RELAND"
l2="$(t rev-parse HEAD)"
tw() { ( cd "$two" && "$lr" "$@" 2>&1 ); }
out="$(tw "$ID_RELAND")"; rc=$?; check "an unpushed newer landing wins over origin/develop" 0 "$rc"
contains "newest hit is the local landing" "fix: re-landing (on develop)" "$out"
out="$(tw --oldest "$ID_RELAND")"; contains "--oldest is the first landing, on the first ref that holds it" "feat: first landing (on origin/develop)" "$out"
out="$(tw --later "$ID_RELAND")"; check "--later lists the commit after the oldest" "$l2" "$out"
# Diverged lines: the later committer date wins.
t checkout -q -b other "$l1"; tdated $'feat: diverged remote\n\nRefs: #'"$ID_DIVERGED" "$LATE_DATE"; t update-ref refs/remotes/origin/develop HEAD
t checkout -q develop; tdated $'feat: diverged local\n\nRefs: #'"$ID_DIVERGED" "$EARLY_DATE"
out="$(tw "$ID_DIVERGED")"; contains "diverged lines: the later committer date wins" "feat: diverged remote (on origin/develop)" "$out"
out="$(tw --oldest "$ID_DIVERGED")"; contains "diverged lines: --oldest takes the earlier date" "feat: diverged local (on develop)" "$out"
# A stale local dev branch holds the landing, origin/develop a fix after it: --later reads that line too.
stale="$tmp/stale"
s() { git -C "$stale" "$@"; }
git init -q -b develop "$stale"
s config user.email t@example.com; s config user.name t; s config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$stale/agent-kit.json"
s add -A; s commit -q -m first
s commit -q --allow-empty -m $'feat: landed\n\nRefs: #'"$ID_STALE"
s commit -q --allow-empty -m "fix: after the landing"; fix="$(s rev-parse HEAD)"
s update-ref refs/remotes/origin/develop HEAD; s reset -q --hard HEAD~1
out="$(cd "$stale" && "$lr" --later "$ID_STALE" 2>&1)"; check "--later reads the newer origin/develop line" "$fix" "$out"
out="$(cd "$stale" && "$lr" --later "$ID_STALE" develop 2>&1)"; check "--later with REF reads that ref alone" "" "$out"

# A squash landing behind a merge commit (a host that merges with a merge commit on top of the squash): the dev line holds only
# the merge; the squash commit with the `Refs:` trailer is its second parent. It counts as a landing only when it is the one
# commit the merge brought in and its subject ends with the task id suffix of the kit's landing rule.
readonly ID_MG_FOUND=21
readonly ID_MG_OLDER=22
readonly ID_MG_BETWEEN=26
readonly ID_MG_PLAN=11
readonly ID_MG_SEVERAL=27
readonly ID_MG_OTHER_SUBJECT=28
readonly ID_MG_OTHER_TRAILER=29
readonly KEY_MG=ENG-42
readonly KEY_MG_SLICE=ENG-42.2
readonly ID_MG_SLICE=12.1
readonly ID_MG_PARENT=12
readonly ID_MG_FIX=31
readonly ID_MG_REL=41
readonly ID_MG_REL_PLAN=43
readonly SHORT_SHA_LENGTH=12
readonly MCUT_FIXED_ARGS=2
mg="$tmp/mg"
m() { git -C "$mg" "$@"; }
mkmg() {   # mkmg DIR: a repo whose dev branch is develop and whose production branch is main; sets mg
  mg="$1"; git init -q -b develop "$mg"
  m config user.email t@example.com; m config user.name t; m config commit.gpgsign false
  printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$mg/agent-kit.json"
  m add -A; m commit -q -m first
}
mcut() {   # mcut NAME BASE MESSAGE...: branch NAME from BASE with one empty commit for each MESSAGE; back on develop
  local name="$1" base="$2" msg; shift "$MCUT_FIXED_ARGS"
  m checkout -q -b "$name" "$base"
  for msg in "$@"; do m commit -q --allow-empty -m "$msg"; done
  m checkout -q develop
}
mmerge() { m merge -q --no-ff -m "Merge branch '$1' into 'develop'" "$1"; }   # mmerge NAME: the host's merge commit, no trailer
mrun() { ( cd "$mg" && "$lr" "$@" 2>&1 ); }
mkmg "$tmp/mg"
mcut chore/21-x develop $'feat: add x (#'"$ID_MG_FOUND"$')\n\nBody.\n\nRefs: #'"$ID_MG_FOUND"; mmerge chore/21-x
sq21="$(m rev-parse chore/21-x)"
out="$(mrun "$ID_MG_FOUND")"; rc=$?; check "a squash behind a merge commit is found" 0 "$rc"
contains "it prints the squash subject" "feat: add x (#$ID_MG_FOUND)" "$out"
contains "it prints the squash sha, not the merge's" "${sq21:0:$SHORT_SHA_LENGTH}" "$out"
out="$(mrun "$ID_MG_FOUND" develop)"; rc=$?; check "the same with REF given by hand" 0 "$rc"
# The branch started before another landing: its parent is older than the first parent of the merge.
mcut chore/22-x develop $'feat: older start (#'"$ID_MG_OLDER"$')\n\nRefs: #'"$ID_MG_OLDER"
mcut chore/26-x develop $'feat: lands in between (#'"$ID_MG_BETWEEN"$')\n\nRefs: #'"$ID_MG_BETWEEN"; mmerge chore/26-x
mmerge chore/22-x
out="$(mrun "$ID_MG_OLDER")"; rc=$?; check "the squash's parent is older than the first parent" 0 "$rc"
out="$(mrun "$ID_MG_BETWEEN")"; rc=$?; check "the landing in between is found too" 0 "$rc"
# Not landings: a plan-only commit without the suffix, several commits, a suffix that names another id.
mcut chore/11-x develop $'docs(spec): plan instant updates\n\nRefs: '"$ID_MG_PLAN"; mmerge chore/11-x
out="$(mrun "$ID_MG_PLAN")"; rc=$?; check "a plan-only commit without the suffix is not a landing" 1 "$rc"
mcut chore/27-x develop $'feat: first part (#'"$ID_MG_SEVERAL"$')\n\nRefs: #'"$ID_MG_SEVERAL" $'feat: second part (#'"$ID_MG_SEVERAL"$')\n\nRefs: #'"$ID_MG_SEVERAL"; mmerge chore/27-x
out="$(mrun "$ID_MG_SEVERAL")"; rc=$?; check "a branch of several commits is not a landing, each with suffix and Refs" 1 "$rc"
mcut chore/28-x develop $'feat: names another id (#'"$ID_MG_OTHER_SUBJECT"$')\n\nRefs: #'"$ID_MG_OTHER_TRAILER"; mmerge chore/28-x
out="$(mrun "$ID_MG_OTHER_TRAILER")"; rc=$?; check "a suffix that names another id than the trailer is not a landing" 1 "$rc"
out="$(mrun "$ID_MG_OTHER_SUBJECT")"; rc=$?; check "the id only in the suffix is not a landing either" 1 "$rc"
# Keys that are not digits, and slices that carry their parent's id in the suffix.
mcut chore/eng-42-x develop $'fix: reject empty names ('"$KEY_MG"$')\n\nRefs: '"$KEY_MG"; mmerge chore/eng-42-x
out="$(mrun "$KEY_MG")"; rc=$?; check "a key like ENG-42 with its suffix" 0 "$rc"
mcut chore/12-slice develop $'feat: slice of twelve (#'"$ID_MG_PARENT"$')\n\nRefs: '"$ID_MG_SLICE"; mmerge chore/12-slice
out="$(mrun "$ID_MG_SLICE")"; rc=$?; check "a slice 12.1 whose suffix carries #12" 0 "$rc"
mcut chore/eng-42-2 develop $'fix: slice of the key ('"$KEY_MG"$')\n\nRefs: '"$KEY_MG_SLICE"; mmerge chore/eng-42-2
out="$(mrun "$KEY_MG_SLICE")"; rc=$?; check "a slice ENG-42.2 whose suffix carries ENG-42" 0 "$rc"
# --later never lists the landing's own merge.
mkmg "$tmp/mglater"
mcut chore/31-x develop $'feat: add y (#'"$ID_MG_FIX"$')\n\nRefs: #'"$ID_MG_FIX"; mmerge chore/31-x
out="$(mrun --later "$ID_MG_FIX")"; rc=$?; check "--later right after the landing" 0 "$rc"; check "--later prints nothing after a landing at the tip" "" "$out"
m commit -q --allow-empty -m "fix: after the landing"; fix_sha="$(m rev-parse HEAD)"
out="$(mrun --later "$ID_MG_FIX")"; check "--later lists the fix and not the landing's own merge" "$fix_sha" "$out"
out="$(mrun --oldest "$ID_MG_FIX")"; contains "--oldest prints the squash commit" "feat: add y (#$ID_MG_FIX)" "$out"
# After a release: the dev branch is stale and gone, the squash sits behind a merge on the release merge's second-parent side.
mkmg "$tmp/mgrel"
m_base="$(m rev-parse HEAD)"; m branch main
mcut chore/41-x develop $'feat: released item (#'"$ID_MG_REL"$')\n\nRefs: #'"$ID_MG_REL"; mmerge chore/41-x
mcut chore/43-x develop $'docs(spec): plan only\n\nRefs: '"$ID_MG_REL_PLAN"; mmerge chore/43-x
m checkout -q main; m merge -q --no-ff -m "chore(release): one" develop; m update-ref refs/remotes/origin/main main
m update-ref refs/heads/develop "$m_base"; m update-ref refs/heads/main "$m_base"; m checkout -q develop
out="$(mrun "$ID_MG_REL")"; rc=$?; check "after the release: found behind the merge on production" 0 "$rc"
contains "names the squash subject" "feat: released item (#$ID_MG_REL)" "$out"; contains "names origin/main as the holder" "origin/main" "$out"
out="$(mrun "$ID_MG_REL" origin/main)"; rc=$?; check "after the release: REF origin/main" 0 "$rc"
out="$(mrun "$ID_MG_REL_PLAN")"; rc=$?; check "after the release: a plan-only commit is still not a landing" 1 "$rc"

# Bad input.
out="$(run)"; rc=$?; check "no arguments" "$EXIT_USAGE" "$rc"
out="$(run 'a b')"; rc=$?; check "id with a space" "$EXIT_USAGE" "$rc"
out="$(run ../x)"; rc=$?; check "id with a slash" "$EXIT_USAGE" "$rc"
out="$(run "$ID_SQUASH" nosuchref)"; rc=$?; check "REF not a commit" "$EXIT_USAGE" "$rc"
out="$(run "$ID_SQUASH" develop extra)"; rc=$?; check "three arguments" "$EXIT_USAGE" "$rc"
out="$(DIR="$tmp" run "$ID_SQUASH")"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/landing/landed-refs [--oldest | --later] N [REF]" "$out"

[ "$fails" = 0 ] && echo "landed-refs: all tests pass"
exit "$fails"
