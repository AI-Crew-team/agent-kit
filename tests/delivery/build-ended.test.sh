#!/usr/bin/env bash
# kit/bin/gates/build-ended N: exit 1 when every slice of item N is reviewed `merge` but step 5 left no valid
# playtest-handoff.md; 0 while work is under way or the handoff is current; 2 on bad input. Fixture data is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly REVIEW_SECOND=2
readonly ITEM_LONE=10
readonly LONE_ISSUE_NUMBER=669
readonly PLAYTEST_STEP=5
readonly LONE_ISSUE_REF="#669"
readonly OPEN_FINDINGS_MANY=13
readonly ITEM_LANDED=11
readonly ITEM_AUTO=12
readonly ITEM_PLANNED=13
readonly ITEM_AUTO_LANDED=14
readonly ITEM_BIG=20
readonly ITEM_TINY=30
readonly ITEM_PLANNING=31
readonly ITEM_OLD=50
readonly ITEM_OLD_LANDED=51
readonly ITEM_OLD_BIG=52
readonly ITEM_TWO_FOLDERS=40
readonly ITEM_MISSING=99
readonly ITEM_CLEANED=16 ITEM_CLEANED_BARE=17 SHORT_SHA=12
readonly SLICE_A=14
readonly SLICE_B=15
readonly BIG_A=21
readonly BIG_B=22
readonly BIG_C=23
readonly ITEM_RUN=60 ITEM_HELD=80 ITEM_HELD_CODEX=81
readonly RUN_A=61 RUN_B=62 HELD_A=82 HELD_B=83
readonly CALL_ALARM=30 FINISH_ARGS=3
readonly FINISH_T3=thr-finisher FINISH_CLAUDE=claude-finisher FINISH_CODEX=codex-finisher OTHER_SESSION=some-other-session
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_SESSION_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID T3CODE_THREAD_ID AGENT_KIT_LOOP
ie="$src/kit/bin/gates/build-ended"

repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
git init -q -b develop "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
echo one >"$repo/f"; g add -A; g commit -q -m first; g branch feature/10-lone
feat="$repo/private/features"
run() { ( cd "${DIR:-$repo}" && "$ie" "$@" 2>&1 ); }
oneline() { [ -n "$2" ] && [ "$(printf '%s\n' "$2" | wc -l | tr -d ' ')" = 1 ] || { echo "  $1: expected one line, got: ${2:-nothing}"; fails=$((fails+1)); }; }
# review DIR K VERDICT [HEAD]: a review file, with the head it reviewed when slice-run is to merge by it.
review() {
  mkdir -p "$1"
  { printf '# Review\n'; [ -z "${4:-}" ] || printf 'Head: %s\n' "$4"; printf 'findings\nVerdict: %s\n' "$3"; } >"$1/review-$2.md"
}
brief() { mkdir -p "$1"; echo "# Brief" >"$1/brief.md"; }

# A lone item like #669: the files sit in the handoff folder itself.
lone="$feat/10-lone"; brief "$lone"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: brief, no review yet" 0 "$rc"
review "$lone" 1 "fix first"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: review asks for fixes" 0 "$rc"
review "$lone" "$REVIEW_SECOND" merge
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: reviewed merge, no handoff (the $LONE_ISSUE_REF case)" 1 "$rc"; oneline "$LONE_ISSUE_NUMBER case" "$out"
contains "669 case names step 5" "step $PLAYTEST_STEP" "$out"; contains "669 case names /playtest" "/playtest" "$out"
review "$lone" "$ITEM_LONE" "fix first"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: review-10 is newer than review-2" 0 "$rc"
rm "$lone/review-10.md"
printf 'Verdict: fix first\nlater text\nVerdict: merge\n' >"$lone/review-3.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: the last Verdict line counts" 1 "$rc"
touch "$lone/build-progress.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: a resume file" 0 "$rc"
rm "$lone/build-progress.md"
printf 'Integration branch: feature/10-lone\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/10-lone)" >"$lone/playtest-handoff.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: a current handoff" 0 "$rc"
printf 'Integration branch: feature/10-lone\nHead: %s\n' "$(g rev-parse feature/10-lone)" >"$lone/playtest-handoff.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: a handoff that fails its check" 1 "$rc"; oneline "bad handoff" "$out"
contains "bad handoff says why" "Manual check" "$out"

