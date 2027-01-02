#!/usr/bin/env bash
# kit/bin/landing/auto-land, continued from tests/delivery/auto-land.test.sh: a request that is stuck notifies once.
# reads: kit/bin/checks/check-commit kit/bin/checks/check-lock.pl kit/bin/gates/may-merge kit/bin/host/cr-record kit/bin/landing/landed-refs kit/bin/landing/landing-message kit/bin/stages/held kit/bin/stages/started kit/docs/new-machine.md tests/fixtures/shared-plan.md tests/fixtures/shared-spec.md
# shellcheck source=../setup/auto-land.sh
source "$(dirname "$0")/../setup/auto-land.sh"

# ====================================================================================================================
# A request that is stuck notifies once
# ====================================================================================================================
# A request that needs someone to act and stays so on one head, in 3 runs in a row and for max(after_minutes, 30) minutes since
# the first, shows one notification (the fake osascript on PATH logs it). The runs move the clock with AGENT_KIT_AUTO_LAND_NOW.
export AGENT_KIT_NOTIFY_SECONDS="$NOTIFY_LIMIT"

# --- once, after 3 runs and the minutes; not again -----------------------------------------------------------------------------------
stuck_case once '.' '.checks[0].bucket = "fail"'
run_at "$M0"; contains "once: the first run says waits" "$(project_name) $CR1: waits: red check ci" "$out"
eq "once: the state row after one run, link" "$CR1" "$(stuck_field "$STUCK_FIELD_LINK")"
eq "once: the state row, head" "$HEAD_SHA" "$(stuck_field "$STUCK_FIELD_HEAD")"
eq "once: the state row, first epoch" "$NOW_BASE" "$(stuck_field "$STUCK_FIELD_FIRST")"
eq "once: the state row, runs" 1 "$(stuck_field "$STUCK_FIELD_RUNS")"
run_at "$M10"; eq "once: the state row after two runs" $RUNS_TWO "$(stuck_field "$STUCK_FIELD_RUNS")"
eq "once: nothing after two runs" 0 "$(osa_count)"
run_at "$M60"; check "once: third run, exit" 0 "$rc"
eq "once: one notice after three runs and the minutes" 1 "$(osa_count)"
contains "once: the third run says waits" "$(project_name) $CR1: waits: red check ci" "$out"
contains "once: the third run says it notified" "$(project_name) $CR1: notified: red check ci" "$out"
in_log "$(notice_title)" || { echo "  once: the notice lacks the title '$(notice_title)'"; fails=$((fails+1)); }
in_log "red check ci" || { echo "  once: the notice lacks the reason as its own argument"; fails=$((fails+1)); }
/usr/bin/grep -q '^on run argv' "$OSA_LOG" 2>/dev/null || { echo "  once: the script has no 'on run argv'"; fails=$((fails+1)); }
/usr/bin/grep -q 'display notification' "$OSA_LOG" 2>/dev/null || { echo "  once: the script has no 'display notification'"; fails=$((fails+1)); }
/usr/bin/grep -qxF -- 'stdin=[]' "$OSA_LOG" 2>/dev/null || { echo "  once: osascript saw something on stdin"; fails=$((fails+1)); }
/usr/bin/grep -q 'stdin-marker' "$OSA_LOG" 2>/dev/null && { echo "  once: osascript got the caller's stdin"; fails=$((fails+1)); }
run_at "$M120"; eq "once: not again on the next run" 1 "$(osa_count)"
lacks "once: the next run does not say it notified" "notified:" "$out"
runs_at "$M160" "$M200"; eq "once: not again later" 1 "$(osa_count)"
# a later reason does not notify again for the same head
snap 1 '.merge = "dirty"'; runs_at "$M200" "$M201" "$M260"
eq "once: another reason on the same head: still one notice" 1 "$(osa_count)"
# a silent run in between and three more stuck runs: still one notice for that head
snap 1 '.checks[0].bucket = "pending"'; run_at "$M300"
snap 1 '.checks[0].bucket = "fail"'; runs_at "$M310" "$M360" "$((M360 + M60))"
eq "once: a silent run in between never allows a second notice for that head" 1 "$(osa_count)"

