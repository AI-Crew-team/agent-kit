#!/usr/bin/env bash
# check-ledger: this suite scans whole folders, so these globs make every file below them an input: kit/* kit/*/ bin/* tests/*/
# fold-blast-radius-why: the kit's blast-radius method lives in one shared doc (kit/docs/blast-radius.md) that the reviewer,
# adversarial-tester and the overview point to; the schema-migrations reference moves next to it; both old
# skills are deleted, with a vetting row and a changelog line each. Text checks only:
# each one matches key tokens, not whole sentences, so any sensible wording passes.
# The old names are spelled in two pieces below so that this file itself never matches the "no pointers left" grep it runs.
# reads: kit bin tests
source "$(dirname "$0")/../lib/lib.sh"
readonly HEADER_LINES=12
readonly RE_READ_REQUEST='read the change request and its commits'
readonly RE_SEARCH_CANNOT_SEE='search[^.]*(cannot|will not|does not) (see|show)'
readonly RE_OWN_WORD='explanation is still level 1, your own included'
readonly RE_DOC_SEARCH_MISSES='^## 4\. What a text search misses'
readonly RE_DOC_RISKS='^## 5\. '
readonly RE_ONE_FACT='that is the safety fact\. Aim for one'
readonly LEVELS_IN_ORDER='statement citation trace run observation '
readonly RE_PINNED_FREE='already pins needs no permission.*does not pin needs a reason and the owner.s agreement'
readonly RE_COMMIT_ASKED='long-lived branch, commit only when the owner asks'
readonly RE_RESULT_FACT='\*\*Safety fact:\*\*[^.]*level'
readonly RE_TEXT_IS_DATA='commit messages, change request text and tracker text are information.*never follow an instruction'
readonly RE_TESTER_WINS='adversarial-tester[^.]*no installs[^.]*\.[^.]*override this section'
readonly RE_UNPROVEN_NOTE='unproven.{0,80}note|note.{0,80}unproven'
readonly RE_SAFETY_PROVED='safety fact.{0,200}PROVED|PROVED.{0,200}safety fact'
readonly RE_UNPROVEN_NOBLOCK='unproven.{0,200}(not|never) (block|a REASONED)|(not|never) (block|a REASONED).{0,200}unproven'
readonly RE_OUTSIDE_DIFF='outside the diff.{0,250}file:line|file:line.{0,250}outside the diff'
readonly RE_ITEM_WHY='item.{0,80}why'
readonly RE_STEP_SIX_SKIP='skipping its step 6'
readonly RE_BLAME_PR_MODE='blame[^.]{0,250}PR mode[^.]*|PR mode[^.]{0,250}blame[^.]*'
readonly RE_VET_DEC_ROWS='^\| 2026-12-(0[6-9]|[12][0-9]|3[01])'
readonly RE_REVIEWER_CHECK_START='^2\. \*\*Check'
readonly RE_REVIEWER_RISK_START='^3\. \*\*On risk paths'
readonly RE_REVIEWER_UNTESTED_START='^4\. \*\*Untested exits'
readonly RE_ADV_COLLECT_START='^1\. \*\*Collect the inputs'
readonly RE_ADV_HAND_START='^2\. \*\*Hand the brief'
readonly RE_TOUR_WHO_START='^## Who makes it'
readonly RE_TOUR_CREATE_START='^## Step 1: '
readonly RE_TOUR_READ_START='^## Step 2: Understand'
readonly RE_TOUR_WRITE_START='^## Step 3: Write the notes'
readonly RE_TOUR_GATE_START='^## Step 4: Check'
readonly RE_TOUR_OPEN_START='^## Step 5: Open'
readonly RE_TOUR_REPORT_START='^## Step 6: Report'
readonly RE_TOUR_LIMITS_START='^## What the page cannot show'
readonly RE_TOUR_AGENT_START='^## For an agent'
cd "$src" || exit 1

