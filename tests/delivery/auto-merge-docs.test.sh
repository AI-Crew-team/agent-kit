#!/usr/bin/env bash
# Auto-merge to the dev branch: the texts that tell a session and the owner how the delivery flow uses
# `kit-bin/landing/auto-land`. Text checks only: each one matches key tokens, not whole sentences, so any sensible wording passes.
# shellcheck disable=SC2016
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
readonly AUTO_MERGE_SECTION_MAX_WORDS=250
readonly WATCH_TIMEOUT_FLAG='--timeout 540'
readonly BASH_TIMEOUT_MS=600000
readonly EXIT_TIMED_OUT=3
readonly STEP_EIGHT_PATTERN='^8\. \*\*Merge'
readonly STEP_SEVEN_BLOCK="step 7 stop block"
cd "$src" || exit 1
k=kit
play="$k/skills/playtest/SKILL.md"; plan="$k/skills/planning/SKILL.md"; st="$k/docs/stages.md"
for f in "$play" "$plan" "$st" "$k/docs/blast-radius.md"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done

has() {   # has FILE REGEX LABEL
  grep -Eq -- "$2" "$1" || { echo "  $1: $3"; fails=$((fails+1)); }
}
# The playtest skill: records the request, labels it, and lands through auto-land --now in a project with the key.
has "$play" 'kit-bin/host/open-request --workflow --no-check --item' 'the change request is not opened and recorded with `open-request`'
has "$play" 'kit-bin/host/code-host label .* add wait-for-owner' 'no label command for `Wait for owner: yes`'
has "$play" 'Wait for owner: yes' 'does not read the `Wait for owner:` line of item.md'
has "$play" 'kit-bin/landing/auto-land --now' 'no `auto-land --now` landing'
has "$play" 'kit-bin/host/cr-watch .* --until green' 'does not wait for green checks before `auto-land --now`'
has "$play" 'merged <sha> \(item <N>\)' 'does not say the `merged` line ends the landing'
has "$play" 'waits: <reason>' 'does not say a `waits:` line lands nothing'
has "$play" 'auto_merge' 'does not name the `auto_merge` key'
has "$play" 'kit-bin/landing/auto-land --applies' 'does not ask `--applies` before it promises a merge'
has "$play" 'kit-bin/landing/auto-land --add' 'does not add the project to the auto-land list'
has "$play" 'kit-bin/landing/auto-land" --install-job' 'does not install the timer by the profile link'
has "$play" 'kit-bin/host/cr-record restart' 'does not restart the quiet hour before the stop block'
has "$play" 'Promise a merge only .*--applies.*cr-record owns' 'promises a merge without asking whether this clone owns the request'
has "$play" 'Where the hourly merge applies to this request \(.*--applies.*cr-record owns' 'the stop block promise does not need `cr-record owns`'
has "$play" 'No hourly merge \(.*--applies.*cr-record owns' 'no "Nothing merges by itself" form for a request this clone does not own'
has "$k/docs/change-requests.md" 'not opened by this machine.s agents' 'does not quote the waiting reason'
has "$st" 'cr-record owns' 'does not say a promise needs `cr-record owns`'
has "$k/templates/project/AGENTS.md" 'own agents opened' 'promises a merge for requests other clones opened'
has "$play" 'watch_pull_request' 'does not watch the request in T3 Code'
has "$play" 't3_thread_organize' 'does not settle the thread in T3 Code'
has "$play" 'A project with a `land` command\*\*, whether or not it takes part' 'does not run the `land` command in a project that takes part'
has "$play" 'A project with no `land` command\*\* \(no `land` key\), and it takes part' 'does not keep `auto-land --now` for a project with no `land` command only'
has "$play" 'code-host label <cr> add wait-for-owner` before anything else' 'does not hold the request before the `land` command runs'
has "$play" 'never runs the project.s `land` command, so checks' 'does not say the hourly merge skips the `land` command'
has "$st" 'never runs the project.s `land` command' 'does not say the hourly merge skips the `land` command'
# Review round: no literal backslash-n, and step 8's key part stands on its own.
if grep -Fq -- '\n' "$play"; then echo "  $play: holds a literal backslash-n"; fails=$((fails+1)); fi
# Here strings, not pipes: grep -q ends at its hit, and a printf that is still writing a long text then fails.
step8="$(grep -E "$STEP_EIGHT_PATTERN" "$play")"
for want in "$WATCH_TIMEOUT_FLAG" "$BASH_TIMEOUT_MS" 'Exit 0' 'Exit 1' "Exit $EXIT_TIMED_OUT" 'also when the owner typed' 'Why not ready' 'in such a project a one-way item merges like the rest'; do
  grep -Fq -- "$want" <<<"$step8" || { echo "  $play: step 8 lacks '$want'"; fails=$((fails+1)); }
