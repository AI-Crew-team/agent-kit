#!/usr/bin/env bash
# The text the skills, the stage doc, the adapter doc, the project template and the changelog must carry for the
# autoloop. Text checks only: each one matches key tokens, not whole sentences, so any sensible wording passes. The behaviour that
# scripts can show is tested in autoloop-on, loop, critic-agent, playtest-verdict, build-ended, tracker-moment and scaffold.
#
# A skill line is a paragraph or a bullet, so a check that wants two
# tokens "in one line" wants them in one paragraph or bullet.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly SHIFT_LABEL_AND_SOURCE=2
readonly GAP_NEVER=120
readonly GAP_MERGE=80
readonly PLAN_STEP_STOP_BLOCK=8
readonly REVIEW_ROUND_LIMIT=2
k=kit
plan="$k/skills/planning/SKILL.md"; build="$k/skills/build/SKILL.md"; play="$k/skills/playtest/SKILL.md"
st="$k/docs/stages.md"; adapter="$k/docs/project-adapter.md"; tpl="$k/templates/project/agent-kit.json"; cl="CHANGELOG.md"
for f in "$plan" "$build" "$play" "$st" "$adapter" "$tpl" "$cl"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done

has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }                 # has LABEL ERE TEXT (case-insensitive)
hasf() { grep -qF -- "$2" <<<"$3" || { echo "  $1: lacks '$2'"; fails=$((fails+1)); }; }                      # has LABEL FIXED-TEXT TEXT
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
# line_with FILE ERE...: the lines of FILE that match every ERE (case-insensitive)
line_with() { local f="$1" out; shift; out="$(cat "$f")"; local p; for p in "$@"; do out="$(grep -Ei -- "$p" <<<"$out")"; done; printf '%s' "$out"; }
# text_line LABEL TEXT ERE...: some line of TEXT matches every ERE (case-insensitive)
text_line() { local label="$1" out="$2" p; shift "$SHIFT_LABEL_AND_SOURCE"; for p in "$@"; do out="$(grep -Ei -- "$p" <<<"$out")"; done; [ -n "$out" ] || { echo "  $label: no line matches all of: $*"; fails=$((fails+1)); }; }
needs_line() { local label="$1" f="$2"; shift "$SHIFT_LABEL_AND_SOURCE"; [ -n "$(line_with "$f" "$@")" ] || { echo "  $label: no line of $f matches all of: $*"; fails=$((fails+1)); }; }
# section FILE START-REGEX END-REGEX: lines from the first START match up to (not including) the next END match
section() { S="$2" E="$3" awk 'BEGIN { s = ENVIRON["S"]; e = ENVIRON["E"] } $0 ~ s && !on { on = 1; print; next } on && $0 ~ e { exit } on { print }' "$1"; }

# --- planning/SKILL.md ---------------------------------------------------------------------------------------------------------
p="$(cat "$plan")"
hasf "planning: the flag autoloop:on" 'autoloop:on' "$p"
hasf "planning: the flag autoloop:off" 'autoloop:off' "$p"
hasf "planning: item.md gets an Autoloop: line" 'Autoloop:' "$p"
needs_line "planning: the Autoloop line is written like the Mutation line, by the owner's typed flag" "$plan" 'Autoloop:' 'owner'
needs_line "planning: the later flag wins, as for mutation" "$plan" 'autoloop' 'later|last'
needs_line "planning: only the owner's typed flag sets the item's choice" "$plan" 'autoloop' 'only' 'owner'
hasf "planning: starts kit-bin/stages/loop" 'kit-bin/stages/loop' "$p"
hasf "planning: asks kit-bin/stages/autoloop-on" 'autoloop-on' "$p"
needs_line "planning: the loop starts in the background and the session waits and relays" "$plan" 'kit-bin/stages/loop' 'background|run_in_background' 
has "planning: the session relays each owner stop" 'relay' "$p"
has "planning: the relay carries the question" 'question' "$(line_with "$plan" 'relay|owner stop|stopped')"
hasf "planning: the push goes through PushNotification" 'PushNotification' "$p"
needs_line "planning: the loop starts at the stop block of an M or larger item" "$plan" 'kit-bin/stages/loop' "stop block|step $PLAN_STEP_STOP_BLOCK"
needs_line "planning: XS and S, with autoloop on, are discussed first and the loop starts on the owner's go" "$plan" '\bXS\b' 'autoloop' '\bgo\b|go-ahead|yes'
needs_line "planning: that discussion is the short one (up to three questions, then the plan in a few lines)" "$plan" '\bXS\b' 'autoloop' 'three questions|discussion'
needs_line "planning: XS and S do not stop at intake in loop mode" "$plan" '\bXS\b' 'autoloop' 'intake'
needs_line "planning: the planning session never lands" "$plan" 'loop' 'never' 'land|merge'

