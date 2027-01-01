#!/usr/bin/env bash
# cleanup is silent. The global rule says to clean up unasked, say nothing, never list leftovers, kept worktrees or
# what was cleaned, never hand over a command that removes them, and to speak up only for a process or file the agent cannot place.
# The stage docs and skills print no `Cleaned:` line, no `kept` line and no leftover in a stop block or last message; a worktree
# the machine setting leaves in place (a `finished worktree` line) is still named by the stage that listed it.
# Text checks match key tokens, not whole sentences, so any sensible wording passes.
source "$(dirname "$0")/../lib/lib.sh"
readonly GAP_CLAUSE=160
readonly GAP_SENTENCE=240
readonly GAP_CLOSE=40
readonly MIN_DIGITS=2
readonly RULE_BYTES_CAP=4193   # the rules file as it stood before A9: the cleanup rule gets no longer than it is now
readonly RULE_LINES_CAP=36
readonly FRESH_MINUTES=15 KEEP_HOURS=4
cd "$src" || exit 1
k=kit
rules="$k/rules/AGENTS.global.md"; why="$k/rules/AGENTS.global.why.md"; st="$k/docs/stages.md"
tpl="$k/templates/project/AGENTS.md"
stages="planning build playtest release auto-ship"

has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }      # has LABEL ERE TEXT (case-insensitive)
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
hasf() { grep -qF -- "$2" <<<"$3" || { echo "  $1: lacks '$2'"; fails=$((fails+1)); }; }            # has LABEL FIXED-TEXT TEXT
hasntf() { ! grep -qF -- "$2" <<<"$3" || { echo "  $1: still has '$2'"; fails=$((fails+1)); }; }
flat() { tr '\n' ' ' <"$1"; }
for f in "$rules" "$why" "$st" "$tpl"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done
for s in $stages; do [ -f "$k/skills/$s/SKILL.md" ] || { echo "  $k/skills/$s/SKILL.md does not exist"; fails=$((fails+1)); }; done