done
grep -Eq 'not ready.*still stop' <<<"$step8" || { echo "  $play: step 8 does not say not ready still stops in a project with the key"; fails=$((fails+1)); }
! grep -Fq 'Cleaned:' <<<"$step8" || { echo "  $play: step 8 still prints a Cleaned: line (cleanup is silent)"; fails=$((fails+1)); }
# The owner's early word binds both cases: its sentence comes before the split, not only in the part without the key.
early="go on to the landing without stopping at the $STEP_SEVEN_BLOCK and ask nothing more"
split='In a project that takes part (exit 0 or 1)'
case "$step8" in *"$early"*"$split"*) ;; *) echo "  $play: the early-word sentence does not come before the split"; fails=$((fails+1));; esac
[ "$(grep -o -- "$early" <<<"$step8" | wc -l | tr -d ' ')" = 1 ] || { echo "  $play: the early-word sentence is not stated exactly once"; fails=$((fails+1)); }
if grep -Eq '/auto-ship`?[^.]*auto-land --now' "$st"; then echo "  $st: says /auto-ship runs auto-land"; fails=$((fails+1)); fi
# The planning skill writes the line, beside the Mutation line, only on the owner's ask.
has "$plan" 'Wait for owner: yes \(/planning, <date>\)' 'does not write the `Wait for owner:` line'
has "$plan" '(/auto-ship|fast tracks?).*never write it' 'does not say the fast tracks never write it'
# stages.md: the new section and each condition in it.
has "$st" '^## Auto-merge to the dev branch$' 'no section "Auto-merge to the dev branch"'
# The hourly merge is off without the key, and no text still says otherwise.
for f in "$play" "$st" "$k/docs/project-adapter.md" "$k/docs/new-machine.md" "$k/README.md" "$k/templates/project/AGENTS.md" "$k/skills/scaffold/SKILL.md" "$k/skills/scaffold/references/adapt.md"; do
  has "$f" 'auto_merge.*(is|means) off|([Oo]ff|off \(.*) (without|unless) .*auto_merge|off without the key' 'does not say the hourly merge is off without the `auto_merge` key'
done
on="$(grep -rnE 'hourly merge[^.]*(is )?on (by default|for every project)|On for every project|[Nn]o( `auto_merge`)? key means `\{|unless a project sets `"auto_merge": false`' "$k" | grep -vE '/ADAPTATION\.md:' || true)"
[ -z "$on" ] || { echo "  these lines still say the hourly merge is on by default: $on"; fails=$((fails+1)); }
sec="$(sed -n '/^## Auto-merge to the dev branch$/,/^## Handoffs$/p' "$st")"
for want in 'auto_merge' '"auto_merge": false' '--applies' 'checks are green' 'wait-for-owner' 'open question' 'playtest-verdict' 'after_minutes' 'auto-land --now' 'auto-land --dry-run' \
  'auto-land.jsonl' 'administrators' 'Pipelines must succeed' 'one-way' '/release'; do
  grep -Fq -- "$want" <<<"$sec" || { echo "  $st: the auto-merge section lacks '$want'"; fails=$((fails+1)); }
done
ask="$(sed -n '/^## Ask or decide$/,/^## The autoloop$/p' "$st")"
for want in 'AskUserQuestion' 'label <cr> add wait-for-owner' 'holds nothing'; do
  grep -Fq -- "$want" <<<"$ask" || { echo "  $st: \"Ask or decide\" lacks '$want'"; fails=$((fails+1)); }
done
words="$(printf '%s\n' "$sec" | grep -v '^## ' | wc -w | tr -d ' ')"
[ "$words" -le "$AUTO_MERGE_SECTION_MAX_WORDS" ] || { echo "  $st: the auto-merge section has $words words, want at most $AUTO_MERGE_SECTION_MAX_WORDS"; fails=$((fails+1)); }
has "$st" 'only `/playtest`, `/auto-ship` and `kit-bin/landing/auto-land` announce `landed`' '"Moments" does not name auto-land as a `landed` announcer'
# /auto-ship sets the label only for an owner check (a request with an entry under `## Only you can check` is held); /approve-ship
# always sets it (ship-docs.test.sh). Neither writes the item's `Wait for owner:` line, which is the owner's.
if grep -Ei 'label <cr> add wait-for-owner' "$k/skills/auto-ship/SKILL.md" | grep -vq 'Only you can check'; then
  echo "  $k/skills/auto-ship/SKILL.md: adds wait-for-owner outside an owner check"; fails=$((fails+1)); fi
for f in "$k/skills/auto-ship/SKILL.md" "$k/skills/approve-ship/SKILL.md"; do
  if grep -q 'Wait for owner: yes' "$f"; then echo "  $f: a fast track writes the owner's Wait for owner line"; fails=$((fails+1)); fi
done
grep -Eq 'auto_merge' "$k/docs/blast-radius.md" || { echo "  blast-radius.md: does not say a one-way item still auto-merges into the dev branch"; fails=$((fails+1)); }

if [ "$fails" = 0 ]; then echo "auto-merge-docs: all tests pass"; else echo "auto-merge-docs: $fails failed"; fi
exit "$fails"