# an XL is never run by the loop: its first child is planned instead
xl_next='/planning <first child>'
xl_no_loop='not (be )?(started|run)|never (starts|runs)|no loop|refus'
auto="$(section "$plan" '^## The autoloop' '^## ')"
text_line "planning autoloop section: an XL is not started, /planning <first child> instead" "$auto" '\bXL\b' "$xl_next" "$xl_no_loop"
stop="$(grep -E "^$PLAN_STEP_STOP_BLOCK\. \*\*Stop block" "$plan")"
text_line "planning step $PLAN_STEP_STOP_BLOCK: an XL gets no loop, with the autoloop on or off" "$stop" '\bXL\b' "$xl_next" "$xl_no_loop" '\bon or off\b|either way'

# the loop starts itself for M and L only; "M and up" may still describe the interactive steps
sizes_m_l='\bM (and|or) L\b'
loop_start='start[^;]*kit-bin/stages/loop|loop starts'
sentences() { awk '{ gsub(/\. /, ".\n"); print }' <<<"$1"; }   # one sentence to a line
# starts_for_m_l LABEL SECTION: the stop-block sentence says M and L or M or L, and no sentence starts the loop for "M and up"
starts_for_m_l() {
  local all block bad_lines
  all="$(sentences "$2")"
  block="$(grep -Ei 'stop block' <<<"$all" | grep -Ei -- "$loop_start")"
  [ -n "$block" ] || { echo "  $1: no sentence starts the loop at the stop block"; fails=$((fails+1)); }
  bad_lines="$(grep -Eiv -- "$sizes_m_l" <<<"$block")"
  [ -z "$bad_lines" ] || { echo "  $1: the stop-block sentence does not say M and L (or M or L)"; fails=$((fails+1)); }
  bad_lines="$(grep -Ei -- "$loop_start" <<<"$all" | grep -Ei '\bM and up\b' | grep -Eiv -- "$sizes_m_l")"
  [ -z "$bad_lines" ] || { echo "  $1: a sentence starts the loop for M and up"; fails=$((fails+1)); }
}
starts_for_m_l "planning autoloop section" "$auto"
starts_for_m_l "stages.md autoloop section" "$(section "$st" '^## The autoloop' '^## ')"

# --- build/SKILL.md ------------------------------------------------------------------------------------------------------------
b="$(cat "$build")"
hasf "build: asks autoloop-on --in-loop" 'autoloop-on --in-loop' "$b"
hasf "build: starts kit-bin/stages/loop" 'kit-bin/stages/loop' "$b"
needs_line "build: in the loop it asks no questions and waits for no plan go" "$build" 'in-loop' 'question' 'plan|go'
needs_line "build: an unclear point in the loop is a brief gap and the recommended option is taken" "$build" 'brief gap' 'recommend'
needs_line "build: typed by the owner for an XS or S with autoloop on, it starts the loop at once" "$build" '\bXS\b' 'kit-bin/stages/loop' 'at once|immediately|right away'
needs_line "build: that typed start has no questions and no plan go" "$build" 'kit-bin/stages/loop' 'question' 'plan'
needs_line "build: an M or larger item still needs Spec: approved in loop mode" "$build" 'autoloop|loop' 'Spec: approved' '\bM\b'
needs_line "build: in the loop only critical findings stop after review round $REVIEW_ROUND_LIMIT" "$build" 'critical' "round $REVIEW_ROUND_LIMIT|second round|review $REVIEW_ROUND_LIMIT" 'loop'
hasf "build: the verdict form for open findings" 'merge (autoloop: <n> open findings)' "$b"
needs_line "build: each open finding is listed in the slice's review file" "$build" 'open finding' 'review'

# --- playtest/SKILL.md ---------------------------------------------------------------------------------------------------------
y="$(cat "$play")"
hasf "playtest: asks autoloop-on --in-loop" 'autoloop-on --in-loop' "$y"
hasf "playtest: the verdict form ready (autoloop accepted: ...)" 'autoloop accepted' "$y"
needs_line "playtest: a judge's equivalent verdict approves a mutation claim in the loop" "$play" 'equivalent' 'approv' 'loop'
needs_line "playtest: playtest.md lists each approved claim for the owner to reject at the merge stop" "$play" 'playtest.md' 'claim' 'reject'
needs_line "playtest: open findings of the slices reach ready (autoloop accepted: ...) and are listed in playtest.md" "$play" 'autoloop accepted' 'open finding' 'playtest.md'
needs_line "playtest: in the loop the stage never says merge and never lands" "$play" 'loop' 'never' 'merge'