# --- 3 runs but too early; a long gap but only 2 runs ---------------------------------------------------------------------------------
stuck_case early '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M1" "$M2"; eq "three runs, too early: no notice" 0 "$(osa_count)"
runs_at "$M29"; eq "just under the hour: no notice" 0 "$(osa_count)"
stuck_case twoonly '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M120"; eq "a long gap but two runs: no notice" 0 "$(osa_count)"
run_at "$M201"; eq "the third run after the gap: one notice" 1 "$(osa_count)"

# --- after_minutes longer than 30 counts; shorter than 30 is lifted to 30 ---------------------------------------------------------------
stuck_case longafter ".auto_merge.after_minutes = $AFTER_LONG" '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M100"; eq "after_minutes 120: 100 minutes is too early" 0 "$(osa_count)"
run_at "$M120"; eq "after_minutes 120: 120 minutes notifies" 1 "$(osa_count)"
stuck_case shortafter ".auto_merge.after_minutes = $AFTER_FLOOR_LOW" '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M29"; eq "after_minutes 10: 29 minutes is too early" 0 "$(osa_count)"
run_at "$M30"; eq "after_minutes 10: 30 minutes notifies" 1 "$(osa_count)"

# --- a new head starts again ------------------------------------------------------------------------------------------------------------
stuck_case newhead '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M60"; eq "new head: the first head notified" 1 "$(osa_count)"
snap 1 ".checks[0].bucket = \"fail\" | .head = \"$OTHER_HEAD\""
runs_at "$M100" "$M110"; eq "new head: two runs on the new head: nothing new" 1 "$(osa_count)"
eq "new head: the row counts from the new head" "$OTHER_HEAD" "$(stuck_field "$STUCK_FIELD_HEAD")"
runs_at "$M150"; eq "new head: the hour from its first run is not over" 1 "$(osa_count)"
runs_at "$M200"; eq "new head: notifies again after 3 runs and the minutes" $NOTICES_TWO "$(osa_count)"

# --- a silent decision in between starts the count again -------------------------------------------------------------------------------
stuck_case restart '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10"
snap 1 '.checks[0].bucket = "pending"'; run_at "$M20"
snap 1 '.checks[0].bucket = "fail"'; runs_at "$M100" "$M110" "$M120"
eq "restart: three runs since the silent one, too early" 0 "$(osa_count)"
run_at "$M160"; eq "restart: the minutes count from the first run after it" 1 "$(osa_count)"

# --- silent reasons: never stuck, however long ---------------------------------------------------------------------------------------------
series "draft" 0 '.draft = true'
series "label wait-for-owner" 0 '.labels = ["wait-for-owner"]'
series "pending check" 0 '.checks[0].bucket = "pending"'
series "the host's queue" 0 '.queued = true'
series "not open" 0 '.state = "closed"'
series "another base" 0 '.base = "main"'
series "merge state draft" 0 '.merge = "draft"'
series "unknown with a pending check" 0 '.merge = "unknown" | .checks[0].bucket = "pending"'
series "blocked with a pending check" 0 '.merge = "blocked" | .checks[0].bucket = "pending"'
series "behind with a pending check" 0 '.merge = "behind" | .checks[0].bucket = "pending"'
series "unstable with a pending check" 0 '.merge = "unstable" | .checks[0].bucket = "pending"'
# a conflict is stuck even with a pending check
series "conflict with a pending check" 1 '.merge = "dirty" | .checks[0].bucket = "pending"'
# already in the dev branch
stuck_case landedhere
land_by_hand
runs_at "$M0" "$M10" "$M60" "$M120"; eq "already in the dev branch: no notice" 0 "$(osa_count)"
# quiet time: a person keeps commenting, so each run finds the quiet time not over
stuck_case quiet
for m in "$M0" "$M10" "$M60" "$M120"; do
  at="$(jq -nr --argjson e "$((NOW_BASE + m * SECONDS_PER_MINUTE - ISO_FORMAT_SECONDS))" '$e | todate')"
  snap 1 ".talk = [{kind: \"comment\", who: \"a\", bot: false, at: \"$at\", url: \"u\", body: \"hm\", thread: null}]"
  run_at "$m"; contains "quiet time: run at $m" "waits: quiet time not over" "$out"
done
eq "quiet time: no notice" 0 "$(osa_count)"