# --- B4: the global rule -------------------------------------------------------------------------------------------------------------
R="$(flat "$rules")"
has "rule: clean up unasked" 'clean[^.]{0,'"$GAP_CLAUSE"'}(unasked|without asking)|(unasked|without asking)[^.]{0,'"$GAP_CLAUSE"'}clean' "$R"
has "rule: say nothing about it" '(say|says|saying|print|report|mention)[^.]{0,'"$GAP_CLOSE"'}nothing|nothing (about|of) it|without a word|no word|never (say|mention|report)' "$R"
has "rule: what a tool keeps, a later sweep takes" '(later|next|another)[^.]{0,'"$GAP_SENTENCE"'}sweep|sweep[^.]{0,'"$GAP_SENTENCE"'}(later|next time|takes)' "$R"
has "rule: never list leftovers" 'never[^.]{0,'"$GAP_SENTENCE"'}(leftover|left over|what (is|was) left)' "$R"
has "rule: ...nor kept worktrees" 'never[^.]{0,'"$GAP_SENTENCE"'}(kept|keeps|left)[^.]{0,'"$GAP_CLOSE"'}worktree|never[^.]{0,'"$GAP_SENTENCE"'}worktrees?[^.]{0,'"$GAP_CLOSE"'}(kept|left|keeps)' "$R"
has "rule: ...nor what was cleaned" 'never[^.]{0,'"$GAP_SENTENCE"'}(what (was|you|it) (cleaned|removed|stopped)|cleaned)' "$R"
has "rule: never give a command that removes them" 'never[^.]{0,'"$GAP_SENTENCE"'}(give|hand|send|end with|print|offer)[^.]{0,'"$GAP_SENTENCE"'}(command|`!`)' "$R"
has "rule: speak up only for a process or file you cannot place" '(only|unless)[^.]{0,'"$GAP_SENTENCE"'}(process|file)[^.]{0,'"$GAP_SENTENCE"'}(place|identify|recogni[sz]e|know|yours)[^.]{0,'"$GAP_SENTENCE"'}decision' "$R"
hasnt "rule: no more '! command for a refused removal'" 'refused removal' "$R"
hasnt "rule: no more 'running it is my yes' for a removal" 'end with one `!` command' "$R"
hasnt "rule: leftovers no longer go the way the next rule says" 'Leftovers go the way the next rule' "$R"
has "rule: still routes temp paths through scratch-clean" 'kit-bin/stages/scratch-clean' "$R"
has "rule: still routes finished worktrees through sweep --landed" 'kit-bin/landing/sweep --landed' "$R"
has "rule: merged branches are deleted" 'merged[^.]{0,'"$GAP_SENTENCE"'}branch(es)?[^.]{0,'"$GAP_SENTENCE"'}(delet|remov|go)|(delet|remov)[^.]{0,'"$GAP_SENTENCE"'}merged[^.]{0,'"$GAP_CLOSE"'}branch' "$R"
hasnt "rule: no more 'Keep branches'" 'keep branches' "$R"
[ "$(wc -c <"$rules" | tr -d ' ')" -le "$RULE_BYTES_CAP" ] || { echo "  $rules: $(wc -c <"$rules" | tr -d ' ') bytes; the rule must get no longer than it is (cap $RULE_BYTES_CAP)"; fails=$((fails+1)); }
[ "$(wc -l <"$rules" | tr -d ' ')" -le "$RULE_LINES_CAP" ] || { echo "  $rules: more than $RULE_LINES_CAP lines"; fails=$((fails+1)); }
# The why file's row: the evidence in general words (no counts), the new reason named.
row="$(grep -E '^\| Clean up after each piece of work' "$why")"
[ -n "$row" ] || { echo "  $why: the row 'Clean up after each piece of work' is gone"; fails=$((fails+1)); }
has "why row: the owner got handed removals" 'handed|hand(ed)? (back|over)|`!` command|asked (the owner|him|her|them) to run|owner had to run' "$row"
has "why row: refusals were the cause" 'refus' "$row"
has "why row: names the holding folder or the later sweep" 'held|holding|later sweep|sweep' "$row"
hasnt "why row: no counts, general words only" '[0-9]{'"$MIN_DIGITS"',}|hundred|nine days' "$row"
hasnt "why row: the old 'only a refused removal ends as one' is gone" 'only a refused removal ends as one' "$row"

# --- the yes and the cleanup rule agree: temp things and the agent's own work need none ---------------------------------------------
has "rule: the yes covers processes not started, the owner's files and unknown origin" '(kill|delete|prune)[^.]*process you (did not|didn.t) start[^.]*(my|the owner.s) files[^.]*unknown origin[^.]*wait for my yes' "$R"
has "rule: temporary things of this work need no yes" 'temporary things[^.]*work made[^.]*no yes' "$R"
has "rule: still kills by PID, never by pattern" 'kill by PID, never by pattern' "$R"
hasnt "rule: no more yes before killing or deleting anything" 'delete or prune anything' "$R"
has "rule: a refused rm -r is not the owner's no" 'refused .rm -r.[^.]{0,'"$GAP_CLOSE"'}not? (my|the owner.s) no|refused .rm -r. isn.t my no' "$R"
has "rule: ignored build output stays and goes with its worktree, unmentioned" 'ignored build output[^.]*worktree[^.]*(mention|ask)' "$R"
hasnt "rule: build output is not handed to scratch-clean" 'build output[^.]{0,'"$GAP_CLOSE"'}scratch-clean' "$R"
# The agents and the skill that make temp folders carry one line, word for word.
readonly TEMP_LINE='When done, remove the temp folders you made with `kit-bin/stages/scratch-clean PATH...` (`kit-bin` is in the agent config folder), without asking and without mentioning it; `rm -r` is refused.'
for f in "$k"/agents/{reviewer,builder,test-author,manual-tester}.md "$k/skills/adversarial-tester/SKILL.md"; do
  hasf "$f: removes its temp folders with scratch-clean" "$TEMP_LINE" "$(cat "$f")"