# --- stages.md -----------------------------------------------------------------------------------------------------------------
s="$(cat "$st")"
moments="$(section "$st" '^## Moments' '^## ')"
for m in autoloop-stopped autoloop-resumed; do
  grep -qE "^\| \`$m\` \|" <<<"$moments" || { echo "  stages.md: the Moments table has no row for $m"; fails=$((fails+1)); }
done
has "stages.md: the moments are announced by the driver" 'driver|kit-bin/stages/loop' "$(grep -E '^\| `autoloop-' <<<"$moments")"
text_line "stages.md: the two moments are optional keys" "$moments" 'autoloop' 'optional|missing|left out|may lack|need not'
head="$(grep -inE '^##+ .*autoloop' "$st" | head -n 1)"
[ -n "$head" ] || { echo "  stages.md: no section heading with the word autoloop"; fails=$((fails+1)); }
if [ -n "$head" ]; then
  ln="${head%%:*}"; level="$(sed -n "${ln}p" "$st" | sed -E 's/^(#+).*/\1/' | awk '{ print length($0) }')"
  sec="$(awk -v s="$ln" -v lv="$level" 'NR == s { print; next } NR > s { if (match($0, /^#+ /) && (RLENGTH - 1) <= lv) exit; print }' "$st")"
  hasf "stages.md autoloop section: kit-bin/stages/loop" 'kit-bin/stages/loop' "$sec"
  hasf "stages.md autoloop section: the stop files" 'stop-<n>.md' "$sec"
  hasf "stages.md autoloop section: the flags" 'autoloop:on' "$sec"
  hasf "stages.md autoloop section: the item.md line" 'Autoloop:' "$sec"
  hasf "stages.md autoloop section: the project key" 'autoloop' "$sec"
  has "stages.md autoloop section: the critic" 'critic' "$sec"
  has "stages.md autoloop section: the stop causes" 'environment' "$sec"
  has "stages.md autoloop section: the stops are for the owner" 'owner' "$sec"
  has "stages.md autoloop section: the loop never lands or pushes" "never[^.]{0,$GAP_NEVER}(land|merge|push)" "$sec"
  has "stages.md autoloop section: the owner says merge in the interactive session" "merge[^.]{0,$GAP_MERGE}interactive|interactive[^.]{0,$GAP_MERGE}merge" "$sec"
  has "stages.md autoloop section: the stages each run as their own headless session" 'headless' "$sec"
  has "stages.md autoloop section: the driver's limits (time limit or stall)" 'stall|time limit|timeout' "$sec"
  hasf "stages.md autoloop section: the status file" 'loop-status.md' "$sec"
fi
text_line "stages.md autoloop section: an XL is not started, /planning <first child> instead" "$(section "$st" '^## The autoloop' '^## ')" '\bXL\b' "$xl_next" "$xl_no_loop"
# "Where the owner acts": a loop-mode rule for each stage row, in the row or in the lines just under the table
owner="$(section "$st" '^## Where the owner acts' '^## ')"
for stage in planning build playtest release; do
  row="$(grep -E "^\| \`/$stage\` \|" <<<"$owner" | head -n 1)"
  [ -n "$row" ] || { echo "  stages.md: no '/$stage' row in 'Where the owner acts'"; fails=$((fails+1)); continue; }
  under="$(awk '/^\|/ { t = 1; next } t && NF { print }' <<<"$owner" | grep -E "/$stage" || true)"
  both="$row"$'\n'"$under"
  has "stages.md: the /$stage row of 'Where the owner acts' names loop mode" 'loop[ -]mode' "$both"
  has "stages.md: the /$stage loop-mode rule says still stops, agent decides and records, or skipped" 'still stop|stops the loop|decides|records|skipped|skips' "$both"
done
# the two new verdict forms stand where the other forms are listed
hasf "stages.md: the verdict form ready (autoloop accepted: ...)" 'ready (autoloop accepted:' "$s"
hasf "stages.md: the verdict form merge (autoloop: <n> open findings)" 'merge (autoloop: <n> open findings)' "$s"
needs_line "stages.md: the ready form is listed beside the owner's form" "$st" 'autoloop accepted' 'owner accepted'

# --- project-adapter.md --------------------------------------------------------------------------------------------------------
a="$(cat "$adapter")"
grep -qE '^\| `autoloop` \|' <<<"$a" || { echo "  project-adapter.md: no table row for the autoloop key"; fails=$((fails+1)); }
needs_line "project-adapter.md: the autoloop key is off when missing and has no project check" "$adapter" '^\| `autoloop`' 'off|missing' 
needs_line "project-adapter.md: the key says item.md's Autoloop line wins" "$adapter" '^\| `autoloop`' 'item.md|Autoloop:'
grep -qE '^- `(kit-bin/)?autoloop-on ' <<<"$a" || { echo "  project-adapter.md: no bullet for autoloop-on"; fails=$((fails+1)); }
grep -qE '^- `(kit-bin/)?loop N' <<<"$a" || { echo "  project-adapter.md: no bullet for loop N"; fails=$((fails+1)); }
needs_line "project-adapter.md: the loop bullet names its environment settings" "$adapter" '^- `(kit-bin/)?loop N' 'AGENT_KIT_LOOP'
needs_line "project-adapter.md: the loop bullet says it never lands" "$adapter" '^- `(kit-bin/)?loop N' 'never|does not|before the land|not land'
needs_line "project-adapter.md: the loop bullet names AGENT_KIT_LOOP_AUX_TIMEOUT (critic and resolver limit)" "$adapter" '^- `(kit-bin/)?loop N' 'AGENT_KIT_LOOP_AUX_TIMEOUT'
needs_line "project-adapter.md: the loop bullet names XL among the refusals" "$adapter" '^- `(kit-bin/)?loop N' '\bXL\b' 'refus'
hasf "project-adapter.md: the moment autoloop-stopped" 'autoloop-stopped' "$a"
hasf "project-adapter.md: the moment autoloop-resumed" 'autoloop-resumed' "$a"
needs_line "project-adapter.md: the two moments are optional in tracker.moments" "$adapter" 'autoloop-stopped' 'optional|missing|not required'