# --- every other reason counts ---------------------------------------------------------------------------------------------------------------
series "conflict" 1 '.merge = "dirty"'
series "red check" 1 '.checks[0].bucket = "fail"'
series "changes requested" 1 '.decision = "changes_requested"'
series "merge state blocked" 1 '.merge = "blocked"'
series "merge state behind" 1 '.merge = "behind"'
series "merge state unstable" 1 '.merge = "unstable"'
series "merge state unknown" 1 '.merge = "unknown"'
series "no recorded pass" 1 '.checks = []'
record_for "$BR_NOID" "$CR1"
series "no item id" 1 ".branch = \"$BR_NOID\""
series "a title that is no Conventional Commits header" 1 '.title = "Add thing"'
series "a title without the task id" 1 '.title = "feat: add thing"'
# a playtest verdict that refuses
stuck_case verdict
record workflow; workflow_folder notready
seeded_run "playtest verdict" 1; contains "playtest verdict: the reason" "waits: playtest verdict" "$out"
eq "playtest verdict: one notice" 1 "$(osa_count)"
# an owner check to do first
stuck_case ownercheck
record workflow; workflow_folder
printf '# Playtest\n\n## Only you can check\n\n- Log in with the real account | secret | tried a test account | enter the code from your phone\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$P/private/features/$ITEM-thing/playtest.md"
seeded_run "owner check" 1; contains "owner check: the reason" "waits: the owner has a check to do first" "$out"
eq "owner check: one notice" 1 "$(osa_count)"
# an open question of the session
stuck_case question
record other "$SESSION"
session "$(human 'go on' $T_OWNER_EARLY)" "$(ask)"
seeded_run "open question" 1; contains "open question: the reason" "waits: the session asks the owner a question" "$out"
eq "open question: one notice" 1 "$(osa_count)"
# a merge the host refused counts, whatever the reason text
stuck_case refused
echo fail >"$FIX/merge-mode"
seeded_run "refused merge" 1; check "refused merge: exit" "$EXIT_FAILED" "$rc"
contains "refused merge: the line" "$(project_name) $CR1: failed: host refused: boom" "$out"
eq "refused merge: one notice" 1 "$(osa_count)"
in_log "host refused: boom" || { echo "  refused merge: the notice lacks the reason"; fails=$((fails+1)); }

# --- a merge state that clears by itself is not reported; the merged request leaves the state file ----------------------------------------
stuck_case clears '.' '.merge = "unknown"'
runs_at "$M0" "$M10"
eq "clears: the request is counted" $RUNS_TWO "$(stuck_field "$STUCK_FIELD_RUNS")"
snap 1; BEFORE="$(dev_tip)"; run_at "$M100"; NEW="$(dev_tip)"
contains "clears: it merges" "$(project_name) $CR1: merged ${NEW:0:SHORT} (item $ITEM)" "$out"
eq "clears: no notice" 0 "$(osa_count)"
eq "clears: the merged request has no row" "" "$(stuck_field "$STUCK_FIELD_RUNS")"

# --- rows of requests that are no longer listed are dropped ------------------------------------------------------------------------------
stuck_case unlisted '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10"
eq "unlisted: the row is there" $RUNS_TWO "$(stuck_field "$STUCK_FIELD_RUNS")"
: >"$FIX/list"; run_at "$M20"; check "unlisted: exit" 0 "$rc"
eq "unlisted: the row is dropped" "" "$(stuck_field "$STUCK_FIELD_RUNS")"
echo "$CR1" >"$FIX/list"; run_at "$M25"
eq "unlisted: listed again, the count starts again" 1 "$(stuck_field "$STUCK_FIELD_RUNS")"
# a failed list keeps the rows
mv "$FIX/list" "$FIX/list.keep"
run_at "$M30"; contains "unlisted: the list fails" "cannot list the requests" "$out"
eq "unlisted: a failed list keeps the row" 1 "$(stuck_field "$STUCK_FIELD_RUNS")"
mv "$FIX/list.keep" "$FIX/list"

# --- --dry-run and --now notify nothing and write no state ----------------------------------------------------------------------------------
stuck_case dryrun '.' '.checks[0].bucket = "fail"'
run_at "$M0" --dry-run; run_at "$M10" --dry-run; run_at "$M60" --dry-run; run_at "$M120" --dry-run
eq "--dry-run: no notice" 0 "$(osa_count)"
[ ! -e "$(stuck_file)" ] || { echo "  --dry-run: a state file was written"; fails=$((fails+1)); }
run_at "$M0" --now "$CR1"; run_at "$M10" --now "$CR1"; run_at "$M60" --now "$CR1"; run_at "$M120" --now "$CR1"
eq "--now: no notice" 0 "$(osa_count)"
[ ! -e "$(stuck_file)" ] || { echo "  --now: a state file was written"; fails=$((fails+1)); }
run_at "$M0" --dry-run --now "$CR1"; run_at "$M120" --dry-run --now "$CR1"
[ ! -e "$(stuck_file)" ] || { echo "  --dry-run --now: a state file was written"; fails=$((fails+1)); }