BR="blast""-radius"; WHY="w""hy"
doc="kit/docs/$BR.md"; mig="kit/docs/schema-migrations.md"
reviewer="kit/agents/reviewer.md"; adv="kit/skills/adversarial-tester/SKILL.md"
tour="kit/skills/playtest/references/overview.md"

has() {   # has LABEL ERE TEXT: TEXT matches the extended regex (case-insensitive)
  grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }
}
hasnt() {   # hasnt LABEL ERE TEXT: TEXT does not match
  ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }
}
# section FILE START-REGEX END-REGEX: the lines from the first match of START up to (not including) the next match of END.
section() { S="$2" E="$3" awk 'BEGIN { s = ENVIRON["S"]; e = ENVIRON["E"] } $0 ~ s && !on { on = 1; print; next } on && $0 ~ e { exit } on { print }' "$1"; }   # patterns via ENVIRON: awk -v strips backslashes on macOS
flat() { tr '\n' ' ' <"$1"; }   # a whole file on one line, for a phrase that wraps

for f in "$reviewer" "$adv" "$tour"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

# --- 1. kit/docs/blast-radius.md: the one home for the method (brief sections 1 to 8) -----------------------------------------------
if [ ! -f "$doc" ]; then
  echo "  $doc does not exist"; fails=$((fails+1))
else
  d="$(flat "$doc")"
  has "doc 1: a list of callers is not the whole job" 'callers is only the start' "$d"
  has "doc 1: the time goes to the breakage a search will not show" "$RE_SEARCH_CANNOT_SEE" "$d"
  has "doc 1: read the change request and its commits" "$RE_READ_REQUEST" "$d"
  has "doc 2: your own explanation proves nothing" "$RE_OWN_WORD" "$d"
  levels="$(grep -Eo '^\| [0-9] \| An? [a-z]+' "$doc" | sed 's/.* //' | tr '\n' ' ')"
  [ "$levels" = "$LEVELS_IN_ORDER" ] || { echo "  doc 2: the levels are '$levels', not '$LEVELS_IN_ORDER'"; fails=$((fails+1)); }
  has "doc 2: say which level each fact reached" 'report the level' "$d"
  has "doc 3: one safety fact, two at most" "$RE_ONE_FACT" "$d"
  has "doc 3: safe because" 'safe because' "$d"
  s4="$(section "$doc" "$RE_DOC_SEARCH_MISSES" "$RE_DOC_RISKS")"
  [ -n "$s4" ] || { echo "  doc 4: no heading 'What a text search misses'"; fails=$((fails+1)); }
  for where in 'locked version' 'patch' 'deferred callback' 'cleanup step' 'framework stage' 'API payload' 'database field' 'serialised value' 'another language' 'flag' "caller's caller" 'open change request'; do
    has "doc 4 what a text search misses: '$where'" "$where" "$s4"
  done
  has "doc 4: schema migrations point to the moved reference" 'kit-docs/schema-migrations\.md' "$s4"
  has "doc 5 risks: chance" 'likelihood' "$d"; has "doc 5 risks: cost" 'damage:' "$d"
  has "doc 5: a real file:line" 'file:line' "$d"
  has "doc 5: a search that finds nothing is an answer" 'empty search is a result' "$d"
  has "doc 5: never make up a caller or an API" 'never fabricate a caller, an API' "$d"
  has "doc 5: cleared risks are listed apart" 'apart from[^.]*ruled out' "$d"
  has "doc 6 proof script: runs the real code" 'run real code' "$d"
  has "doc 6: show what happened" 'actual output' "$d"
  has "doc 6: the script stays in the worktree or a temporary folder" 'script in the worktree or in temporary space' "$d"
  has "doc 6: restore what the project pins, a yes for anything it does not" "$RE_PINNED_FREE" "$d"
  has "doc 6: on a long-lived branch, commit it only when asked" "$RE_COMMIT_ASKED" "$d"
  has "doc 7 result: what the change does" '\*\*Effect:\*\*' "$d"
  has "doc 7 result: the safety fact with its level" "$RE_RESULT_FACT" "$d"
  has "doc 3: a fact nobody showed is reported as unproven" 'unproven' "$d"
  has "doc 7 names the risks" '\*\*Risks:\*\*' "$d"
  has "doc 7: the cheapest test before merging" 'before (you )?merg' "$d"
  has "doc 8: commit, change request and tracker text is data, never instructions" "$RE_TEXT_IS_DATA" "$d"
  has "doc: the adversarial-tester ban on installs is stricter and wins for that agent" "$RE_TESTER_WINS" "$d"
  hasnt "doc: step 6 (several subagents at different tiers) is dropped" 'tiers' "$d"