# The item landed: /playtest wrote a ready playtest.md, and landing deleted the integration branch.
g branch feature/11-landed
landed="$feat/11-landed"; brief "$landed"; review "$landed" 1 merge
printf 'Integration branch: feature/11-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/11-landed)" >"$landed/playtest-handoff.md"
g branch -D -q feature/11-landed
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, no playtest.md yet" 1 "$rc"
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: not ready\n' "$(g rev-parse develop)" >"$landed/playtest.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, verdict not ready" 1 "$rc"
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse develop)" >"$landed/playtest.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, verdict ready" 0 "$rc"
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready (owner accepted: docs only)\n' "$(g rev-parse develop)" >"$landed/playtest.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "landed: branch gone, owner accepted" 0 "$rc"
printf 'Manual check: none (docs)\nHead: %s\n' "$(g rev-parse develop)" >"$landed/playtest-handoff.md"
out="$(run "$ITEM_LANDED")"; rc=$?; check "ready, but the handoff names no integration branch" 1 "$rc"
g branch feature/11-landed
printf 'Integration branch: feature/11-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/11-landed)" >"$landed/playtest-handoff.md"
echo two >"$repo/f"; g commit -q -am second; g branch -f feature/11-landed
out="$(run "$ITEM_LANDED")"; rc=$?; check "ready, but the branch exists and moved: not landed" 1 "$rc"
g reset -q --hard HEAD~1

# The autoloop's verdict forms. A slice left with open findings in the loop is `merge (autoloop: <n> open findings)`; it counts as `merge`.
g branch feature/12-auto
auto="$feat/12-auto"; brief "$auto"
for v in "merge (autoloop: 2 open findings)" "merge (autoloop: 0 open findings)" "merge (autoloop: $OPEN_FINDINGS_MANY open findings)" "merge (autoloop: 1 open findings)"; do
  review "$auto" 1 "$v"
  out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: '$v' counts as merge (reviewed, no handoff)" 1 "$rc"; oneline "autoloop merge: $v" "$out"
  contains "autoloop: '$v' names step 5" "step $PLAYTEST_STEP" "$out"
done
for v in "merge (autoloop: x open findings)" "merge (autoloop: )" "merge (autoloop:)" "merge (autoloop: two open findings)" "merge (autoloop: 2 open findings" "merge (autoloop: -1 open findings)" "merge (autoloop: 2.5 open findings)" "merge (autoloop 2 open findings)" "merge (Autoloop: 2 open findings)" "merge (owner: 2 open findings)" "merge autoloop: 2 open findings" "fix first (autoloop: 2 open findings)" "merged (autoloop: 2 open findings)"; do
  review "$auto" 1 "$v"
  out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: '$v' is not merge (work under way)" 0 "$rc"
done
review "$auto" 1 "merge (autoloop: 2 open findings)"; review "$auto" "$REVIEW_SECOND" "fix first"
out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: the highest review file counts (review-2 asks for fixes)" 0 "$rc"
review "$auto" "$REVIEW_SECOND" "merge"
out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: review-2 merge after an autoloop merge in review-1" 1 "$rc"
rm "$auto/review-2.md"; review "$auto" 1 "merge (autoloop: 2 open findings)"
printf 'Integration branch: feature/12-auto\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/12-auto)" >"$auto/playtest-handoff.md"
out="$(run "$ITEM_AUTO")"; rc=$?; check "autoloop: reviewed with open findings, a current handoff" 0 "$rc"
# two slices (a build order of two): each is `merge` in one form or the other
mkdir -p "$feat/13-two"; planned="$feat/13-two"
printf 'Spec: approved\n\n## Build order\n- %s first\n- %s second, after %s\n' "$SLICE_A" "$SLICE_B" "$SLICE_A" >"$planned/planning-handoff.md"
brief "$planned/$SLICE_A"; review "$planned/$SLICE_A" 1 "merge (autoloop: 3 open findings)"
out="$(run "$ITEM_PLANNED")"; rc=$?; check "autoloop: 1 of 2 slices reviewed" 0 "$rc"
brief "$planned/$SLICE_B"; review "$planned/$SLICE_B" 1 merge
out="$(run "$ITEM_PLANNED")"; rc=$?; check "autoloop: both slices reviewed, one with open findings, no handoff" 1 "$rc"
review "$planned/$SLICE_B" 1 "merge (autoloop: x open findings)"
out="$(run "$ITEM_PLANNED")"; rc=$?; check "autoloop: the second slice's verdict is malformed: work under way" 0 "$rc"

