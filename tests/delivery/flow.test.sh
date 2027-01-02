#!/usr/bin/env bash
# The whole delivery flow on a throwaway profile: install the kit, then drive a dummy project (develop and
# main, a remote) through the gate scripts by the profile's kit-bin links, the way the stage skills call them:
# spec-approved, mutation-gate (survivor, then an exclusion at the item folder), playtest-handoff, playtest-verdict
# (pass, pass after a merge from develop, refuse after a later commit; the handoff also stays current after that merge), touched-features on the default base, and the
# owner-accepted verdict and the rule that every item goes through /playtest, then the moments through
# tracker-moment on the default file tracker, the release list from git through release-items, and the archive: the item ends
# under shipped/. Never touches a real profile or HOME.
source "$(dirname "$0")/../lib/lib.sh"
readonly ITEM_A=42
readonly ITEM_B=43
readonly SHIFT_LABEL_AND_WANT=2
readonly SURVIVOR_LINE=2
readonly LATE_CONST_VALUE=3
readonly UNTRIED_DONE_WHEN=3
readonly STEP_QUICK_LOOK=2
readonly STEP_HANDS_ON=3
readonly OUTPUT_CHARS=300
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
prof="$tmp/profile"; mkdir -p "$prof"
kb="$prof/kit-bin"

have() { [ -e "$2" ] || { echo "  $1: $2 is missing"; fails=$((fails+1)); }; }
readonly NO_ID_SUBJECT="other work"   # the one commit on develop with no Refs trailer
last_out=""
expect() {   # expect LABEL WANT_RC CMD...   (output kept in last_out)
  local label="$1" want="$2" rc; shift "$SHIFT_LABEL_AND_WANT"
  last_out="$("$@" 2>&1)"; rc=$?
  check "$label" "$want" "$rc"
  [ "$rc" = "$want" ] || echo "    output: $(head -c "$OUTPUT_CHARS" <<<"$last_out")"
  return 0
}

# --- the install ----------------------------------------------------------------------------------------------------
"$src/kit/bin/install" --profile "$prof" --no-brain >"$tmp/install.log" 2>&1; rc=$?
check "install into a throwaway profile" 0 "$rc"
[ "$rc" = 0 ] || { cat "$tmp/install.log"; exit 1; }
for s in planning build playtest release interview; do have "skill $s" "$prof/skills/$s/SKILL.md"; done
[ ! -e "$prof/skills/ama" ] || { echo "  ama is still linked"; fails=$((fails+1)); }
for a in mutation-judge manual-tester reviewer test-author; do have "agent $a" "$prof/agents/$a.md"; done
jq -e '.permissions.deny | index("mcp__playwright__browser_run_code_unsafe")' "$prof/settings.json" >/dev/null \
  || { echo "  the unsafe Playwright tool is not denied"; fails=$((fails+1)); }
