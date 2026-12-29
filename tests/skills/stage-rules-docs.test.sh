#!/usr/bin/env bash
# stage rules: when an agent asks, the wait helper, self-checking commits, affected tests, static checks,
# slice order, XS review and the reviewer's cap, and restoring what a project pins. Text checks match key tokens, so
# any sensible wording passes. One section per change.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly STAGES=kit/docs/stages.md
readonly ROUND_SECOND=2
readonly ASK_HEADING='^## Ask or decide'
f="$STAGES"; [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
has_in()  { grep -Eiq -- "$3" "$2" || { echo "  $2: $1 (no match for $3)"; fails=$((fails+1)); }; }
hasnt_in() { ! grep -Eiq -- "$3" "$2" || { echo "  $2: $1 (still matches $3)"; fails=$((fails+1)); }; }
# section FILE HEADING-REGEX: the text from that heading to the next "## " heading.
section() { awk -v h="$2" '$0 ~ h {on=1; print; next} on && /^## / {exit} on' "$1"; }

# Change 1: ask or decide.
ask="$(section "$STAGES" "$ASK_HEADING")"
sec_has() { grep -Eiq -- "$2" <<<"$ask" || { echo "  $STAGES ask section: $1 (no match for $2)"; fails=$((fails+1)); }; }
[ -n "$ask" ] || { echo "  $STAGES: no section matching $ASK_HEADING"; fails=$((fails+1)); }
sec_has "take it without asking" 'Take it without asking'
sec_has "undone before the merge" 'undone before the merge'
sec_has "My call form" 'My call: <decision> \(<why>\)'
sec_has "listed under Review before continuing" 'Review before continuing'
sec_has "condition a" 'user sees or can do'
sec_has "condition b" 'costs money'
sec_has "condition c" 'cannot be undone'
sec_has "condition d" 'contradicts a decision the owner already approved'
sec_has "in doubt decide" 'in doubt.*decide'
sec_has "check before asking" 'check before asking'
sec_has "content already on dev, production or nowhere" 'dev branch.*production branch.*nowhere|nowhere else'
sec_has "work first" 'work first'
sec_has "plain words" 'plain words'
sec_has "hash never alone" 'hash never stands alone'
for s in build planning playtest release; do
  has_in "points to the ask section ($s)" "kit/skills/$s/SKILL.md" 'stages\.md.*Ask or decide|Ask or decide.*stages\.md'
done
rel=kit/skills/release/SKILL.md
has_in "release: local commits not on the remote dev branch" "$rel" 'not on the remote dev branch'
has_in "release: compares content with remote dev and production" "$rel" 'compare.*content.*(remote dev|production)'
has_in "release: drops them and says so in one line" "$rel" 'drops? the local commits.*one line'
has_in "release: no copy, no backup branch" "$rel" 'no copy and no backup branch'
has_in "release: content nowhere else is a question with what they change" "$rel" 'nowhere else.*what (the commits|they) change'
has_in "brief-reader checks decisions against Done when" kit/agents/brief-reader.md "decisions.*Done when.*contradict"

# Change 2: the wait helper.
for a in builder test-author reviewer; do
  has_in "$a names kit-bin/stages/wait" "kit/agents/$a.md" 'kit-bin/stages/wait --pid'
  has_in "$a names kit-bin/stages/wait --file" "kit/agents/$a.md" 'kit-bin/stages/wait --file'
done
for f in kit/agents/*.md kit/skills/*/SKILL.md; do
  hasnt_in "no sleep instruction" "$f" 'sleep [0-9$]|`sleep`' || true
done

# Change 3: every agent that commits checks its own last commit.
for a in builder test-author; do
  has_in "$a ends with check-commit HEAD" "kit/agents/$a.md" 'kit-bin/checks/check-commit HEAD'
  has_in "$a: the check may queue, expected" "kit/agents/$a.md" 'queue.*expected'
done
has_in "test-author: first red commit is the exception" kit/agents/test-author.md 'first, red commit.*test-first --red'
bs=kit/skills/build/SKILL.md
has_in "build: merge-fix builder ends with check-commit HEAD" "$bs" 'fixes only the merge.*check-commit HEAD'
has_in "build: every committing agent checks its last commit" "$bs" 'ends with `kit-bin/checks/check-commit HEAD`'
has_in "build: failed check on a test author's commit goes back to the test author" "$bs" 'fails on a test author.s commit goes back to that test author'

# Change 4: affected tests in the brief.
has_in "build: runs affected-tests before the brief" "$bs" 'kit-bin/gates/affected-tests.*before|Before you write the brief.*kit-bin/gates/affected-tests'
has_in "build: the section name" "$bs" 'Existing tests this change can break'
has_in "build: none form" "$bs" 'none \(affected-tests printed nothing\)'
has_in "build: runs brief-ready --slice before the test author" "$bs" 'brief-ready --slice.*before you start the test author'
has_in "build: nothing else changes only when the list is empty" "$bs" 'Nothing else changes.*only when the list is empty'
has_in "build: exception line states the neighbouring case" "$bs" 'names an exception also states the neighbouring case'
has_in "stages: affected tests rule" "$STAGES" 'Affected tests\.'
has_in "test-author updates listed tests first" kit/agents/test-author.md 'update those first'
has_in "test-author greps every test file in a fix round" kit/agents/test-author.md 'fix round, grep every test file'
has_in "builder runs the listed tests before the full check" kit/agents/builder.md 'before the full check.*one batch'
has_in "planning takes Must not break from affected-tests" kit/skills/planning/SKILL.md 'kit-bin/gates/affected-tests'

# Change 5: static checks on the test commit.
has_in "test-author runs static_checks before it reports" kit/agents/test-author.md 'static_checks.*before you report'
has_in "test-author: test-first --red refuses a failing test commit" kit/agents/test-author.md 'test-first --red.*refuses a test commit that fails'

# Change 6: slice order, one slice for small items.
for f in kit/skills/planning/SKILL.md kit/docs/principles/sequence-verifiable-units.md; do
  has_in "slice order: B goes first or one slice" "$f" 'tightens a rule.*still break.*B goes first.*one slice'
  has_in "scripts or config only is one slice" "$f" 'only scripts or config is (planned as )?one slice'
done

# Change 7: XS review on the standard tier, the reviewer's word cap.
has_in "stages: XS review on the standard tier" "$STAGES" 'XS review.*`standard` tier'
has_in "stages: short brief" "$STAGES" 'diff, the Done when.*Must not break.*slice.s tests'
has_in "stages: XS and S get one round, later ones on the owner's yes" "$STAGES" 'XS or S item gets one mandatory round.*Round '"$ROUND_SECOND"' and later need the owner.s yes'
has_in "build: XS and S get one round, later ones on the owner's yes" "$bs" 'XS or S item gets one mandatory round.*round '"$ROUND_SECOND"' and later need the owner.s yes'
has_in "stages: built code needs no plan go" "$STAGES" 'already committed on its branch.*no go needed \(already built\)'
has_in "build: built code needs no plan go" "$bs" 'already committed on its branch.*no go needed \(already built\)'
has_in "stages: built code runs check-commit first and skips test-first" "$STAGES" 'check-commit. runs on the branch head first and must pass.*Test-first: skipped'
has_in "build: built code runs check-commit first and skips test-first" "$bs" 'check-commit. on the branch head first.*must pass.*Test-first: skipped'
has_in "build: built code announces build-started" "$bs" 'announce `build-started` \(this path has no go\)'
has_in "stages: standalone code gets one reviewer round" "$STAGES" 'outside `/build` gets the same one round.*`reviewer` agent run standalone'
rules=kit/rules/AGENTS.global.md
has_in "global rules: code outside /build gets one reviewer round" "$rules" 'agent-kit\.json.*outside `/build` gets one `reviewer` round, unasked.*second needs my yes'
has_in "global rules why: evidence for the review rule" kit/rules/AGENTS.global.why.md 'server setup built from a plain request.*no review'
has_in "stages: item.md row names Tracker size, its writer and its reader" "$STAGES" 'item\.md.*`/build` at intake writes `Tracker size:`.*removes it when the tracker says M or larger.*only the `round-limit` hook reads'
has_in "build: intake writes Tracker size for XS and S" "$bs" 'Tracker size: <X> \(<date>\)'
has_in "build: Tracker size is removed when the tracker says M or larger" "$bs" 'Tracker size.*M or larger, remove that line'
hasnt_in "stages: no copy under the Size label" "$STAGES" 'Size: <X> \(tracker'
hasnt_in "build: no copy under the Size label" "$bs" 'Size: <X> \(tracker'
hasnt_in "stages: no limit of three" "$STAGES" 'limit of three'
has_in "build: XS reviewer gets the standard tier's model" "$bs" 'XS slice keeps its review.*kit-bin/models/model sonnet --tier standard'
has_in "build: clean first round ends the review" "$bs" 'clean first round ends the review'
has_in "reviewer: never drop a finding for the cap" kit/agents/reviewer.md 'Never drop a finding to fit'
has_in "reviewer: shorten first" kit/agents/reviewer.md 'shorten each finding first'
has_in "reviewer: first line says it ran over" kit/agents/reviewer.md 'first line says'
# round-limit agrees: it refuses round 3 and later, and round 2 of an XS or S item, so round 1 always passes.
rl=kit/hooks/round-limit/run.sh
readonly FIRST_GATED_ROUND=3 FIRST_GATED_ROUND_SMALL=2
has_in "round-limit gates from round 3" "$rl" "FIRST_GATED_ROUND=${FIRST_GATED_ROUND}"
has_in "round-limit gates an XS or S item from round 2" "$rl" "FIRST_GATED_ROUND_SMALL=${FIRST_GATED_ROUND_SMALL}"

# Change 8: restoring what a project pins needs no yes.
has_in "stages: restores what the project already pins" "$STAGES" 'restores what the project already pins without asking'
has_in "stages: lockfile, Playwright browser, version file" "$STAGES" 'lockfile.*Playwright.*version file'
has_in "stages: unpinned still needs a yes" "$STAGES" 'does not pin yet still needs the owner.s yes'
for f in kit/docs/blast-radius.md kit/skills/diagnosing-bugs/SKILL.md kit/skills/tdd/SKILL.md \
  kit/docs/principles/README.md; do
  hasnt_in "no ask-before-installing-anything" "$f" 'ask before installing|installing anything'
done
has_in "diagnosing-bugs: restores what is pinned, waits for a yes on the rest" kit/skills/diagnosing-bugs/SKILL.md 'Restore tools the project pins without asking.*wait for the owner.s yes'
has_in "tdd: restores what is pinned, waits for a yes on the rest" kit/skills/tdd/SKILL.md 'Restore a runner or package that the project already pins without asking.*wait for the owner.s yes'

# What the agent files say about check-commit, waits and who may edit what.
ta=kit/agents/test-author.md
has_in "test-author: no builder commit means test-first --red, no check-commit" "$ta" 'no builder commit exists.*test-first --red.*do not run `kit-bin/checks/check-commit`'
has_in "test-author: once a builder commit exists, check-commit HEAD" "$ta" 'builder commit exists.*end with `kit-bin/checks/check-commit HEAD`'
has_in "test-author: failure from own tests is its to fix" "$ta" 'caused by your own tests is yours to fix'
has_in "build: routing depends on a builder commit" "$bs" 'builder commit exists on the slice branch.*goes back to that test author'
has_in "test-author: static-checks fix is a new commit, no amend" "$ta" 'new commit with the `Stage: test` trailer \(never an amend\)'
has_in "stages: ask wins over take it" "$STAGES" '"ask" condition wins'
has_in "stages: owner-required yes stays" "$STAGES" 'never removes a yes.*Where the owner acts.*not a leftover.*merge into a long-lived branch.*production.*new tool or dependency.*one-way change.*the plan go'
has_in "stages: postponed choice is recorded once as Open with a default" "$STAGES" 'Open: <question>\? Default for now: <X>\..*not raised again.*waiting list.*stop block.*finding.*until the owner raises it.*yes the owner already gave is acted on and not asked for again'
has_in "release: compare content by tree or git cherry" "$rel" 'never subjects or item ids.*tree.*git cherry'
has_in "release: drop only from a clean worktree, ask on files" "$rel" 'Drop only from a clean worktree.*untracked.*ask the owner'
has_in "release: drop means detach or ff-only, never reset --hard" "$rel" 'git checkout --detach origin/<dev>.*git merge --ff-only.*never `git reset --hard`'
has_in "release: mixed case asks and names the released ones" "$rel" 'drop nothing.*already released'
has_in "stages: clean means Verdict merge, notes alone" "$STAGES" 'clean.*Verdict: merge. with no finding that needs a change; notes alone are clean'
has_in "build: clean means Verdict merge, notes alone" "$bs" 'clean.*Verdict: merge. with no finding that needs a change; notes alone are clean'
for f in "$STAGES" "$bs"; do
  has_in "XS brief names slice folder, handoff folder, base ref, review file path" "$f" 'slice folder, the handoff folder, the base ref and the review file path'
done
mt=kit/skills/mutation-testing/SKILL.md
has_in "mutation-testing: asks before a new tool, restores what the project pins" "$mt" 'Ask before you install a tool.*already names is not new: install it'
hasnt_in "mutation-testing: no blanket install ban" "$mt" 'Nothing gets installed'
hasnt_in "adversarial-tester: no stale blast-radius install cite" kit/skills/adversarial-tester/SKILL.md 'blast-radius.md. says to ask before installing'
has_in "playtest: questions to the owner follow Ask or decide" kit/skills/playtest/SKILL.md 'before any question to the owner, apply `kit-docs/stages.md`, "Ask or decide"'

[ "$fails" = 0 ] && echo "stage-rules-docs: all tests pass"
exit "$fails"