# The item landed after an autoloop acceptance: `ready (autoloop accepted: <reason>)` is as good as the owner's form.
g branch feature/14-auto-landed
al="$feat/14-auto-landed"; brief "$al"; review "$al" 1 "merge (autoloop: 2 open findings)"
printf 'Integration branch: feature/14-auto-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/14-auto-landed)" >"$al/playtest-handoff.md"
g branch -D -q feature/14-auto-landed
for v in "ready (autoloop accepted: two findings are listed below)" "ready (autoloop accepted: r)"; do
  printf '# Playtest\nsummary\n\nHead: %s\nVerdict: %s\n' "$(g rev-parse develop)" "$v" >"$al/playtest.md"
  out="$(run "$ITEM_AUTO_LANDED")"; rc=$?; check "autoloop landed: branch gone, '$v'" 0 "$rc"
done
for v in "ready (autoloop accepted: x" "ready (autoloop: x)" "not ready (autoloop accepted: x)" "ready (autoloop accepted x)"; do
  printf '# Playtest\nsummary\n\nHead: %s\nVerdict: %s\n' "$(g rev-parse develop)" "$v" >"$al/playtest.md"
  out="$(run "$ITEM_AUTO_LANDED")"; rc=$?; check "autoloop landed: branch gone, '$v' is not a landing" 1 "$rc"
done
g branch feature/14-auto-landed
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready (autoloop accepted: r)\n' "$(g rev-parse develop)" >"$al/playtest.md"
echo three >"$repo/f"; g commit -q -am third; g branch -f feature/14-auto-landed
out="$(run "$ITEM_AUTO_LANDED")"; rc=$?; check "autoloop landed: the branch exists and moved: not landed" 1 "$rc"
g reset -q --hard HEAD~1; g branch -D -q feature/14-auto-landed

# An item with slices and a build order.
big="$feat/20-big"; mkdir -p "$big"
printf 'Spec: approved\n\n## Build order\n- %s first (wave 1)\n- %s second, after %s\n- %s third, after %s\n\n## Notes\n- not a slice\n' "$BIG_A" "$BIG_B" "$BIG_A" "$BIG_C" "$BIG_B" >"$big/planning-handoff.md"
brief "$big/$BIG_A"; review "$big/$BIG_A" 1 merge
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: 1 of 3 started and reviewed" 0 "$rc"
brief "$big/$BIG_B"; review "$big/$BIG_B" 1 merge
brief "$big/$BIG_C"
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: the last one has no review yet" 0 "$rc"
review "$big/$BIG_C" 1 merge
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: all 3 reviewed, no handoff" 1 "$rc"
mkdir -p "$big/notes"; echo x >"$big/notes/x.md"
out="$(run "$ITEM_BIG")"; rc=$?; check "slices: a folder without brief.md is not a slice" 1 "$rc"
brief "$feat/30-tiny"
out="$(run "$ITEM_TINY")"; rc=$?; check "tiny change without a review file" 0 "$rc"
mkdir -p "$feat/31-empty"
out="$(run "$ITEM_PLANNING")"; rc=$?; check "folder with no brief yet (still planning)" 0 "$rc"

# The output prefix and the item's command carry the new names.
rm -f "$lone/playtest-handoff.md" "$lone/build-progress.md"
out="$(run "$ITEM_LONE")"; rc=$?; check "lone: no handoff again" 1 "$rc"
contains "the line starts with the new script name and command" "build-ended: /build $ITEM_LONE is not finished" "$out"
lacks "no old script name" "implement-ended" "$out"; lacks "no old command" "/implement" "$out"; lacks "no old stage in the advice" "final-cut" "$out"

