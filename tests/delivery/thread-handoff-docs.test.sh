#!/usr/bin/env bash
# The text the thread handoff needs in the docs. Text checks on stable facts only: file names, the setting name, a token
# that must appear near another. No whole sentences, so any sensible wording passes. The behaviour is tested in
# stages/thread-handoff, loop, loop-codex and the next-step hook.
#   - kit/docs/t3-handoff.md is the one home of the rule; stages.md and the planning, build and playtest skills point to it where they
#     print the next command and do not contradict it; the release skill says it never opens a thread (Done when 5).
#   - The setting `thread_handoff` and its default (off) are in new-machine.md and the kit README (Done when 6).
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly SHIFT_LABEL_AND_SOURCE=2
readonly CONTEXT_LINES=3   # a default may sit a few lines after the setting's name
k=kit
doc="$k/docs/t3-handoff.md"; stages="$k/docs/stages.md"; newm="$k/docs/new-machine.md"; readme="$k/README.md"
plan="$k/skills/planning/SKILL.md"; build="$k/skills/build/SKILL.md"; play="$k/skills/playtest/SKILL.md"; rel="$k/skills/release/SKILL.md"
for f in "$doc" "$stages" "$newm" "$readme" "$plan" "$build" "$play" "$rel"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done

hasf() { grep -qF -- "$2" "$3" || { echo "  $1: lacks '$2'"; fails=$((fails+1)); }; }                  # hasf LABEL FIXED FILE
lacksf() { ! grep -qF -- "$2" "$3" || { echo "  $1: still has '$2'"; fails=$((fails+1)); }; }            # lacksf LABEL FIXED FILE
needs_line() { local label="$1" f="$2" out p; shift "$SHIFT_LABEL_AND_SOURCE"; out="$(cat "$f")"; for p in "$@"; do out="$(grep -Ei -- "$p" <<<"$out")"; done; [ -n "$out" ] || { echo "  $label: no line of $f matches all of: $*"; fails=$((fails+1)); }; }

# --- t3-handoff.md ---------------------------------------------------------------------------------------------------------------
hasf "t3-handoff: names the script" 'stages/thread-handoff' "$doc"
hasf "t3-handoff: names the setting" 'thread_handoff' "$doc"
hasf "t3-handoff: names the launch call" 't3_thread_launch' "$doc"
hasf "t3-handoff: names the settle call" 't3_thread_organize' "$doc"
hasf "t3-handoff: names the pass-on call" 't3_thread_send' "$doc"
hasf "t3-handoff: has the section the skills name" '## Decide it once' "$doc"
hasf "t3-handoff: names the command that sets it" 'thread-handoff --set true' "$doc"
hasf "t3-handoff: names the hold label" 'wait-for-owner' "$doc"
needs_line "t3-handoff: an open question is no reason to hold back" "$doc" 'open question' 'no reason|never|not'
needs_line "t3-handoff: /release is never started by itself" "$doc" '/release' 'never'
needs_line "t3-handoff: the one reason to hold back is a base that lacks files" "$doc" 'base' 'missing|lack'
needs_line "t3-handoff: a failed launch keeps the normal Run next" "$doc" 'run next' 'fail'

# --- the old wording is gone, from every doc and skill ---------------------------------------------------------------------------
for f in "$doc" "$stages" "$newm" "$readme" "$plan" "$build" "$play" "$rel" "$k"/docs/*.md; do
  [ -f "$f" ] || continue
  lacksf "old wording in $f" 'holds nothing the owner must do first' "$f"
  lacksf "old wording in $f" 'only when a thread call fails' "$f"
done

# --- stages.md and the skills point to it where they print the next command --------------------------------------------------------
hasf "stages.md points to t3-handoff.md" 't3-handoff.md' "$stages"
hasf "stages.md names the setting" 'thread_handoff' "$stages"
for f in "$doc" "$stages"; do needs_line "$f: the stop block names an undecided setting" "$f" 'thread-handoff:' 'stderr' 'undecided' 'review before continuing'; done
for f in "$plan" "$build" "$play"; do
  hasf "$f points to t3-handoff.md" 't3-handoff.md' "$f"
  hasf "$f names the script" 'stages/thread-handoff' "$f"
  needs_line "$f: an undecided setting is asked at intake" "$f" 'before any (other )?work' 'stages/thread-handoff' 'Decide it once'
done
hasf "release skill points to t3-handoff.md" 't3-handoff.md' "$rel"
needs_line "release skill: it opens no thread and starts nothing by itself" "$rel" 'thread|by itself' 'never|no stage|not|opens no'

# --- the setting and its default are documented ------------------------------------------------------------------------------------
for f in "$newm" "$readme"; do
  hasf "$f names the setting" 'thread_handoff' "$f"
  [ -n "$(grep -A"$CONTEXT_LINES" -F -- 'thread_handoff' "$f" | grep -Ei -- '(default|off|false|without)')" ] || { echo "  $f: the default of thread_handoff (off) is not near its name"; fails=$((fails+1)); }
done
hasf "new-machine.md names the settings file" 'settings.json' "$newm"
needs_line "new-machine.md: the setting needs a T3 Code thread" "$newm" 'thread_handoff' 'T3'

[ "$fails" = 0 ] && echo "thread-handoff-docs: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