# --- a project that takes no part never gets here -------------------------------------------------------------------------------------------
stuck_case nopart '.auto_merge = false' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M60"
eq "no part: no notice" 0 "$(osa_count)"
[ ! -e "$(stuck_file)" ] || { echo "  no part: a state file was written"; fails=$((fails+1)); }

# --- neither osascript nor notify-send on PATH: no notice, and the log says why ------------------------------------------------------------
# A folder with a link to every command of the PATH but those two (the real osascript is in /usr/bin on a Mac).
nosa="$tmp/nosa"; mkdir -p "$nosa"
IFS=: read -r -a path_dirs <<<"$PATH"
for d in "${path_dirs[@]}"; do
  [ -d "$d" ] && [ "$d" != "$tmp/osabin" ] || continue
  for f in "$d"/*; do
    b="${f##*/}"; [ -x "$f" ] && [ ! -d "$f" ] && [ "$b" != osascript ] && [ "$b" != notify-send ] && [ ! -e "$nosa/$b" ] && ln -s "$f" "$nosa/$b"
  done
done
[ -z "$(PATH="$nosa" command -v osascript)" ] || { echo "  no osascript: the test PATH still has one"; fails=$((fails+1)); }
stuck_case noosa '.' '.checks[0].bucket = "fail"'
PATH="$nosa" runs_at "$M0" "$M10" "$M60" "$M120"
check "no osascript: exit" 0 "$rc"
contains "no osascript: the request is still decided" "$(project_name) $CR1: waits: red check ci" "$out"
lacks "no osascript: no notice line" "notified:" "$out"
eq "no osascript: the fake was not called" 0 "$(osa_count)"
contains "no notification tool: the run says so, with the package" "$(project_name) $CR1: no notification: notify-send is not installed (package libnotify-bin on Debian, libnotify on Fedora)" "$out"
eq "no notification tool: one line for one run" 1 "$(/usr/bin/grep -c ': no notification: ' <<<"$out")"
[ "$(/usr/bin/grep -c '"result":"no notification"' "$AGENT_KIT_AUTO_LAND_LOG")" -gt 0 ] || { echo "  no notification tool: the log has no line"; fails=$((fails+1)); }

# --- an unreadable or unwritable state file changes nothing else ---------------------------------------------------------------------------
stuck_case badstate '.' '.checks[0].bucket = "fail"'
mkdir -p "$(stuck_file)"
runs_at "$M0" "$M10" "$M60"
check "unwritable state: exit" 0 "$rc"
contains "unwritable state: the request is still decided" "$(project_name) $CR1: waits: red check ci" "$out"
eq "unwritable state: no notice" 0 "$(osa_count)"
rmdir "$(stuck_file)"
printf 'garbage without tabs\n\000\n' >"$(stuck_file)"
runs_at "$M0"; check "garbled state: exit" 0 "$rc"
contains "garbled state: the request is still decided" "$(project_name) $CR1: waits: red check ci" "$out"