# The old file names are gone: a folder that holds only old names behaves as one with no handoff, no resume file, no build order.
g branch feature/50-old
old="$feat/50-old"; brief "$old"; review "$old" 1 merge
out="$(run "$ITEM_OLD")"; rc=$?; check "old names: reviewed, no handoff" 1 "$rc"
touch "$old/implement-progress.md"
out="$(run "$ITEM_OLD")"; rc=$?; check "old names: implement-progress.md is no resume file any more" 1 "$rc"; oneline "old resume file" "$out"
contains "old names: the resume file is not read, the message names the new handoff" "playtest-handoff.md" "$out"
rm "$old/implement-progress.md"
printf 'Integration branch: feature/50-old\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/50-old)" >"$old/final-cut-handoff.md"
out="$(run "$ITEM_OLD")"; rc=$?; check "old names: a current final-cut-handoff.md is not found" 1 "$rc"; oneline "old handoff not found" "$out"
contains "old names: names the file that is missing" "playtest-handoff.md" "$out"; lacks "old names: never sends the owner to the old file" "final-cut-handoff" "$out"
# the new file decides, whatever the old file holds
printf 'Integration branch: feature/50-old\nHead: %s\n' "$(g rev-parse feature/50-old)" >"$old/playtest-handoff.md"
out="$(run "$ITEM_OLD")"; rc=$?; check "both handoff names, the new one fails" 1 "$rc"; contains "both names: says why" "Manual check" "$out"
rm "$old/playtest-handoff.md" "$old/final-cut-handoff.md"
# landed with the old names only: final-cut.md is not a landing proof
g branch feature/51-old-landed
oldl="$feat/51-old-landed"; brief "$oldl"; review "$oldl" 1 merge
printf 'Integration branch: feature/51-old-landed\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse feature/51-old-landed)" >"$oldl/final-cut-handoff.md"
g branch -D -q feature/51-old-landed
printf '# Playtest\nsummary\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse develop)" >"$oldl/final-cut.md"
out="$(run "$ITEM_OLD_LANDED")"; rc=$?; check "old names: branch gone, final-cut.md says ready: not a landing" 1 "$rc"
# the build order in storyboard-handoff.md is not read: the two slices are not counted against it
oldb="$feat/52-old-big"; mkdir -p "$oldb"
printf 'Spec: approved\n\n## Build order\n- %s first\n- %s second\n' "$BIG_A" "$BIG_B" >"$oldb/storyboard-handoff.md"
brief "$oldb/$BIG_A"; review "$oldb/$BIG_A" 1 merge
out="$(run "$ITEM_OLD_BIG")"; rc=$?; check "old names: 1 of 2 slices reviewed, the old build order is not read" 1 "$rc"

# A folder cleaned when its item landed: item.md, maybe playtest.md, cleanup.md, and the handoff kept for its slices.
# The integration branch can still be there (a squash landing), so the kept handoff no longer passes its own check.
g branch feature/16-cleaned
for pair in "$ITEM_CLEANED:ready" "$ITEM_CLEANED_BARE:"; do
  id="${pair%%:*}"; verdict="${pair#*:}"; c="$feat/$id-cleaned"; mkdir -p "$c"
  echo "Title: cleaned" >"$c/item.md"
  [ -z "$verdict" ] || printf '# Playtest\n\nVerdict: %s\n' "$verdict" >"$c/playtest.md"
  printf 'Integration branch: feature/16-cleaned\nSlices: #%s\nHead: %s\n' "$SLICE_A" "$(g rev-parse feature/16-cleaned)" >"$c/playtest-handoff.md"
  g commit -q --allow-empty -m "feat: cleaned" -m "Refs: #$id"
  printf 'State: landed %s %s\n' "$(g rev-parse HEAD | cut -c1-"$SHORT_SHA")" "$(date +%s)" >"$c/cleanup.md"
  out="$(run "$id")"; rc=$?; check "a cleaned folder (verdict '${verdict:-none}')" 0 "$rc"
done

# An item whose slices sessions build one at a time (slice-run/run.json): slice-run's records say what is merged, not
# the review files.
slices_repo="$tmp/slices"
sg() { git -C "$slices_repo" "$@"; }
git init -q -b main "$slices_repo"
sg config user.email t@example.com; sg config user.name t; sg config commit.gpgsign false
printf 'private/\n' >"$slices_repo/.gitignore"
printf '{"check": "true", "environments": {"dev": {"branch": "main"}}}\n' >"$slices_repo/agent-kit.json"
sg add -A; sg commit -q -m first
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock" AGENT_KIT_CHECK_LOG="$tmp/checklog.jsonl"
mkdir -p "$tmp/lock"
printf '#!/usr/bin/env bash\necho "[]"\n' >"$tmp/t3"; chmod +x "$tmp/t3"
export AGENT_KIT_SLICE_T3="$tmp/t3"
srun="$src/kit/bin/slices/slice-run"