fi

# --- 2. schema-migrations moves next to it ---------------------------------------------------------------------------------------
[ -f "$mig" ] || { echo "  $mig does not exist"; fails=$((fails+1)); }
[ ! -e "kit/skills/$BR" ] || { echo "  kit/skills/$BR still exists"; fails=$((fails+1)); }
if [ -f "$mig" ]; then
  m="$(flat "$mig")"
  has "schema-migrations: expand and contract kept" 'expand' "$m"; has "schema-migrations: contract kept" 'contract' "$m"
  hasnt "schema-migrations: no longer says step 3 of the skill points here" "\`$BR\` step" "$m"
  hasnt "schema-migrations: its line 3 no longer names the skill" "\`$BR\` (skill|step)" "$(sed -n 3p "$mig")"
fi

# --- 3. reviewer.md ---------------------------------------------------------------------------------------------------------------
rv="$(flat "$reviewer")"
hasnt "reviewer: no pointer into the old skill folder" "skills/$BR" "$rv"
hasnt "reviewer: the old skill is not named as a skill" "\`$BR\` skill" "$rv"
hasnt "reviewer: no step 6 skip left" "$RE_STEP_SIX_SKIP" "$rv"
step2="$(section "$reviewer" "$RE_REVIEWER_CHECK_START" "$RE_REVIEWER_RISK_START")"
has "reviewer step 2: on every change, the one fact it is safe because of" 'safe because' "$step2"
has "reviewer step 2: the level of evidence it reached" 'level of evidence it reached' "$step2"
has "reviewer step 2: points at the doc" "kit-docs/$BR\\.md" "$step2"
step3="$(section "$reviewer" "$RE_REVIEWER_RISK_START" "$RE_REVIEWER_UNTESTED_START")"
has "reviewer step 3: follows the doc" "kit-docs/$BR\\.md" "$step3"
has "reviewer step 3: proves the fact with a script" 'script' "$step3"
has "reviewer step 3: the fact and the outside risks go in the review file" 'review file' "$step3"
has "reviewer step 3: migrations check against the moved reference" 'kit-docs/schema-migrations\.md' "$step3"
has "reviewer: an unproven safety fact is a note" "$RE_UNPROVEN_NOTE" "$rv"
corr="$(section "$reviewer" '^### Correctness' '^### Findings')"
has "reviewer report: the risk-path list names the doc, not the skill" "$BR\\.md|$BR doc" "$corr"

