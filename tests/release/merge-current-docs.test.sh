#!/usr/bin/env bash
# /release step 7 runs the static preflight `kit-bin/checks/project-checks . --only release-merge-current` before it opens the
# change request, and again on the owner's word before it runs `code_host.merge`. /release requires a configured
# `code_host.merge`: the check itself skips a project with none (exit 2), so the skill must stop on that, not read it as a pass.
# project-adapter.md tells the project what to copy and says what the check accepts and rejects. Reads the kit's docs only.
# The check's behaviour is tested in tests/project-checks/release-merge-current.test.sh.
source "$(dirname "$0")/../lib/lib.sh"
readonly STEP_CHANGE_REQUEST=7
readonly GAP=200
k="$src/kit"
r="$k/skills/release/SKILL.md"
adapter_doc="$k/docs/project-adapter.md"
cmd='kit-bin/checks/project-checks . --only release-merge-current'
step() { awk -v n="$1" '/^## Steps/ { on = 1 } on && $0 ~ "^" n "\\. " { print; exit }' "$r"; }
matches() { grep -Eq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }   # matches LABEL ERE TEXT

s7="$(step "$STEP_CHANGE_REQUEST")"
[ -n "$s7" ] || { echo "  release step $STEP_CHANGE_REQUEST not found"; fails=$((fails+1)); }
rerun='rerun the preflight'   # the sentence that opens the part of step 7 that runs on the owner's word
before_word="${s7%%"$rerun"*}"
after_word="${rerun}${s7#*"$rerun"}"
[ "$before_word" != "$s7" ] || { echo "  release step 7 has no '$rerun' part"; fails=$((fails+1)); }

# --- before anything is opened: a configured command, then the preflight, from the project root -----------------------------------
contains "release step 7 runs the preflight" "$cmd" "$before_word"
matches "release step 7 requires a configured code_host.merge" 'require a configured `code_host.merge`' "$before_word"
matches "release step 7 runs the preflight from the project root" 'project root.{0,'"$GAP"'}project-checks \. --only release-merge-current' "$before_word"
matches "release step 7 stops on a failed preflight and shows the migration" 'Stop on a failure.{0,'"$GAP"'}migration' "$before_word"
matches "release step 7 says the check does not run the script" '(reads|read) the script without (invoking|running|executing) it' "$before_word"
matches "release step 7 records the configured command" 'Record the configured command' "$before_word"
first_check="${before_word%%"$cmd"*}"
lacks "release step 7: the preflight comes before git fetch" "git fetch" "$first_check"
lacks "release step 7: the preflight comes before the request is opened" "code_host.open" "$first_check"
lacks "release step 7: the preflight comes before the late-line check" "playtest-verdict" "$first_check"
# the skill must not treat the check's skip (no adapter, no merge key) as a pass: only a configured command passes
matches "release step 7: a project with no code_host.merge stops the release" '(require|requires|required|missing|stop).{0,'"$GAP"'}code_host.merge|code_host.merge.{0,'"$GAP"'}(missing|not configured|stop)' "$before_word"

# --- on the owner's word: the preflight again, then the merge --------------------------------------------------------------------
matches "release step 7 reruns it from the project root" 'rerun the preflight from the project root' "$after_word"
matches "release step 7 reruns it on the owner's word" "[Oo]n the owner's word, rerun the preflight" "$s7"
matches "release step 7 stops when the rerun fails" 'stop if it fails' "$after_word"
matches "release step 7 stops when the configured command changed" 'configured command changed' "$after_word"
matches "release step 7: the rerun comes before code_host.merge runs" 'rerun the preflight.{0,'"$GAP"'}Then run .code_host.merge' "$after_word"
# step 7 pins the merge to the reviewed commit and runs the adapter command with the request ID and --expected-head
contains "release step 7 runs the merge with --expected-head" "--expected-head" "$after_word"

# --- the project's side: what to copy, what the check accepts and rejects ----------------------------------------------------------
contains "project-adapter.md names the preflight" "$cmd" "$(cat "$adapter_doc")"
adapter_merge="$(grep -F -- '`merge ID --expected-head SHA`' "$adapter_doc" | head -n 1)"
[ -n "$adapter_merge" ] || { echo "  project-adapter.md has no entry for 'merge ID --expected-head SHA'"; fails=$((fails+1)); }
contains "project-adapter.md: copy the current script for your host" "templates/project/code-hosts/" "$adapter_merge"
contains "project-adapter.md: to scripts/code-host.sh" "scripts/code-host.sh" "$adapter_merge"
contains "project-adapter.md: set code_host.merge to the bash command" 'bash scripts/code-host.sh merge' "$adapter_merge"
matches "project-adapter.md: unmodified copies are accepted" 'accepts unmodified copies' "$adapter_merge"
matches "project-adapter.md: old copies are rejected" 'rejects old copies' "$adapter_merge"
matches "project-adapter.md: wrappers are rejected" 'wrappers' "$adapter_merge"
matches "project-adapter.md: custom merge scripts are rejected" 'custom merge scripts' "$adapter_merge"
matches "project-adapter.md: without running them" 'without running them' "$adapter_merge"

[ "$fails" -eq 0 ] || exit 1   # not exit $fails: a count of 256 would read as 0
exit 0