for t in spec-approved playtest-handoff playtest-verdict mutation-gate touched-features untested-exits handoff-archive tracker-moment release-items; do
  p=("$kb"/*/"$t"); [ -x "${p[0]}" ] || { echo "  kit-bin/$t is not executable"; fails=$((fails+1)); }
done
# The old names are gone. No shim in kit-bin, no alias skill in the profile; the new scripts stay.
[ -x "$kb/gates/build-ended" ] || { echo "  kit-bin/gates/build-ended is not executable"; fails=$((fails+1)); }
for t in final-cut-verdict final-cut-handoff implement-ended; do
  [ ! -e "$kb/$t" ] || { echo "  kit-bin/$t is still installed (part 5 removes the shim)"; fails=$((fails+1)); }
done
for s in storyboard implement final-cut; do
  [ ! -e "$prof/skills/$s" ] || { echo "  skills/$s is still installed (part 5 removes the alias skill)"; fails=$((fails+1)); }
done

# --- the dummy app: develop and main, a remote ---------------------------------------------------------------------
origin="$tmp/origin.git"; app="$tmp/app"
git init -q --bare "$origin"; git init -q -b main "$app"
cd "$app" || { echo "  cannot enter the dummy app"; exit 1; }
git config user.email t@example.test; git config user.name t; git config commit.gpgsign false
cat >agent-kit.json <<'J'
{
  "environments": { "dev": { "branch": "develop" }, "prod": { "branch": "main" } },
  "mutation": { "tool": "cp \"$FIX\" \"$MUTATION_REPORT\"", "reader": "stryker", "test": "true" } }
J
# The file tracker, written through the moments map (every moment moves the item to a status of its statuses list).
tr="$src/kit/templates/project/trackers/file.sh"
jq --arg t "bash $tr" '.tracker = {name: "file", writes: "auto", moments: {
  "planning-started": ($t + " move <N> in-progress"), "spec-approved": null, "build-started": ($t + " move <N> in-progress"),
  "build-finished": ($t + " move <N> review"), "landed": ($t + " move <N> merged"),
  "release-checked": null, "released": ($t + " move <N> done --close"),
  "sent-back": ($t + " move <N> in-progress")}}' agent-kit.json >agent-kit.tmp && mv agent-kit.tmp agent-kit.json
printf 'private/\n' >.gitignore
mkdir src; printf 'export const a = 1\n' >src/a.ts
vf=".claude/skills/verify-app/features"; mkdir -p "$vf"
printf -- '---\nchannel: script\npaths:\n  - src/a.ts\n---\n# A\n' >"$vf/a.md"
printf -- '---\nchannel: script\npaths:\n  - other.txt\n---\n# Other\n' >"$vf/other.md"
git add -A; git commit -qm init; git remote add origin "$origin"; git push -q origin main
git checkout -qb develop; git push -q origin develop
h="private/features/42-dummy"; mkdir -p "$h"

# --- stage 2 gate: the spec must be approved -------------------------------------------------------------------------
expect "spec-approved: no handoff yet" 1 "$kb/gates/spec-approved" "$ITEM_A"
echo "Spec: in progress" >"$h/planning-handoff.md"; expect "spec-approved: in progress" 1 "$kb/gates/spec-approved" "$ITEM_A"
echo "Spec: approved" >"$h/planning-handoff.md"; expect "spec-approved: approved" 0 "$kb/gates/spec-approved" "$ITEM_A"

# --- a slice on the integration branch ---------------------------------------------------------------------------------
git checkout -qb feature/42-dummy
printf 'export const a = 1\nexport const b = (x: number) => x > 0\n' >src/a.ts; git commit -qam "slice 1"
head1="$(git rev-parse HEAD)"

# --- mutation gate: a survivor on line 2, then an exclusion at the item folder. No --base: the default is
# origin/<environments.dev.branch>. -----------------------------------------------------------------------------------------
cat >"$tmp/stryker.json" <<'J'
{"schemaVersion":"1","thresholds":{"high":80,"low":60},"files":{"src/a.ts":{"language":"typescript","source":"","mutants":[
 {"id":"1","mutatorName":"EqualityOperator","replacement":"x >= 0","status":"Survived","location":{"start":{"line":2,"column":30},"end":{"line":2,"column":35}}},
 {"id":"2","mutatorName":"BooleanLiteral","replacement":"false","status":"Killed","location":{"start":{"line":2,"column":30},"end":{"line":2,"column":35}}}]}}}
J
export FIX="$tmp/stryker.json"
expect "mutation-gate: a survivor blocks" 1 "$kb/gates/mutation-gate" --handoff "$h"
contains "mutation-gate: names the survivor" "src/a.ts:$SURVIVOR_LINE" "$last_out"
echo "- src/a.ts:2 EqualityOperator: x is never 0 here" >"$h/mutation-exclusions.md"
expect "mutation-gate: the exclusion at the item folder passes" 0 "$kb/gates/mutation-gate" --handoff "$h"
[ -z "$(git status --porcelain)" ] || { echo "  the gate dirtied the worktree"; fails=$((fails+1)); }

# --- the project's default is off, and an item whose item.md says `Mutation: on` is gated all the same ---------
offcfg="$tmp/agent-kit-off.json"; jq '.mutation.enabled = false' agent-kit.json >"$offcfg"
h2="private/features/44-gated"; mkdir -p "$h2"
expect "mutation off by default: an item with no line is not gated" 0 env AGENT_KIT_PROJECT="$offcfg" "$kb/gates/mutation-gate" --handoff "$h2"
contains "mutation off by default: says so" "Mutation gate: off (mutation.enabled is false in agent-kit.json)" "$last_out"
printf 'Mutation: on (owner, /build, 2026-12-11)\n' >"$h2/item.md"
expect "mutation off by default: the item with Mutation: on is gated" 1 env AGENT_KIT_PROJECT="$offcfg" "$kb/gates/mutation-gate" --handoff "$h2"
contains "mutation off by default, item on: names the survivor" "src/a.ts:$SURVIVOR_LINE" "$last_out"
[ -z "$(git status --porcelain)" ] || { echo "  the gate dirtied the worktree"; fails=$((fails+1)); }

# --- playtest handoff and verdict -------------------------------------------------------------------------------------
for f in brief tests mutation; do echo x >"$h/$f.md"; done
printf 'Door candidates: none\nDoor: two-way\nVerdict: merge\n' >"$h/review-1.md"
printf 'Door: two-way (playtest, 2026-12-14)\n' >"$h/item.md"
cat >"$h/playtest-handoff.md" <<HANDOFF
Integration branch: feature/42-dummy
Head: $head1
Manual check: browser
Files: \`$h/brief.md\` \`$h/tests.md\` \`$h/review-1.md\` \`$h/mutation.md\`
HANDOFF
expect "playtest-handoff: complete" 0 "$kb/gates/playtest-handoff" "$ITEM_A"
printf 'Summary\n\nHead: %s\nVerdict: ready\n' "$head1" >"$h/playtest.md"
expect "playtest-verdict: ready on the verdict head" 0 "$kb/gates/playtest-verdict" "$h/playtest.md"

# develop moves on; bringing it in after the verdict is allowed
git checkout -q develop; printf 'x\n' >other.txt; git add other.txt; git commit -qm "$NO_ID_SUBJECT"; git push -q origin develop
git checkout -q feature/42-dummy; git merge -q --no-edit develop
expect "playtest-verdict: still ready after a merge from develop" 0 "$kb/gates/playtest-verdict" "$h/playtest.md"
expect "playtest-handoff: Head plus a merge from develop is still current" 0 "$kb/gates/playtest-handoff" "$ITEM_A"

# the default base is origin/develop: what develop brought in is not part of this change
expect "touched-features: default base" 0 "$kb/gates/touched-features"
contains "touched-features: the feature on the slice's file" "$vf/a.md" "$last_out"
lacks "touched-features: a file only develop changed is not the change" "other.md" "$last_out"

# a new commit after the verdict is refused
printf 'export const c = %s\n' "$LATE_CONST_VALUE" >>src/a.ts; git commit -qam "late change"
expect "playtest-verdict: a later commit is refused" 1 "$kb/gates/playtest-verdict" "$h/playtest.md"
expect "playtest-handoff: own work after the merge makes the handoff stale" 1 "$kb/gates/playtest-handoff" "$ITEM_A"
printf 'Summary\n\nHead: %s\nVerdict: not ready\n' "$(git rev-parse HEAD)" >"$h/playtest.md"
expect "playtest-verdict: not ready is refused" 1 "$kb/gates/playtest-verdict" "$h/playtest.md"

# --- the owner accepts a named line in /playtest: ready (owner accepted: <reason>) passes for that head only -------
printf 'Summary\n\nHead: %s\nVerdict: ready (owner accepted: Done when %s untried, no staging data)\n' "$(git rev-parse HEAD)" "$UNTRIED_DONE_WHEN" >"$h/playtest.md"
expect "playtest-verdict: owner-accepted verdict" 0 "$kb/gates/playtest-verdict" "$h/playtest.md"
printf 'x\n' >late.txt; git add late.txt; git commit -qm "after the owner's word"
expect "playtest-verdict: an owner-accepted verdict does not cover a later commit" 1 "$kb/gates/playtest-verdict" "$h/playtest.md"

# --- no item skips /playtest: only /playtest writes playtest.md, XS and S too ---------------------------------------
for f in "$src/kit/skills/build/SKILL.md" "$src/kit/docs/stages.md" "$src/kit/docs/project-adapter.md"; do
  if /usr/bin/grep -qiE 'without a playtest|skip `?/playtest' "$f"; then echo "  $f: an item still skips /playtest"; fails=$((fails+1)); fi
done
fc="$src/kit/skills/playtest/SKILL.md"
s2="$(/usr/bin/grep -n "^${STEP_QUICK_LOOK}[.] [*][*]Quick look and change request" "$fc" | cut -d: -f1)"; s3="$(/usr/bin/grep -n "^${STEP_HANDS_ON}[.] [*][*]Hands-on check" "$fc" | cut -d: -f1)"
oi="$(/usr/bin/grep -n 'code_host.open_item' "$fc" | head -n 1 | cut -d: -f1)"
{ [ -n "$s2" ] && [ -n "$s3" ] && [ -n "$oi" ] && [ "$oi" -ge "$s2" ] && [ "$oi" -lt "$s3" ]; } ||
  { echo "  playtest: code_host.open_item does not run in step 2, before the hands-on check"; fails=$((fails+1)); }
/usr/bin/grep -q 'kit-bin/host/open-request' "$fc" || { echo "  playtest: step 2 does not open the request with open-request"; fails=$((fails+1)); }
/usr/bin/grep -q 'never write `playtest.md`' "$src/kit/skills/build/SKILL.md" || { echo "  build: does not forbid writing playtest.md"; fails=$((fails+1)); }

# --- the moments on the file tracker, the release list from git, then the archive ------------------------------------
# listed LABEL: release-items with its streams apart: the list, which holds only items, in last_out, the warnings in last_err
last_err=""
listed() {
  local rc
  last_out="$("$kb/landing/release-items" 2>"$tmp/release-items.err")"; rc=$?
  last_err="$(cat "$tmp/release-items.err")"
  check "$1" 0 "$rc"
  [ "$rc" = 0 ] || echo "    output: $(head -c "$OUTPUT_CHARS" <<<"$last_err")"
  return 0
}
# warned LABEL: the one warning is the commit on develop that has no item id
warned() {
  local want
  want="release-items: no item id: $(git log --format=%h --grep="^$NO_ID_SUBJECT\$" origin/develop) $NO_ID_SUBJECT"
  [ "$last_err" = "$want" ] || { echo "  $1: warned '$(tr '\n' '|' <<<"$last_err")', want '$want'"; fails=$((fails+1)); }
}
# status_now ID: the last status line of the item in the file tracker's status.md
status_now() { awk -v id="$1" '$1 == id { s = $2 } END { print s }' private/tracker/status.md 2>/dev/null; }
mkdir -p private/tracker/items
printf 'Dummy\n' >private/tracker/items/42.md; printf 'Other\n' >private/tracker/items/43.md
printf 'Title: Dummy\nSize: M (owner, 2026-12-11)\nDoor: two-way (playtest, 2026-12-14)\n' >"$h/item.md"
expect "tracker-moment: planning-started" 0 "$kb/stages/tracker-moment" planning-started "$ITEM_A"
[ "$(status_now "$ITEM_A")" = in-progress ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after planning-started, want in-progress"; fails=$((fails+1)); }
expect "tracker-moment: build-started" 0 "$kb/stages/tracker-moment" build-started "$ITEM_A" "$ITEM_B"
contains "tracker-moment: ran for 42" "ran: bash $tr move 42 in-progress" "$last_out"
contains "tracker-moment: ran for 43" "ran: bash $tr move 43 in-progress" "$last_out"
[ "$(status_now "$ITEM_A")" = in-progress ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after build-started, want in-progress"; fails=$((fails+1)); }
expect "tracker-moment: build-finished" 0 "$kb/stages/tracker-moment" build-finished "$ITEM_A" "$ITEM_B"
[ "$(status_now "$ITEM_A")" = review ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after build-finished, want review"; fails=$((fails+1)); }
expect "tracker-moment: spec-approved is null" 0 "$kb/stages/tracker-moment" spec-approved "$ITEM_A"
[ "$last_out" = nothing ] || { echo "  tracker-moment: spec-approved printed '$last_out', want nothing"; fails=$((fails+1)); }
[ "$(status_now "$ITEM_A")" = review ] || { echo "  tracker-moment: a null moment changed the status to '$(status_now "$ITEM_A")'"; fails=$((fails+1)); }
listed "release-items: nothing has landed"
warned "release-items: nothing has landed"
[ -z "$last_out" ] || { echo "  release-items: before the landing it printed: $last_out"; fails=$((fails+1)); }

# the verdict for the head that lands, then the squash commit on develop the land command makes: a trailer `Refs: #N`
printf 'Summary\n\nHead: %s\nVerdict: ready\n' "$(git rev-parse HEAD)" >"$h/playtest.md"
expect "playtest-verdict: ready on the head that lands" 0 "$kb/gates/playtest-verdict" "$h/playtest.md"
git checkout -q develop
git merge -q --squash feature/42-dummy; git commit -q -m "feat: add the dummy" -m "The dummy exists." -m "Refs: #42"
git commit -q --allow-empty -m "Merge feature/43-other into develop (item $ITEM_B)" -m "Refs: #$ITEM_B"
git push -q origin develop
expect "landed-refs: $ITEM_A landed" 0 "$kb/landing/landed-refs" "$ITEM_A"
expect "tracker-moment: landed" 0 "$kb/stages/tracker-moment" landed "$ITEM_A" "$ITEM_B"
[ "$(status_now "$ITEM_A")" = merged ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after landed, want merged"; fails=$((fails+1)); }
# what ships: read from git (the defaults are origin/develop and origin/main), titles from item.md, in landing order
listed "release-items: two items landed"
warned "release-items: two items landed"
[ "$last_out" = "$(printf '%s Dummy\n%s (no handoff folder)' "$ITEM_A" "$ITEM_B")" ] || { echo "  release-items: got '$(tr '\n' '|' <<<"$last_out")', want '$ITEM_A Dummy|$ITEM_B (no handoff folder)'"; fails=$((fails+1)); }
expect "tracker-moment: release-checked is null" 0 "$kb/stages/tracker-moment" release-checked "$ITEM_A" "$ITEM_B"
[ "$last_out" = "$(printf 'nothing\nnothing')" ] || { echo "  tracker-moment: release-checked printed '$last_out', want two nothing lines"; fails=$((fails+1)); }
[ "$(status_now "$ITEM_A")" = merged ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after release-checked, want merged"; fails=$((fails+1)); }
# a failed production smoke sends the item back, and the next check leaves its status alone
expect "tracker-moment: sent-back" 0 "$kb/stages/tracker-moment" sent-back "$ITEM_A"
[ "$(status_now "$ITEM_A")" = in-progress ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after sent-back, want in-progress"; fails=$((fails+1)); }
expect "tracker-moment: release-checked again" 0 "$kb/stages/tracker-moment" release-checked "$ITEM_A"
[ "$(status_now "$ITEM_A")" = in-progress ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after release-checked again, want in-progress"; fails=$((fails+1)); }

# the production merge, then the release list is empty and the item is released
git checkout -q main; git merge -q --no-ff -m "Release" develop; git push -q origin main; git checkout -q develop
listed "release-items: production merged up"
[ -z "$last_err" ] || { echo "  release-items: after the production merge it warned: $last_err"; fails=$((fails+1)); }
[ -z "$last_out" ] || { echo "  release-items: after the production merge it printed: $last_out"; fails=$((fails+1)); }
expect "tracker-moment: released" 0 "$kb/stages/tracker-moment" released "$ITEM_A" "$ITEM_B"
[ "$(status_now "$ITEM_A")" = "done" ] || { echo "  tracker-moment: $ITEM_A is '$(status_now "$ITEM_A")' after released, want done"; fails=$((fails+1)); }
expect "handoff-archive: dry run" 0 "$kb/landing/handoff-archive" "$ITEM_A"
have "handoff-archive: the dry run deletes nothing" "$h/mutation-exclusions.md"
expect "handoff-archive: apply" 0 "$kb/landing/handoff-archive" --apply "$ITEM_A"
have "handoff-archive: playtest.md kept" "private/shipped/42-dummy/playtest.md"
[ ! -e "$h" ] || { echo "  handoff-archive: the handoff folder is still there"; fails=$((fails+1)); }
[ -d private/shipped/42-dummy ] || { echo "  the item does not end under shipped/"; fails=$((fails+1)); }

# --- what the stage skills say about the owner's mutation flag and the summary line -----------------------------
# on_a_line FILE REGEX...: one line of FILE matches every regex (extended, any case).
on_a_line() {
  local data r
  data="$(cat "$1")"; shift
  for r in "$@"; do data="$(/usr/bin/grep -Ei -- "$r" <<<"$data")" || return 1; done
  [ -n "$data" ]
}
for s in build planning; do
  f="$src/kit/skills/$s/SKILL.md"
  for w in 'mutation:on' 'mutation:off' 'item.md' 'Mutation: '; do
    /usr/bin/grep -qF -- "$w" "$f" || { echo "  $s: the skill text lacks '$w'"; fails=$((fails+1)); }
  done
  on_a_line "$f" '(^|[^a-z])only([^a-z]|$)' 'owner' '(^|[^a-z])typ(e|es|ed)([^a-z]|$)' 'flag' ||
    { echo "  $s: no line says that only the owner's typed flag sets the line (words: only, owner, typed, flag)"; fails=$((fails+1)); }
  on_a_line "$f" 'never[^.]* ask(s|ed)?([^a-z]|$)' 'mutation|flag' ||
    { echo "  $s: no line says the stage never asks about mutation testing (words: never ... ask, with mutation or flag)"; fails=$((fails+1)); }
done
# the nine summary wordings (the last two are a slice the gate could not run for and one it was not run for), the inherited form, and the line for slices that ran with the gate off before a later `on`
for w in 'approved exclusions' 'none: no claims' \
  'gate off: the project runs without mutation testing' 'gate off: project default (set up, off by default)' \
  "gate off for this item: owner's flag (/<stage>, <date>)" "gate on for this item: owner's flag (/<stage>, <date>)" \
  '(from parent <id>)' 'gate off (<slices>): not mutation-tested' 'gate could not run (<slices>): not mutation-tested' 'gate not run (<slices>): not mutation-tested'; do
  /usr/bin/grep -qF -- "$w" "$fc" || { echo "  playtest: the skill text lacks '$w'"; fails=$((fails+1)); }
done
# no `mutation` key: silence goes through. The skill has no "not configured" wording and says what no line means.
/usr/bin/grep -qF -- 'not configured' "$fc" && { echo "  playtest: the skill still has a 'not configured' wording"; fails=$((fails+1)); }
on_a_line "$fc" 'no `mutation` key' 'no mutation line' ||
  { echo "  playtest: no line says a project with no mutation key gets no mutation line (words: no mutation key, no mutation line)"; fails=$((fails+1)); }
# the adapter's key, not a missing line, tells the cases apart (the mutation step); `gate not run` does not hold `ready` by itself, so the verdict step names no mutation state
on_a_line "$fc" '`mutation` key' 'agent-kit.json' 'mutation line' ||
  { echo "  playtest: the mutation step does not name the adapter's mutation key"; fails=$((fails+1)); }
# the outcome table: row 4 holds `ready` until the owner approves every standing claim (the playtest verdict step)
on_a_line "$src/kit/docs/stages.md" '^\| [0-9]\. The summary line and survivors' 'every standing claim is approved' 'not ready' ||
  { echo "  stages.md: row 4 of the outcome table does not hold ready until every standing claim is approved"; fails=$((fails+1)); }
on_a_line "$fc" '^[0-9]+\. .*Verdict' 'gate not run' && { echo "  playtest: the verdict step still holds ready for 'gate not run'"; fails=$((fails+1)); }
/usr/bin/grep -qF -- 'the gate is run for it' "$fc" && { echo "  playtest: 'the gate is run for it' names nobody to run the gate"; fails=$((fails+1)); }
# one table in stages.md is the source for what each gate outcome writes; the reviewer and the playtest skill point to it
st="$src/kit/docs/stages.md"
ROW_NOTHING='^\| 1\. Nothing, exit 0'
ROW_OFF='^\| 2\. A line that starts .Mutation gate: off'
ROW_RAN='^\| 3\. The summary line, exit 0'
ROW_SURVIVORS='^\| 4\. The summary line and survivors, exit 1'
ROW_ERROR='^\| 5\. Exit 2 .*Mutation gate: could not run, '
ROW_NOT_RUN='^\| 6\. The project has the key.*gate not run \(<slices>\): not mutation-tested'
TELL_APART='^To tell row .* from row '
on_a_line "$st" "$TELL_APART" 'adapter.s .mutation. key and the item.s .Mutation:. line decide' 'not the missing line' ||
  { echo "  stages: the table's sentence does not say the adapter's mutation key and the item's Mutation: line decide, not the missing line"; fails=$((fails+1)); }
for m in "$ROW_NOTHING" "$ROW_OFF" "$ROW_RAN" "$ROW_SURVIVORS" "$ROW_ERROR" "$ROW_NOT_RUN"; do
  /usr/bin/grep -Eq -- "$m" "$st" || { echo "  stages: the Mutation gate table lacks the row matching $m"; fails=$((fails+1)); }
done
on_a_line "$st" "$ROW_RAN" 'Mutation gate: ran, ' ||
  { echo "  stages: the row for a run without survivors has no 'Mutation gate: ran, ' form"; fails=$((fails+1)); }
on_a_line "$st" "$ROW_ERROR" 'gate could not run \(<slices>\): not mutation-tested' ||
  { echo "  stages: the row for exit 2 has no playtest wording 'gate could not run'"; fails=$((fails+1)); }
# the last cell of each row, "Holds `ready`", read by the row's leading number mark
last_cell() { local line; line="$(/usr/bin/grep -E -- "^\| $1\. " "$st" | head -n 1)"; line="${line% |}"; printf '%s' "${line##*| }"; }
NO_ROWS="1 2 3 6"
APPROVAL_ROW=4
FINDING_ROW=5
for n in $NO_ROWS; do
  [ "$(last_cell "$n")" = "no" ] || { echo "  stages: the last cell of row $n is not 'no'"; fails=$((fails+1)); }
done
case "$(last_cell "$APPROVAL_ROW")" in *"every standing claim is approved"*) ;; *) echo "  stages: the last cell of row $APPROVAL_ROW does not name approval of every standing claim"; fails=$((fails+1)) ;; esac
case "$(last_cell "$APPROVAL_ROW")" in *judge*|*loop*) ;; *) echo "  stages: the last cell of row $APPROVAL_ROW names neither the judge nor the loop"; fails=$((fails+1)) ;; esac
case "$(last_cell "$FINDING_ROW")" in *"review's finding"*) ;; *) echo "  stages: the last cell of row $FINDING_ROW does not name the review's finding"; fails=$((fails+1)) ;; esac
# no "not configured" as a gate state in the reviewer, the playtest skill or the Mutation gate section ("not configured" appears nowhere else in stages.md)
mg_section="$(awk '/^### Mutation gate/{on=1; next} /^### /{on=0} on' "$st")"
for f in "$src/kit/agents/reviewer.md" "$fc"; do
  /usr/bin/grep -qF -- 'not configured' "$f" && { echo "  ${f##*/}: has a 'not configured' gate state"; fails=$((fails+1)); }
