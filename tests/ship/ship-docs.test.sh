#!/usr/bin/env bash
# The words of the two ship skills and their one shared procedure, kit/docs/ship-workflow.md. Text checks only: each one matches key
# tokens, not whole sentences, so any sensible wording passes. The tools they name have their own suites here.
# reads: kit bin tests
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly MAX_BODY_LINES=45   # "about 40"
readonly GAP=200
readonly GAP_SHORT=60
doc=kit/docs/ship-workflow.md
auto=kit/skills/auto-ship/SKILL.md
approve=kit/skills/approve-ship/SKILL.md
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
flat() { tr '\n' ' ' <"$1" 2>/dev/null | tr -s ' \t'; }
front() { awk 'NR==1 && $0=="---" {f=1; next} f && $0=="---" {exit} f' "$1" 2>/dev/null; }
body() { awk 'NR==1 && $0=="---" {f=1; next} f && $0=="---" {f=0; next} !f' "$1" 2>/dev/null; }

[ -f "$doc" ] || { echo "  $doc does not exist"; fails=$((fails+1)); }
[ ! -e kit/skills/auto-ship/fast-track.md ] || { echo "  fast-track.md is still there"; fails=$((fails+1)); }
refs="$(grep -rl 'fast-track\.md' kit bin tests/*/*.sh 2>/dev/null | grep -v -E 'vetting-log|ADAPTATION|ship-docs|starter-allow')"
[ -z "$refs" ] || { echo "  still name fast-track.md: $(tr '\n' ' ' <<<"$refs")"; fails=$((fails+1)); }
D="$(flat "$doc")"

for s in auto-ship approve-ship; do
  f="kit/skills/$s/SKILL.md"
  F="$(flat "$f")"; FM="$(front "$f")"
  has "$s: typed only" '^disable-model-invocation: true' "$FM"
  has "$s: shared" 'share: yes' "$FM"
  has "$s: tools" 'tools: \[claude, codex, grok, antigravity\]' "$FM"
  grep -q '^policy:' "kit/skills/$s/agents/openai.yaml" 2>/dev/null && grep -qE '^[[:space:]]+allow_implicit_invocation: false' "kit/skills/$s/agents/openai.yaml" ||
    { echo "  $s: no agents/openai.yaml with policy.allow_implicit_invocation: false"; fails=$((fails+1)); }
  has "$s: reads the shared procedure" 'kit-docs/ship-workflow\.md' "$F"
  has "$s: follows it to its ready result" 'ready' "$F"
  hasnt "$s: no other shared file" 'fast-track|CLAUDE_SKILL_DIR|skills/(auto|approve)-ship/|\.\./' "$F"
  n="$(body "$f" | wc -l | tr -d ' ')"
  [ "$n" -le "$MAX_BODY_LINES" ] || { echo "  $s: body of $n lines, at most $MAX_BODY_LINES"; fails=$((fails+1)); }
done
# Neither skill types the other command.
hasnt "approve-ship does not type /auto-ship" '(run|type|invoke|start)[^.]{0,'"$GAP_SHORT"'}[/$]auto-ship' "$(body "$approve")"
hasnt "auto-ship does not type /approve-ship" '(run|type|invoke|start)[^.]{0,'"$GAP_SHORT"'}[/$]approve-ship' "$(body "$auto")"

A="$(flat "$auto")"; P="$(flat "$approve")"; AD="$A $D"; PD="$P $D"
# Only /auto-ship merges.
has "approve-ship: never merges" 'never merge' "$P"
hasnt "approve-ship: no merge step of its own" 'then (run|do) [^.]{0,'"$GAP_SHORT"'}code-host merge' "$P"
has "auto-ship: merges through the front door" 'code-host merge' "$AD"
has "auto-ship: one merge of this request" 'one[^.]{0,'"$GAP"'}merge|merge[^.]{0,'"$GAP"'}one' "$AD"
has "auto-ship: the owner's typed command" 'typed' "$AD"
has "auto-ship: may-merge passes" 'may-merge' "$AD"
has "auto-ship: no human review requests changes" 'changes_requested|requests? changes' "$AD"
has "auto-ship: no wait-for-owner" 'wait-for-owner' "$AD"
has "auto-ship: Only you can check is none" 'Only you can check[^.]{0,'"$GAP"'}none' "$AD"
has "auto-ship: two-way door" 'two-way' "$AD"
has "auto-ship: waits for a queue with cr-watch" 'queue' "$AD"
has "auto-ship: confirms state and merge commit" 'merge commit' "$AD"
has "auto-ship: never touches auto_merge" 'auto_merge' "$A"
# approve-ship labels and holds.
has "approve-ship: wait-for-owner on the request" 'code-host label <cr> add wait-for-owner' "$PD"
has "approve-ship: hold" 'code-host hold <cr>' "$PD"
has "approve-ship: held before every push" 'before (any|every|each) [^.]{0,'"$GAP_SHORT"'}push|push[^.]{0,'"$GAP_SHORT"'}(after|first)[^.]{0,'"$GAP_SHORT"'}hold' "$PD"
has "approve-ship: always" 'always' "$P"
has "approve-ship: a failing label or hold is a blocker" '(label|hold)[^.]{0,'"$GAP"'}blocker|blocker[^.]{0,'"$GAP"'}(label|hold)' "$PD"

