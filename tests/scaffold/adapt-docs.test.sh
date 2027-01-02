#!/usr/bin/env bash
# The text of /scaffold for an existing project. SKILL.md, references/adapt.md (new), references/options.md.
# Text checks only: nothing is run, nothing is written outside a mktemp folder. The line count of SKILL.md (under 100) and the
# skill lint stay in tests/scaffold/stacks.test.sh; the script's side is in tests/scaffold/adapt.test.sh.
source "$(dirname "$0")/../lib/lib.sh"
readonly SKILL_MAX_LINES=100
sk="$src/kit/skills/scaffold"
skill="$sk/SKILL.md"
adapt="$sk/references/adapt.md"
options="$sk/references/options.md"
bad() { echo "  $1"; fails=$((fails+1)); }

# first_line FILE TEXT: the number of the first line holding TEXT (empty when none)
first_line() { grep -nF -- "$2" "$1" | head -1 | cut -d: -f1; }

[ -f "$skill" ] || { bad "$skill does not exist"; exit 1; }
[ -f "$adapt" ] || bad "references/adapt.md does not exist (the adapt steps live there, SKILL.md stays under 100 lines)"

# SKILL.md: the mode comes first, the owner decides, the adapt steps are one link away
desc="$(awk 'NR == 1 && $0 == "---" {f=1; next} f && $0 == "---" {exit} f && /^description:/' "$skill")"
grep -qi 'existing' <<<"$desc" || bad "SKILL.md description does not say /scaffold also adapts an existing project"
grep -qF 'references/adapt.md' "$skill" || bad "SKILL.md does not name references/adapt.md"
grep -qF 'This folder already has a project. I will adapt it to the kit and create nothing new. Is that right?' "$skill" "$adapt" 2>/dev/null ||
  bad "no file says: This folder already has a project. I will adapt it to the kit and create nothing new. Is that right?"
grep -qiE 'never (switch|chang)[a-z]* (the )?mode|(does not|never) (switch|choose)[a-z]* (the |a )?mode' "$skill" "$adapt" 2>/dev/null ||
  bad "no file says the skill never switches mode on its own (the owner's answer decides)"
grep -qi 'needs a git repository' "$skill" "$adapt" 2>/dev/null || bad "no file says adapt mode needs a git repository"
grep -qF 'git init' "$skill" "$adapt" 2>/dev/null || bad "no file gives the command git init for a folder with files and no repository"
grep -qF 'make a first commit' "$skill" "$adapt" 2>/dev/null || bad "no file says a repository with no commit needs 'make a first commit' for the committed layout"

if [ -f "$adapt" ]; then
  # the isolation rule changes for adapt mode only: the project's own files
  for w in 'task runner' '.gitignore' 'agent-kit.json' 'instructions file'; do
    grep -qiF -- "$w" "$adapt" || bad "adapt.md does not name $w among the project's own files the skill reads"
  done
  grep -qi 'no other project' "$adapt" || bad "adapt.md does not say the skill reads no other project"
  # the ten steps, in order, by the question or sentence each one holds
  prev=0
  for q in \
    "May the kit's files be committed to this repository?" \
    "dev branch" \
    "runtime_paths" \
    "Does this project already track its work somewhere?" \
    "name similarity" \
    "May sessions write to the tracker themselves?" \
    "Which value means XS, S, M, L, XL?" \
    "Shall I file an item for a module-by-module mutation baseline of the existing code?" \
    "Is this right and complete?"; do
    n="$(first_line "$adapt" "$q")"
    if [ -z "$n" ]; then bad "adapt.md has no line with: $q"; continue; fi
    [ "$n" -gt "$prev" ] || bad "adapt.md: '$q' (line $n) comes before an earlier step (line $prev)"
    prev="$n"
  done
  for m in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
    grep -qF -- "$m" "$adapt" || bad "adapt.md does not name the moment $m (the table has one row per moment)"
  done
  # step 4 proposes the six default statuses (backlog, to-do, in-progress, review, merged, done) and none of the dropped defaults
  default_line="$(grep -i 'propose the default' "$adapt" | head -n 1 || true)"
  [ -n "$default_line" ] || bad "adapt.md has no line proposing the default statuses"
  if [ -n "$default_line" ]; then
    grep -qi 'six' <<<"$default_line" || bad "adapt.md does not say six default statuses: $default_line"
    for st in backlog to-do in-progress review merged "done"; do
      grep -qF -- "\`$st\`" <<<"$default_line" || bad "adapt.md default status list lacks \`$st\`"
    done
    for old in planning dev-testing ready-for-release; do
      ! grep -qF -- "\`$old\`" <<<"$default_line" || bad "adapt.md default status list still has \`$old\`"
    done
  fi
  grep -qi "I'm not sure" "$adapt" || bad "adapt.md does not say what \"I'm not sure\" writes (the template's placeholder)"
  grep -qi 'not set' "$adapt" || bad "adapt.md does not say a placeholder is listed in the hand-over as not set"
  grep -qi 'one question per message' "$adapt" "$skill" || bad "no file says one question per message in adapt mode"
  grep -qi 'secret' "$adapt" || bad "adapt.md does not say the skill never asks for a secret in the chat"
  grep -qF 'kit-setup' "$adapt" || bad "adapt.md does not name the branch kit-setup"
  grep -qiE 'git merge|merge it' "$adapt" || bad "adapt.md does not tell how the owner merges kit-setup"
  grep -qi 'migrate_old_keys' "$adapt" || bad "adapt.md does not say the answers field migrate_old_keys holds the owner's yes to removing set_status and release_items"
  grep -qiE 'set_status' "$adapt" || bad "adapt.md does not name the old tracker.set_status key the migration replaces"
  grep -qiE 'private/' "$adapt" || bad "adapt.md does not describe the private layout"
  grep -qF 'CLAUDE.local.md' "$adapt" || bad "adapt.md does not name CLAUDE.local.md for the private layout"
  grep -qiE 'MCP' "$adapt" || bad "adapt.md does not say moments get agent: values when MCP tools exist"
  # the baseline is a question, not a script step
  ! grep -qiE '(scaffold\.sh|the script)[^.]*baseline' "$adapt" || bad "adapt.md makes the baseline a script step; it is a question that files an item through tracker.new"
  grep -qF 'tracker.new' "$adapt" || bad "adapt.md does not say a yes to the baseline files the item through tracker.new"