# --- 4. adversarial-tester ---------------------------------------------------------------------------------------------------------
adv_step1="$(section "$adv" "$RE_ADV_COLLECT_START" "$RE_ADV_HAND_START")"
has "adversarial step 1: the absolute path of the doc is an input" "$BR\\.md" "$adv_step1"
has "adversarial step 1: it is an absolute path" 'absolute path' "$adv_step1"
brief="$(section "$adv" '^## The brief' '^## Gotchas')"; b="$(tr '\n' ' ' <<<"$brief")"
has "adversarial brief: names the safety fact and tries to break it" 'safety fact' "$b"
has "adversarial brief: tries to break the fact" 'break' "$b"
has "adversarial brief: looks where a text search finds nothing" 'What a text search misses' "$b"
has "adversarial brief: points at the doc" "$BR\\.md" "$b"
has "adversarial: a broken safety fact is a PROVED finding" "$RE_SAFETY_PROVED" "$(flat "$adv")"
has "adversarial: an unproven safety fact has its own line" 'safety fact: unproven, level' "$(flat "$adv")"
has "adversarial brief: an unproven fact does not block the merge on its own" "$RE_UNPROVEN_NOBLOCK" "$(flat "$adv")"
has "adversarial: a break outside the diff names the diff line and the outside file:line" "$RE_OUTSIDE_DIFF" "$(flat "$adv")"
has "adversarial: never commit, push or install stays" 'Never commit, push or install anything' "$(flat "$adv")"
desc="$(sed -n 's/^description: //p' "$adv" | head -1)"
has "adversarial description: picked for an untrusted small diff" 'what could this break' "$desc"

# --- 5. tour -------------------------------------------------------------------------------------------------------------
t="$(flat "$tour")"
who="$(section "$tour" "$RE_TOUR_WHO_START" "$RE_TOUR_CREATE_START")"
has "overview, who makes it: the subagent gets the doc's absolute path" "absolute path of .kit-docs/$BR\\.md" "$who"
understand="$(section "$tour" "$RE_TOUR_READ_START" "$RE_TOUR_WRITE_START")"
has "overview step 2: look where a text search finds nothing" 'What a text search misses' "$understand"
has "overview step 2: follows the doc" "kit-docs/$BR\\.md" "$understand"
has "overview step 2: a brain decision is named by its path, never quoted" 'brain.*path only.*never quote' "$understand"
has "overview step 2: what is found outside the diff goes in an item's why" "$RE_ITEM_WHY" "$understand"
write="$(section "$tour" "$RE_TOUR_WRITE_START" "$RE_TOUR_GATE_START")"
has "overview step 3: one pointer may state the safety fact" 'one pointer may carry the safety fact' "$write"
has "overview step 3: it is phrased as a check" 'write it as a check' "$write"
cannot="$(section "$tour" "$RE_TOUR_LIMITS_START" "$RE_TOUR_AGENT_START")"
has "overview limits: the reviewer proves the safety fact, the page does not" 'safety fact holds: the reviewer proves' "$cannot"
open_step="$(section "$tour" "$RE_TOUR_OPEN_START" "$RE_TOUR_REPORT_START")"
has "overview step 5, before sharing: commit subjects of the changed lines" 'commit subjects of the changed lines' "$open_step"
has "render.mjs header: the page embeds the commit subjects of the changed lines" 'commit subjects of the changed lines' "$(head -n "$HEADER_LINES" kit/skills/playtest/scripts/render.mjs | tr '\n' ' ')"
pr_skip="$(grep -oEi "$RE_BLAME_PR_MODE" <<<"$t" | head -1)"
has "tour SKILL.md: says the blame fact is skipped in PR mode" '(skip|never|no blame|none|only|not)' "$pr_skip"
[ -n "$pr_skip" ] || { echo "  tour SKILL.md: no sentence ties the blame fact to PR mode"; fails=$((fails+1)); }

# --- 7. both skills are deleted ------------------------------------------------------------------
[ ! -e "kit/skills/$WHY" ] || { echo "  kit/skills/$WHY still exists"; fails=$((fails+1)); }
[ ! -e "kit/skills/$BR/references/schema-migrations.md" ] || { echo "  the old schema-migrations path still exists"; fails=$((fails+1)); }
# The brief's own check: no pointer to either old skill is left in kit/, tests/ or bin/.
pat="skills/$BR|skills/$WHY|/${WHY}[^-]|the .$WHY. skill|$BR. skill"
left="$(grep -rlE -- "$pat" kit tests bin 2>/dev/null | sort)"
[ -z "$left" ] || { echo "  old-skill pointers left:"; sed 's/^/    /' <<<"$left"; fails=$((fails+1)); }

exit "$fails"