done
hasf "diagnosing-bugs: names scratch-clean for its temp folders" 'kit-bin/stages/scratch-clean PATH...' "$(cat "$k/skills/diagnosing-bugs/SKILL.md")"

# --- B5: no Cleaned: line, kept line or leftover in a stop block or last message ------------------------------------------------------
for f in "$st" "$tpl" $(for s in $stages; do ls "$k/skills/$s/"*.md; done); do
  hasntf "$f: no Cleaned: line" 'Cleaned:' "$(flat "$f")"
done
S="$(flat "$st")"
hasnt "stages.md: no 'one Cleaned line' for a stage that cleans" 'prints one .?Cleaned' "$S"
hasnt "stages.md: a kept line no longer goes into the stop block" '.kept. or .finished worktree. line goes into the stop block|kept.{0,'"$GAP_CLOSE"'}goes into the stop block' "$S"
hasnt "stages.md: real work is no longer named once" 'real work[^.]{0,'"$GAP_CLAUSE"'}named once|named once' "$S"
has "stages.md: cleanup runs without asking" 'cleanup[^.]{0,'"$GAP_SENTENCE"'}(without asking|silent)|(without asking|silent)[^.]{0,'"$GAP_SENTENCE"'}clean' "$S"
has "stages.md: a worktree the setting leaves in place is still named (finished worktree)" 'finished worktree' "$S"
has "stages.md: ...by the stage that listed it, under Review before continuing" 'finished worktree[^.]{0,'"$GAP_SENTENCE"'}(stop block|review before continuing)|(stop block|review before continuing)[^.]{0,'"$GAP_SENTENCE"'}finished worktree' "$S"
hasnt "stages.md: the stop-block template has no Cleaned line" '^Cleaned' "$(cat "$st")"

for s in build playtest release; do
  F="$(flat "$k/skills/$s/SKILL.md")"
  hasnt "$s: no Cleaned: line in the stop block" 'Cleaned:' "$F"
  hasnt "$s: real work is no longer named once" 'real work[^.]{0,'"$GAP_CLAUSE"'}named once|named once' "$F"
  hasnt "$s: no leftover in the stop block" 'leftovers?[^.]{0,'"$GAP_CLAUSE"'}(stop block|last message)|(stop block|last message)[^.]{0,'"$GAP_CLAUSE"'}leftovers?' "$F"
done
for s in planning build playtest release; do
  has "$s: still starts with sweep --landed" 'kit-bin/landing/sweep --landed' "$(flat "$k/skills/$s/SKILL.md")"
done
A="$(flat "$k/docs/ship-workflow.md")"
hasntf "ship workflow: the last message has no Cleaned: part" 'Cleaned:' "$A"
has "ship workflow: the last message keeps the rest (CR link, tracker lines)" 'Tracker:' "$A"
has "playtest: still stops the preview and the recorded processes through started" 'kit-bin/stages/started stop' "$(flat "$k/skills/playtest/SKILL.md")"
has "build: still stops recorded processes through started" 'kit-bin/stages/started stop' "$(flat "$k/skills/build/SKILL.md")"

# The project template: the sweep lines stay (it names finished worktrees only where the setting leaves them), nothing is reported.
T="$(flat "$tpl")"
has "template: still names sweep" 'kit-bin/landing/sweep' "$T"
hasnt "template: no Cleaned: or kept line" 'Cleaned:|a .kept. line' "$T"