# --- the project template ------------------------------------------------------------------------------------------------------
for m in autoloop-stopped autoloop-resumed; do
  [ "$(jq -c --arg m "$m" '.tracker.moments | has($m)' "$tpl")" = true ] || { echo "  template: tracker.moments has no $m"; fails=$((fails+1)); }
  [ "$(jq -c --arg m "$m" '.tracker.moments[$m]' "$tpl")" = null ] || { echo "  template: tracker.moments.$m is not null"; fails=$((fails+1)); }
done
[ "$(jq 'has("autoloop")' "$tpl")" = false ] || { echo "  template: the template has an autoloop key (off when missing, no key needed)"; fails=$((fails+1)); }

# --- the autoloop on an item with slices ------------------------------------------------------------------------------------------
needs_line "build: the word slices:briefs, sent only by the loop" "$build" 'slices:briefs' 'loop'
needs_line "build: the word slices:finish, sent only by the loop" "$build" 'slices:finish' 'loop'
hasf "build: the briefs session writes slice-briefs.md" 'slice-briefs.md' "$b"
hasf "build: slice-briefs.md names the worktree" 'Worktree:' "$b"
for f in "$plan" "$build"; do
  needs_line "$f: in T3 Code the loop gets --t3-provider and --t3-model" "$f" '--t3-provider' '--t3-model'
  needs_line "$f: the T3 flags depend on T3CODE_THREAD_ID" "$f" 'T3CODE_THREAD_ID' '--t3-provider|loop'
  needs_line "$f: with no matching model the slices run headless, and the session says so" "$f" 'slices' 'headless' 'model|match'
done
needs_line "planning: a slice's question is answered with slice-run --answer" "$plan" 'slice-run' '--answer'
auto="$(section "$st" '^## The autoloop' '^## ')"
for w in slice-run 'slices:briefs' 'slices:finish' slice-briefs.md '--t3-provider' '--t3-model' 'Stopped slice:' '--halt'; do
  hasf "stages.md autoloop section: $w" "$w" "$auto"
done
needs_line "critic.md: one stop may name several slices" "$k/agents/critic.md" 'slices'
needs_line "project-adapter.md: the slice phase counts toward no stage limit, each worker has its own" "$adapter" 'slice' 'limit|timeout|stall' 'worker|loop'
needs_line "t3-handoff.md: the end of a slice opens no thread" "$k/docs/t3-handoff.md" 'slice' 'opens no thread' 'slice end|end of (a|one) slice|slice <id>|after a slice'
needs_line "guide.md: the autoloop builds each slice on its own" docs/guide.md 'slice' 'autoloop|loop'
needs_line "tools.md: the tools that build every slice in one session refuse slice:<id>" docs/reference/tools.md 'slice:' 'Grok' 'Antigravity' 'refus'
needs_line "kit/README.md: the loop builds each slice on its own" "$k/README.md" 'autoloop' 'slice'
needs_line "CHANGELOG.md: the autoloop builds each slice on its own" "$cl" 'autoloop|loop' 'slice' 'thread|own session|own headless'

exit "$fails"