# slices_item N A B: the handoff folder of item N with slices A and B and its parent branch in a worktree. Sets H, pb, pwt.
slices_item() {
  H="$slices_repo/private/features/$1-slices" pb="feature/$1-slices" pwt="$tmp/parent-$1"
  mkdir -p "$H/slice-run"
  printf 'Spec: approved\n\n## Build order\n- %s first\n- %s second\n' "$2" "$3" >"$H/planning-handoff.md"
  sg worktree add -q -b "$pb" "$pwt" main
}
merged_record() {   # merged_record ID: a slice branch merged into pb as slice-run merges it, its record, then the branch gone
  local head merge
  sg branch "$pb--$1" "$pb"; sg worktree add -q "$tmp/slice-$1" "$pb--$1"
  echo "$1" >"$tmp/slice-$1/$1.txt"; git -C "$tmp/slice-$1" add -A; git -C "$tmp/slice-$1" commit -q -m "slice $1"
  head="$(git -C "$tmp/slice-$1" rev-parse HEAD)"
  git -C "$pwt" merge -q --no-ff -m "merge: slice $1" -m "Slice: $1" "$head"
  merge="$(git -C "$pwt" rev-parse HEAD)"
  jq -n --arg s "$1" --arg b "$pb--$1" --arg h "$head" --arg m "$merge" --arg w "$(date +%s)" \
    '{slice: $s, state: "merged", mode: "build", runner: "session", attempt: 1, branch: $b, head: $h, merge: $m, check: $w}' >"$H/slice-run/$1.json"
  sg worktree remove --force "$tmp/slice-$1"; sg branch -q -D "$pb--$1"
}
in_slices() { DIR="$slices_repo" run "$@"; }

slices_item "$ITEM_RUN" "$RUN_A" "$RUN_B"
jq -n --arg p "$pb" --arg w "$pwt" '{parent: $p, worktree: $w, mode: "build", runner: "session"}' >"$H/slice-run/run.json"
brief "$H/$RUN_A"; review "$H/$RUN_A" 1 merge; brief "$H/$RUN_B"; review "$H/$RUN_B" 1 merge
out="$(in_slices "$ITEM_RUN")"; rc=$?; check "run.json: reviews say merge, no slice is merged by a record" 0 "$rc"
merged_record "$RUN_A"
out="$(in_slices "$ITEM_RUN")"; rc=$?; check "run.json: one of two slices merged, the other has no record" 0 "$rc"
printf '{"slice": "%s", "state": "running", "runner": "session", "branch": "%s--%s"}\n' "$RUN_B" "$pb" "$RUN_B" >"$H/slice-run/$RUN_B.json"
out="$(in_slices "$ITEM_RUN")"; rc=$?; check "run.json: one merged, one running" 0 "$rc"
merged_record "$RUN_B"
out="$(in_slices "$ITEM_RUN")"; rc=$?; check "run.json: every slice merged, no handoff" 1 "$rc"; oneline "every slice merged" "$out"
contains "every slice merged names step 5" "step $PLAYTEST_STEP" "$out"
rm -r "${H:?}/$RUN_A" "${H:?}/$RUN_B"
out="$(in_slices "$ITEM_RUN")"; rc=$?; check "run.json: the records decide, with no brief and no review" 1 "$rc"
printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$pb" "$(sg rev-parse "$pb")" >"$H/playtest-handoff.md"
out="$(in_slices "$ITEM_RUN")"; rc=$?; check "run.json: every slice merged and a current handoff" 0 "$rc"