# The procedure's required rules.
has "doc: a required reviewer missing or failed asks the owner" 'required reviewer[^.]{0,'"$GAP"'}(missing|failed|unavailable)[^.]{0,'"$GAP"'}(stop|ask)[^.]{0,'"$GAP"'}|(missing|failed)[^.]{0,'"$GAP_SHORT"'}required reviewer[^.]{0,'"$GAP"'}(stop|ask)' "$D"
has "doc: ... even when Sol is there" 'even (when|if)[^.]{0,'"$GAP_SHORT"'}Sol' "$D"
has "doc: Sol missing gives Opus alone, said in the report" 'Sol[^.]{0,'"$GAP"'}(missing|unavailable)[^.]{0,'"$GAP"'}Opus alone[^.]{0,'"$GAP"'}report|Opus alone[^.]{0,'"$GAP"'}report' "$D"
has "doc: a role is never filled by another family" 'never[^.]{0,'"$GAP"'}another family|another family[^.]{0,'"$GAP"'}never' "$D"
has "doc: one round is two fresh reviewers in parallel" '(one )?round[^.]{0,'"$GAP"'}two[^.]{0,'"$GAP"'}parallel|two[^.]{0,'"$GAP"'}reviewers[^.]{0,'"$GAP"'}parallel' "$D"
has "doc: read-only reviewers" 'read-only' "$D"
has "doc: Opus and Sol" 'Opus[^.]{0,'"$GAP_SHORT"'}Sol' "$D"
has "doc: the review bar word for word" 'review-bar[^.]{0,'"$GAP"'}word for word|word for word[^.]{0,'"$GAP"'}review-bar' "$D"
has "doc: manual handoff, no thread" '(no|never) thread|thread[^.]{0,'"$GAP_SHORT"'}(is )?(not|never) opened' "$D"
has "doc: thread_handoff is not used" 'thread_handoff[^.]{0,'"$GAP_SHORT"'}(not|never)|(not|never)[^.]{0,'"$GAP_SHORT"'}thread_handoff' "$D"
has "doc: the plan path" '<private_dir[^>]*>/ship/<slug>\.md|private/ship/<slug>\.md|ship/<slug>\.md' "$D"
has "doc: the main checkout" 'main (checkout|worktree)' "$D"
has "doc: the owner types a command in a fresh thread" 'fresh (thread|session)' "$D"
has "doc: the Codex form" '\$approve-ship' "$D"
has "doc: the template" 'ship-plan\.md' "$D"
has "doc: the plan check" 'gates/ship-plan' "$D"
has "doc: lead check" 'ship-roles[^.]{0,'"$GAP_SHORT"'}lead' "$D"
has "doc: resolve roles" 'ship-roles[^.]{0,'"$GAP_SHORT"'}resolve' "$D"
has "doc: check the executed model" 'ship-roles[^.]{0,'"$GAP_SHORT"'}check' "$D"
has "doc: tests and code by different agents" '(tests|test)[^.]{0,'"$GAP"'}(one|an) agent[^.]{0,'"$GAP"'}(production )?code[^.]{0,'"$GAP"'}another|another[^.]{0,'"$GAP"'}(production )?code' "$D"
has "doc: a bug gets a failing test seen failing first" '(fail[^.]{0,'"$GAP_SHORT"'}first|seen failing)' "$D"
has "doc: T3 delegation names provider and model" 'delegate_task[^.]{0,'"$GAP"'}providerInstanceId[^.]{0,'"$GAP_SHORT"'}model' "$D"
has "doc: the per-client gaps table" '\|[^|]*(Codex|Grok|Antigravity)' "$D"
has "doc: Windows in the gaps" 'Windows' "$D"
has "doc: base check" 'base check' "$D"
has "doc: cr-watch" 'cr-watch' "$D"
has "doc: the proof record" 'playtest\.md' "$D"
has "doc: blockers" 'blocker' "$D"
has "doc: the typed command is the ask to push" 'typed .*(/auto-ship|/approve-ship).* is the ask to commit, push' "$(cat "$doc" 2>/dev/null)"
has "doc: draft on owner feedback" 'draft <cr> on' "$D"
has "doc: may-merge before any landing step or printed manual step" 'may-merge' "$D"
has "doc: the reviewed record" 'reviewed set' "$D"
has "doc: the Only you can check section" 'Only you can check' "$D"

# The planning skill: the short flow writes a ship plan and stops.
plan_text="$(flat kit/skills/planning/SKILL.md)"
has "planning: the short flow" 'ship plan' "$plan_text"
has "planning: ... and stops" 'ship plan[^.]{0,'"$GAP"'}stop|stop[^.]{0,'"$GAP"'}ship plan' "$plan_text"

at() { grep -n -m1 "$1" kit/skills/planning/SKILL.md | cut -d: -f1; }
[ "$(at '^## The short flow')" -lt "$(at '^## Inputs')" ] || { echo "  planning: the short flow comes after the project checks"; fails=$((fails+1)); }
has "planning: the short flow needs no project config" 'any repository[^.]{0,'"$GAP"'}no `agent-kit\.json`' "$plan_text"
has "doc: an existing request is held when it is found" 'finds an open CR[^.]{0,'"$GAP"'}hold <cr>' "$D"
has "approve-ship: ... and labelled then" 'finds an existing CR[^.]{0,'"$GAP"'}before any work[^.]{0,'"$GAP"'}label' "$P"
has "approve-ship: a failed label leaves a draft" 'draft <cr> on' "$P"

exit "$fails"