fi

# options.md: the tracker questions both modes share
if [ -f "$options" ]; then
  for q in "May sessions write to the tracker themselves?" "Which value means XS, S, M, L, XL?"; do
    grep -qF -- "$q" "$options" || bad "options.md does not hold the shared tracker question: $q"
  done
  grep -qi 'slice' "$options" || bad "options.md does not say what a slice will be in the chosen tracker (question 8)"
  grep -qiE 'ask' "$options" && grep -qiE 'never' "$options" && grep -qiE 'auto' "$options" || bad "options.md does not give the three write modes (auto, ask, never)"
  grep -qiE 'recommend[a-z]*:? .*ask|ask[^.]*recommend' "$options" || bad "options.md does not recommend ask for an existing tracker other people use"
fi

# new mode keeps its own steps and reaches the shared tracker questions
grep -qF 'references/options.md' "$skill" || bad "SKILL.md does not name references/options.md"
grep -qiE 'no tracker yet' "$skill" "$options" 2>/dev/null || bad "no file says new mode's tracker questions expect 'no tracker yet' as the usual answer"

# The audit section of adapt.md and the line in SKILL.md
if [ -f "$adapt" ]; then
  aud="$(awk '/^## Audit/ {f=1; print; next} f && /^## / {exit} f' "$adapt")"
  [ -n "$aud" ] || bad "adapt.md has no '## Audit' heading"
  for m in 'past end of support' 'known vulnerability' 'secret' 'lockfile' 'automated check' improvement small large 'scripts/audit.sh'; do
    grep -qiF -- "$m" <<<"$aud" || bad "adapt.md Audit section lacks: $m"
  done
  grep -qiE 'small only when[^.]*check passes|check passes[^.]*small' <<<"$aud" || bad "adapt.md Audit: no line saying a tool replacement counts as small only when the project's check passes"
  grep -qiE 'revert' <<<"$aud" && grep -qiE 'tracker item' <<<"$aud" || bad "adapt.md Audit: does not say a failed replacement is reverted with a tracker item"
  grep -qiE "large[^.]*(yes|ask|after)[^.]*(item|tracker)|(item|tracker)[^.]*after[^.]*yes" <<<"$aud" || bad "adapt.md Audit: does not say large findings become tracker items only after the person's yes"
  grep -qiE 'non-technical' <<<"$aud" && grep -qiE 'plain words' <<<"$aud" && grep -qiE 'one at a time' <<<"$aud" && grep -qiE 'risk' <<<"$aud" && grep -qiE 'cost' <<<"$aud" || bad "adapt.md Audit: the non-technical track is not described (plain words, one at a time, risk, rough cost)"
  grep -qiE 'asked before|ask[^.]*before[^.]*(fil|item)' <<<"$aud" || bad "adapt.md Audit: does not say the person is asked before anything is filed"
fi
grep -qF 'scripts/audit.sh' "$skill" || bad "SKILL.md does not name scripts/audit.sh"
[ "$(wc -l <"$skill")" -le "$SKILL_MAX_LINES" ] || bad "SKILL.md is over 100 lines"

[ "$fails" -eq 0 ] || exit 1
exit 0
