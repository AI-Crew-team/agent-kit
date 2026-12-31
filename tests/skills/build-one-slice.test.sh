#!/usr/bin/env bash
# /build with the autoloop off builds one slice and names the next one. The build skill names every command of that way,
# the docs say what differs. Each check looks for the commands and the few fixed sentences, not for whole paragraphs.
# shellcheck disable=SC2016
# reads: kit/docs
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly BUILD=kit/skills/build/SKILL.md
readonly STAGES=kit/docs/stages.md
readonly T3=kit/docs/t3-handoff.md
readonly TOOLS_DOC=docs/reference/tools.md
readonly GUIDE=docs/guide.md
readonly NEEDS_ARGS=2

needs() {   # needs LABEL TEXT TOKEN...: TEXT is not empty and holds every token
  local label="$1" text="$2" t; shift "$NEEDS_ARGS"
  [ -n "$text" ] || { echo "  $label: the place to check was not found"; fails=$((fails+1)); return; }
  for t in "$@"; do contains "$label" "$t" "$text"; done
}
matches() {   # matches LABEL TEXT REGEX: some line of TEXT matches
  grep -qiE -- "$3" <<<"$2" || { echo "  $1: no line matches '$3'"; fails=$((fails+1)); }
}
section() { awk -v h="$2" '$0 == h { on = 1; next } on && /^## / && !/^## build done/ { exit } on' "$1"; }   # section FILE HEADING
skill="$(cat "$BUILD")"

needs "build inputs" "$(section "$BUILD" '## Inputs')" 'slice:<id>'
needs "build: slice: on an item without slices names /build" "$(grep -iE 'slice:.*(without|no) slices|(without|no) slices.*slice:' "$BUILD")" '/build <N>'
needs "build: the driver" "$skill" 'kit-bin/stages/slice-run' 'kit-bin/stages/build-order'
matches "build: the claim" "$skill" 'slice-run <N> --claim'
needs "build: the claim's flags" "$(grep -F -- '--claim' "$BUILD")" '--mode build' '--parent' '--worktree'
matches "build: the merge replaces git merge" "$skill" 'slice-run <N> --merge'
matches "build: what could start" "$skill" 'slice-run <N> --ready'
needs "build: taking a claim over" "$skill" '--take-over'
low="$(grep -F '**Context runs low** inside a slice' "$BUILD")"
needs "build: a slice out of context is given back" "$low" 'slice-run <N> --release <id>' '/build <N> slice:<id>'
matches "build: commit what is green before the release" "$low" 'commit.*--release'
# loop.stall is the wait only for a session that died without releasing its claim
stalls="$(awk '{ gsub(/\. /, ".\n"); print }' <<<"$low" | grep -F 'loop.stall')"
[ -z "$stalls" ] || ! grep -qviE -- 'die|without releas' <<<"$stalls" ||
  { echo "  build: waiting for loop.stall is still said of a session that released: $stalls"; fails=$((fails+1)); }
matches "build: the last merge prints finish" "$skill" '`finish`'
matches "build: a failed merge is repaired and merged again" "$skill" '--merge.*again'
needs "build: an item started the old way" "$skill" 'slice-run/run.json' 'build-progress.md'
needs "build: which tools build one slice" "$skill" 'T3CODE_THREAD_ID'
matches "build: tools that build all slices refuse slice:" "$skill" '(Grok|Antigravity).*slice:|slice:.*(Grok|Antigravity)'
matches "build: refused while the loop runs" "$skill" 'slice:.*loop (is )?run|loop (is )?run.*slice:'
needs "build: the loop's two words" "$skill" 'slices:briefs' 'slices:finish' 'slice-briefs.md' 'Integration branch: <branch>' 'Worktree: <path>'

stop="$(section "$BUILD" '## The stop block')"
matches "stop block: the slice heading" "$skill" 'build done: #<N> slice <[^>]+> <title>'
needs "stop block: review before continuing" "$skill" 'May run at the same time:' 'Waits:'
needs "stop block: nothing to run while others build" "$skill" 'The session that merges the last slice finishes the item.'
matches "stop block: the next slice" "$skill" '/build <N> slice:<[^>]+>'
needs "stop block: the parent's command" "$skill" 'kit-bin/stages/parent-command'
needs "stop block: a slice end opens no thread" "$stop" 'opens no thread'

stages="$(cat "$STAGES")"
needs "stages: sessions claim and merge slices" "$stages" 'slice:<' '--claim' '--merge'
matches "stages: the slice stop block" "$stages" 'build done: #<?N>? slice|slice <id> <title>'
readonly SLICE_END='(slice end|slice <id>|slice that is not the last|end of a slice)'
matches "t3 handoff: a slice end opens no thread" "$(cat "$T3")" "$SLICE_END.*(no thread|opens no)|(no thread|opens no).*$SLICE_END"
matches "tools reference: the tools that refuse slice:<id>" "$(cat "$TOOLS_DOC")" 'slice:.*refus|refus.*slice:'
needs "guide" "$(cat "$GUIDE")" 'slice:'
needs "changelog" "$(cat CHANGELOG.md)" 'slice:<id>'

[ "$fails" -eq 0 ] && echo "build-one-slice: all tests pass"
exit "$fails"