# --- A9: finished worktrees of other sessions are removed by default; "none" turns it off and lists them ------------------------------------
hasnt "rule: no worktree of another session only when my settings say so" 'only when my settings say so|others only when' "$R"
has "rule: still names the setting or sweep --landed for finished worktrees" 'kit-bin/landing/sweep --landed' "$R"
for f in "$st" "$k/docs/new-machine.md" $(for s in planning build playtest release auto-ship; do echo "$k/skills/$s/SKILL.md"; done) "$k/README.md" "$k/docs/project-adapter.md"; do
  [ -f "$f" ] || continue
  F="$(flat "$f")"
  hasnt "$f: finished worktrees of other sessions are no longer listed only by default" 'only lists them|otherwise only lists|otherwise removes none|is the user.s choice|the default, makes them list|`?"none"`?, the default|where the (user.s )?machine settings say so' "$F"
done
N="$(flat "$k/docs/new-machine.md")"
has "new-machine.md: removal is the default" 'remove_finished_worktrees[^|]{0,'"$GAP_SENTENCE"'}(default|without|no (file|key)|unless)|(default|without|no (file|key)|unless)[^|]{0,'"$GAP_SENTENCE"'}remove_finished_worktrees' "$N"
has "new-machine.md: \"none\" turns it off and lists them" '"none"[^|]{0,'"$GAP_SENTENCE"'}(list|off)' "$N"
has "new-machine.md: only the folders sessions make worktrees in" 'claude/worktrees' "$N"
has "stages.md: a user with the setting at none gets the finished worktree lines" '"none"' "$S"
has "stages.md: only the folders where sessions make worktrees" '(\.worktrees|claude/worktrees|session folder)' "$S"

# --- agents stop the servers and Docker objects they started, and never ask for a yes to it ---------------------------------------------
# The rule line, the evidence, the header of `started`, the adapter doc, the README paragraph of the hook, the changelog.
RULE_LINE="$(grep -F 'When a piece of work ends' "$rules")"
hasf "rule: servers and Docker go through started add --session" 'kit-bin/stages/started add --session' "$RULE_LINE"
has "rule: Docker containers, networks and volumes are named" 'docker|container' "$RULE_LINE"
has "rule: containers, networks and volumes" 'container[^.]{0,'"$GAP_CLOSE"'}network[^.]{0,'"$GAP_CLOSE"'}volume' "$RULE_LINE"
hasntf "rule: the old 'Record server PIDs' wording is gone" 'Record server PIDs and stop them' "$RULE_LINE"
# N3: the worktree part keeps its old meaning (merged, no uncommitted files, nothing uses it) and "settings may say none"; the Docker
# words were shortened to make room.
hasf "rule: the worktree part says the settings may say none" 'settings may say none' "$RULE_LINE"
has "rule: a worktree goes once its branch is merged, it has no uncommitted files and nothing uses it" 'worktree[^.]{0,'"$GAP_SENTENCE"'}merged[^.]{0,'"$GAP_SENTENCE"'}no uncommitted files[^.]{0,'"$GAP_CLOSE"'}nothing uses it' "$RULE_LINE"
W="$(flat "$why")"
has "why file: an agent asked twice for a yes to stop two test servers it had started" 'two (local )?(test )?servers[^.]{0,'"$GAP_SENTENCE"'}(yes|approval|permission)|(yes|approval|permission)[^.]{0,'"$GAP_SENTENCE"'}two (local )?(test )?servers' "$W"
has "why file: a refused rm -rf in the same command looked like a no" 'refused[^.]{0,'"$GAP_SENTENCE"'}rm[^.]{0,'"$GAP_SENTENCE"'}(no|refus)' "$W"
STARTED_HEAD="$(sed -n '1,/^set -uo/p' "$k/bin/stages/started")"
for w in '--session' 'keep' 'container:' 'network:' 'volume:' 'compose:' 'started.tsv' 'AGENT_KIT_STARTED_FILE'; do
  hasf "started header: names $w" "$w" "$STARTED_HEAD"