# --- a failing osascript: the row stays not notified, the next run tries again, the run goes on ------------------------------------------------
# Request 2 appears in the list at the third run and merges: the notice for request 1 must not stop it. Its snapshot is its own branch.
fail_series() {   # fail_series NAME MODE: request 1 stuck at 0 and 10, the notice fails or hangs at 60 while request 2 merges
  local began other
  stuck_case "$1" '.' '.checks[0].bucket = "fail"'
  # its own commit: with the head of request 1, the merge of request 2 would land request 1 too
  other="$(git -C "$P" commit-tree "$(git -C "$P" rev-parse "$DEV^{tree}")" -p "$DEV" -m "feat: another thing")"
  git -C "$P" push -q origin "$other:refs/heads/$OTHER_ITEM_BR"
  record_for "$OTHER_ITEM_BR" "$CR2"
  snap "$REQUEST_SECOND" ".branch = \"$OTHER_ITEM_BR\" | .title = \"$OTHER_TITLE\" | .head = \"$other\""
  runs_at "$M0" "$M10"
  echo "$2" >"$OSA_MODE"; printf '%s\n%s\n' "$CR1" "$CR2" >"$FIX/list"
  BEFORE="$(dev_tip)"; began="$(date +%s)"
  run_at "$M60"; ELAPSED=$(( $(date +%s) - began ))
  NEW="$(dev_tip)"
}
fail_series osafail fail
check "failing osascript: exit" 0 "$rc"
contains "failing osascript: request 2 still merges" "$(project_name) $CR2: merged ${NEW:0:SHORT} (item $OTHER_ITEM)" "$out"
eq "failing osascript: one new commit on the dev branch" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"
contains "failing osascript: the stuck request is still reported" "$(project_name) $CR1: waits: red check ci" "$out"
lacks "failing osascript: no notified line" "notified:" "$out"
lacks "failing osascript: a tool that is there is not called missing" "no notification:" "$out"
eq "failing osascript: tried once" 1 "$(osa_count)"
run_at "$((M60 + M1))"
eq "failing osascript: the next run tries again" $NOTICES_TWO "$(osa_count)"
echo ok >"$OSA_MODE"; run_at "$((M60 + M2))"
eq "failing osascript: tried again and sent" $NOTICES_THREE "$(osa_count)"
contains "failing osascript: the line when sent" "$(project_name) $CR1: notified: red check ci" "$out"
run_at "$((M60 + M10))"; eq "failing osascript: sent once, not again" $NOTICES_THREE "$(osa_count)"
fail_series osahang hang
check "hanging osascript: exit" 0 "$rc"
contains "hanging osascript: request 2 still merges" "$(project_name) $CR2: merged ${NEW:0:SHORT} (item $OTHER_ITEM)" "$out"
[ "$ELAPSED" -lt "$OSA_HANG" ] || { echo "  hanging osascript: the run took $ELAPSED seconds, the limit is $NOTIFY_LIMIT"; fails=$((fails+1)); }
lacks "hanging osascript: no notified line" "notified:" "$out"
echo ok >"$OSA_MODE"; run_at "$((M60 + M1))"
contains "hanging osascript: the next run sends it" "$(project_name) $CR1: notified: red check ci" "$out"

# --- the notice's words come from the host and arrive as they are ---------------------------------------------------------------------------
readonly EVIL_NAME='ci "q" $(touch pwned) `x` \back'
stuck_case evil
jq --arg n "$EVIL_NAME" '.checks[0].bucket = "fail" | .checks[0].name = $n' "$FIX/snap-1.json" >"$FIX/snap-1.t" && mv "$FIX/snap-1.t" "$FIX/snap-1.json"
seeded_run "evil text" 1
in_log "red check $EVIL_NAME" || { echo "  evil text: the notice's text is not the reason as it is"; fails=$((fails+1)); }
eq "evil text: the reason is one whole argument line" 1 "$(/usr/bin/grep -cF -- "$EVIL_NAME" "$OSA_LOG" 2>/dev/null)"
# a long reason is cut to 200 characters
LONG_NAME="$(printf 'x%.0s' $(seq "$LONG_NAME_LEN"))"
stuck_case longreason
jq --arg n "$LONG_NAME" '.checks[0].bucket = "fail" | .checks[0].name = $n' "$FIX/snap-1.json" >"$FIX/snap-1.t" && mv "$FIX/snap-1.t" "$FIX/snap-1.json"
seeded_run "long reason" 1
want="red check $LONG_NAME"
in_log "${want:0:CUT_TEXT}" || { echo "  long reason: the notice's text is not the reason cut to $CUT_TEXT characters"; fails=$((fails+1)); }
in_log "$want" && { echo "  long reason: the text was not cut"; fails=$((fails+1)); }
# the title names the last part of the link
readonly LINK_LAST=41
stuck_case titlelink '.' '.checks[0].bucket = "fail"'
record_for "$BR" "https://host.test/cr/$LINK_LAST"
snap "$LINK_LAST" '.checks[0].bucket = "fail"'; echo "https://host.test/cr/$LINK_LAST" >"$FIX/list"
osa_reset; seed_stuck "https://host.test/cr/$LINK_LAST"; run_at "$M60"
in_log "$(project_name): request $LINK_LAST does not merge" || { echo "  title: not '<project>: request <last part of the link> does not merge'"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "auto-land: all tests pass"
exit "$fails"