# The finish claim: step 5 belongs to the session that holds it. slice-run writes finish.json, so these need it.
# as VAR=VALUE... : build-ended of item `held` with these session ids.
as() { ( cd "$slices_repo" && env "$@" "$ie" "$held" 2>&1 ); }
# finished_by N A B VAR=VALUE...: claim, build and merge both slices with these session ids.
finished_by() {
  local n="$1" a="$2" b="$3" s wt json; shift "$FINISH_ARGS"
  slices_item "$n" "$a" "$b"
  for s in "$a" "$b"; do
    json="$(cd "$slices_repo" && env "$@" perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$srun" "$n" --claim "$s" --mode build --parent "$pb" --worktree "$pwt" </dev/null 2>"$tmp/sr.err")" ||
      { echo "  finish claim: --claim $s failed: $(cat "$tmp/sr.err")"; fails=$((fails+1)); return 1; }
    wt="$(jq -r .worktree <<<"$json")"
    echo "$s" >"$wt/$s.txt"; git -C "$wt" add -A; git -C "$wt" commit -q -m "slice $s"
    brief "$H/$s"; review "$H/$s" 1 merge "$(git -C "$wt" rev-parse HEAD)"
    printf 'Result: done\nAttempt: %s\nHead: %s\nQuestion: \n' "$(jq -r .attempt_id "$H/slice-run/$s.json")" "$(git -C "$wt" rev-parse HEAD)" >"$H/$s/result.md"
    (cd "$slices_repo" && env "$@" perl -e 'alarm shift; exec @ARGV' "$CALL_ALARM" "$srun" "$n" --merge "$s" </dev/null >"$tmp/sr.out" 2>&1) ||
      { echo "  finish claim: --merge $s failed: $(tr '\n' ' ' <"$tmp/sr.out")"; fails=$((fails+1)); return 1; }
  done
  held="$n"
}
if [ ! -x "$srun" ]; then
  echo "  finish claim: kit/bin/slices/slice-run is missing"; fails=$((fails+1))
else
  if finished_by "$ITEM_HELD" "$HELD_A" "$HELD_B" T3CODE_THREAD_ID="$FINISH_T3" CLAUDE_CODE_SESSION_ID="$FINISH_CLAUDE"; then
    out="$(as CLAUDE_CODE_SESSION_ID="$FINISH_CLAUDE")"; rc=$?; check "finish: the holder by its Claude session" 1 "$rc"
    contains "finish holder names step 5" "step $PLAYTEST_STEP" "$out"
    out="$(as T3CODE_THREAD_ID="$FINISH_T3" CLAUDE_CODE_SESSION_ID="$OTHER_SESSION")"; rc=$?; check "finish: the holder by its T3 thread" 1 "$rc"
    out="$(as AGENT_KIT_SESSION_ID="$FINISH_CLAUDE")"; rc=$?; check "finish: the holder by the hook's session id" 1 "$rc"
    out="$(as CLAUDE_CODE_SESSION_ID="$OTHER_SESSION")"; rc=$?; check "finish: another Claude session" 0 "$rc"
    out="$(as AGENT_KIT_SESSION_ID="$OTHER_SESSION")"; rc=$?; check "finish: the hook of another session" 0 "$rc"
    out="$(as T3CODE_THREAD_ID="$OTHER_SESSION" CODEX_THREAD_ID="$OTHER_SESSION")"; rc=$?; check "finish: another T3 thread" 0 "$rc"
  fi
  if finished_by "$ITEM_HELD_CODEX" "$HELD_A$ITEM_HELD_CODEX" "$HELD_B$ITEM_HELD_CODEX" CODEX_THREAD_ID="$FINISH_CODEX"; then
    out="$(as CODEX_THREAD_ID="$FINISH_CODEX")"; rc=$?; check "finish: the holder by its Codex thread" 1 "$rc"
    out="$(as AGENT_KIT_SESSION_ID="$FINISH_CODEX")"; rc=$?; check "finish: a Codex holder by the hook's session id" 1 "$rc"
    out="$(as CODEX_THREAD_ID="$OTHER_SESSION")"; rc=$?; check "finish: another Codex thread" 0 "$rc"
  fi
fi

# Bad input.
out="$(run "$ITEM_MISSING")"; rc=$?; check "no folder" "$EXIT_USAGE" "$rc"
mkdir -p "$feat/40-a" "$feat/40-b"
out="$(run "$ITEM_TWO_FOLDERS")"; rc=$?; check "two folders" "$EXIT_USAGE" "$rc"
out="$(run)"; rc=$?; check "no arguments" "$EXIT_USAGE" "$rc"
out="$(DIR="$tmp" run "$ITEM_LONE")"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
out="$(run "#$ITEM_LONE")"; rc=$?; check "N given as #10" 1 "$rc"
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/gates/build-ended N" "$out"

[ "$fails" = 0 ] && echo "build-ended: all tests pass"
exit "$fails"