done
has "started header: the fresh window" "$FRESH_MINUTES minutes" "$STARTED_HEAD"
has "started header: how long a keep lasts" "$KEEP_HOURS hours" "$STARTED_HEAD"
has "started header: never prune" 'never[^.]{0,'"$GAP_SENTENCE"'}prune|prune[^.]{0,'"$GAP_SENTENCE"'}never' "$STARTED_HEAD"
# N2: a row belongs to the Docker context it was recorded in; stop before the context is switched.
has "started header: rows belong to the Docker context they were recorded in" 'docker context|context[^.]{0,'"$GAP_SENTENCE"'}recorded' "$STARTED_HEAD"
has "started header: stop before you switch it" 'stop[^.]{0,'"$GAP_SENTENCE"'}(before|first)[^.]{0,'"$GAP_SENTENCE"'}switch|(before|first)[^.]{0,'"$GAP_CLOSE"'}switch[^.]{0,'"$GAP_SENTENCE"'}stop|switch[^.]{0,'"$GAP_SENTENCE"'}after[^.]{0,'"$GAP_CLOSE"'}stop' "$STARTED_HEAD"
ADAPTER_LINE="$(grep -F '`started add' "$k/docs/project-adapter.md")"
has "adapter doc: rows belong to the Docker context they were recorded in" 'docker context|context[^.]{0,'"$GAP_SENTENCE"'}recorded' "$ADAPTER_LINE"
has "adapter doc: stop before you switch it" 'stop[^.]{0,'"$GAP_SENTENCE"'}(before|first)[^.]{0,'"$GAP_SENTENCE"'}switch|(before|first)[^.]{0,'"$GAP_CLOSE"'}switch[^.]{0,'"$GAP_SENTENCE"'}stop|switch[^.]{0,'"$GAP_SENTENCE"'}after[^.]{0,'"$GAP_CLOSE"'}stop' "$ADAPTER_LINE"
hasf "adapter doc: the started line names --session" '--session' "$ADAPTER_LINE"
hasf "adapter doc: ...keep" 'keep' "$ADAPTER_LINE"
hasf "adapter doc: ...container:" 'container:' "$ADAPTER_LINE"
hasf "adapter doc: ...compose:" 'compose:' "$ADAPTER_LINE"
HOOK_PARA="$(grep -F 'The `cleanup-handback` hook' "$k/README.md")"
has "README: the hook sends a reply back for a server still running" 'still running|still run' "$HOOK_PARA"
has "README: ...and for an ask for a yes" '(yes|approv)' "$HOOK_PARA"
hasf "README: ...names started stop --session" 'started stop --session' "$HOOK_PARA"
hasf "README: ...names started keep" 'started keep' "$HOOK_PARA"
hasf "README: the off switch is still named" 'AGENT_KIT_CLEANUP_HANDBACK=off' "$HOOK_PARA"
PD="$(jq -r '.. | objects | select(has("off")) | select(.off == "AGENT_KIT_CLEANUP_HANDBACK") | .summary' bin/public-docs.json 2>/dev/null)"
has "public docs: the hook's sentence also says a server or container left running" '(server|container|process)[^.]{0,'"$GAP_SENTENCE"'}(running|left)|(running|left)[^.]{0,'"$GAP_SENTENCE"'}(server|container|process)' "$PD"
has "public docs: ...and a request for a yes" '(yes|approv|permission|ask)' "$PD"
UNRELEASED="$(awk '/^## /{ if (seen) exit; seen=1; next } seen' CHANGELOG.md)"
LINE="$(grep -F -- '--session' <<<"$UNRELEASED" | head -n 1)"
[ -n "$LINE" ] || { echo "  CHANGELOG.md: no line in the first section names --session"; fails=$((fails+1)); }
has "changelog: the line names started" 'started' "$LINE"
has "changelog: ...and Docker" 'docker|container' "$LINE"
has "changelog: ...and the owner no longer being asked" 'ask|yes|approv' "$LINE"
hasnt "changelog: no em dash" '—' "$LINE"
hasnt "started header: no em dash" '—' "$STARTED_HEAD"

[ "$fails" = 0 ] && echo "quiet-cleanup-docs: all tests pass"
exit "$fails"