done
[ -n "$mg_section" ] || { echo "  stages: the Mutation gate section is empty or missing"; fails=$((fails+1)); }
/usr/bin/grep -qF -- 'not configured' <<<"$mg_section" && { echo "  stages: the Mutation gate section has a 'not configured' gate state"; fails=$((fails+1)); }
for f in "$fc" "$src/kit/agents/reviewer.md"; do
  on_a_line "$f" 'table' 'stages\.md' 'Mutation gate' ||
    { echo "  ${f##*/}: no line names the table in stages.md, Mutation gate"; fails=$((fails+1)); }
done
for w in 'gate could not run (' 'gate not run ('; do
  /usr/bin/grep -qF -- "$w" "$fc" || { echo "  playtest: the skill text lacks '$w'"; fails=$((fails+1)); }
done
# the summary and the stop block leave the mutation line out when there is no key
on_a_line "$fc" '^[0-9]+\. .*Summary' 'left out' 'mutation. key' ||
  { echo "  playtest: the summary step has no leave-out condition for the mutation line"; fails=$((fails+1)); }
on_a_line "$fc" '^ *- Mutation: ' 'leave this bullet out' 'mutation. key' ||
  { echo "  playtest: the stop block's Mutation bullet has no leave-out condition"; fails=$((fails+1)); }
on_a_line "$src/kit/agents/reviewer.md" 'printed nothing' 'no `Mutation gate:` line' ||
  { echo "  reviewer: no line says that no output means no Mutation gate: line"; fails=$((fails+1)); }
# a run that found survivors (exit 1) has its own form: the gate's survivor lines never start with `Mutation gate:`
on_a_line "$src/kit/agents/reviewer.md" '^ *- ' 'exit 1' 'Mutation gate: ran' ||
  { echo "  reviewer: no line gives a Mutation gate: form for a run that found survivors (exit 1)"; fails=$((fails+1)); }
on_a_line "$src/kit/agents/reviewer.md" '^ *- ' 'exit(ed)? [[:digit:]]' 'Mutation gate: could not run' ||
  { echo "  reviewer: no line gives a Mutation gate: form for a run that could not run"; fails=$((fails+1)); }
/usr/bin/grep -qF -- 'In every case' "$src/kit/agents/reviewer.md" && { echo "  reviewer: 'In every case' still promises a Mutation gate: line"; fails=$((fails+1)); }

exit "$fails"
