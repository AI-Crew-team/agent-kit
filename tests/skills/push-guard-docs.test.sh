#!/usr/bin/env bash
# The files around the push-guard hook that its own test (kit/hooks/push-guard/test.sh) does not show: the settings
# fragment that registers it, its metadata, the deny list without force-push rules, the autoMode allow fragment, the
# loop's denied tools, and the docs that tell agents they commit on short-lived branches themselves and push when asked.
# Text checks only: each one matches key tokens, not whole sentences.
# shellcheck disable=SC2016
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
readonly PLAYTEST_STEP=8
readonly PLAYTEST_CR_STEP=2
readonly RELEASE_CR_STEP=7
readonly AUTOMODE_ENTRIES=3
cd "$src" || exit 1
k=kit
frag="$k/settings/claude/push-guard.json"; meta="$k/hooks/push-guard/meta.yaml"; deny="$k/settings/claude/deny.json"
auto="$k/settings/claude/automode.json"; st="$k/docs/stages.md"; play="$k/skills/playtest/SKILL.md"
rules="$k/rules/AGENTS.global.md"; fast="$k/docs/ship-workflow.md"; loop="$k/bin/stages/loop"
bad() { echo "  $1"; fails=$((fails+1)); }

for f in "$frag" "$meta" "$deny" "$auto" "$st" "$play" "$rules" "$fast" "$loop"; do [ -f "$f" ] || bad "$f does not exist"; done

# --- The settings fragment: a PreToolUse hook on Bash running the hook through @KIT@, and nothing else ---
jq -e '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | select(.type == "command")
        | select(.command | test("^bash @KIT@/hooks/push-guard/run\\.sh$")) | select((.timeout | type) == "number")] | length == 1' "$frag" >/dev/null 2>&1 ||
  bad "$frag: want one PreToolUse matcher Bash running 'bash @KIT@/hooks/push-guard/run.sh' with a timeout"
[ "$(jq -r '.hooks | keys | join(",")' "$frag" 2>/dev/null)" = PreToolUse ] || bad "$frag: hooks has events besides PreToolUse"

# --- meta.yaml ---
grep -Eq '^origin: *[^ ]' "$meta" || bad "$meta: no origin"
grep -Eq '^licence: *[^ ]' "$meta" || bad "$meta: no licence"
grep -Eq '^share: *yes *$' "$meta" || bad "$meta: share is not yes"

# --- The deny list has no force-push rule left; the other git rules stay ---
jq -e '[.permissions.deny[] | select(test("git push"))] == []' "$deny" >/dev/null 2>&1 || bad "$deny: still denies a git push; the push-guard hook guards pushes"
jq -e '.permissions.deny | index("Bash(git reset --hard*)") != null' "$deny" >/dev/null 2>&1 || bad "$deny: lost the git reset --hard rule"

# --- autoMode.allow: the built-in entries first, then the entry for short-lived branches, then the one for scratch-clean ---
jq -e --argjson n "$AUTOMODE_ENTRIES" '.autoMode.allow | length == $n and .[0] == "$defaults"' "$auto" >/dev/null 2>&1 ||
  bad "$auto: want autoMode.allow = [\"\$defaults\", the short-lived-branch entry, the scratch-clean entry]"
entry="$(jq -r '.autoMode.allow[1] // ""' "$auto")"
for t in 'short-lived' 'amend' 'rebase' 'force-with-lease' 'long-lived' 'main' 'develop' 'release/'; do
  grep -qF -- "$t" <<<"$entry" || bad "$auto: the allow entry does not name '$t'"
done
[ "$(jq -r '.autoMode | keys | join(",")' "$auto")" = allow ] || bad "$auto: sets autoMode keys besides allow (the brain layer owns the rest)"

# --- The loop no longer denies git push ---
grep -E "^DENIED=" "$loop" | grep -qF 'git push' && bad "$loop: DENIED still names git push"
grep -qF 'unset AGENT_KIT_MERGE_WORD AGENT_KIT_PUSH_GUARD' "$loop" || bad "$loop: stage sessions do not get AGENT_KIT_PUSH_GUARD unset"

# --- Docs: a push needs the user's ask or a typed stage command; the hook refuses long-lived branches ---
grep -qF 'push-guard' "$st" || bad "$st: does not name the push-guard hook"
pushes="$(grep -E '^- \*\*Pushes\.' "$st")"
for t in 'push-guard' 'short-lived' 'only when the user asks' '/build' '/playtest' '/auto-ship' '/approve-ship' '/release' "user's own rules may allow more" 'long-lived'; do
  grep -qF -- "$t" <<<"$pushes" || bad "$st: the Pushes line does not say '$t'"
done
step2="$(grep -E "^$PLAYTEST_CR_STEP\\. " "$play" | head -n 1)"; step8="$(grep -E "^$PLAYTEST_STEP\\. " "$play" | head -n 1)"
[ -n "$step2" ] && [ -n "$step8" ] || bad "$play: no step 2 or step 8"
grep -qF "owner's word for this push" <<<"$step2" && bad "$play: step 2 still makes /playtest the owner's word for the push"
grep -qF 'push-guard' <<<"$step8" || bad "$play: step 8 does not name push-guard for the dev branch push"
grep -qF 'Push only on the owner' <<<"$step8" && bad "$play: step 8 still pushes only on the owner's word"
grep -Eq 'typed .*(/auto-ship|/approve-ship).* is the ask to commit, push' "$fast" || bad "$fast: does not say the typed command is the ask to push"
rule="$(grep -E '^- ' "$rules" | grep -i 'short-lived')"
grep -Eqi 'commit[^.;]*yourself' <<<"$rule" || bad "$rules: the short-lived rule does not say agents commit themselves"
grep -Eqi 'push[^.]*(PR|change request)[^.]*only when I ask' <<<"$rule" || bad "$rules: a push or a change request does not wait for the ask"
grep -Eqi 'stage command I typed[^.]*is that ask' <<<"$rule" || bad "$rules: a typed stage command is not named as the ask"
grep -qi 'never push to a long-lived' <<<"$rule" || bad "$rules: no line on long-lived branches"

# --- No live skill or doc gates a commit on the owner's ask (shelf, adaptation notes and the vetting log are history) ---
gates="$(grep -rn -i -E "commit[^.;]{0,40}(only when|unless) (asked|the (owner|user) asks?)|(only when|unless) (asked|the (owner|user) asks?)[^.]{0,20}commit|don.t commit unless|asks for a commit" kit \
  | grep -v -E '^kit/shelf/|/ADAPTATION\.md:|vetting-log\.md:' | grep -v -i 'long-lived')"
[ -z "$gates" ] || bad "these lines still make the owner ask for a commit on any branch: $gates"
# --- and none tells an agent to push unasked: that is the user's own rules' to say ---
unasked="$(grep -rn -i -E "push(es)?( it)? without asking|every session (commits, )?push|as (any|every) session (pushes|does)|(push|change request)[^.]{0,60}short-lived branch needs none" kit | grep -v -E '/ADAPTATION\.md:|vetting-log\.md:')"
[ -z "$unasked" ] || bad "these lines still tell an agent to push unasked: $unasked"
for f in "$k/skills/clarify/SKILL.md" "$k/skills/domain-modeling/SKILL.md"; do
  grep -i 'short-lived' "$f" | grep -Eqi 'commit.*push.*(user|owner).s rules' || bad "$f: does not say commit there, and push as the user's rules say"
done

# --- The delivery word: an owner who already asked to deliver to the dev branch or production gets no extra stop ---
rel="$k/skills/release/SKILL.md"
grep -qi 'deliver' <<<"$step8" || bad "$play: step 8 does not say an explicit delivery counts as the owner's word"
grep -qi 'without stopping' <<<"$step8" || bad "$play: step 8 does not say it goes on to the landing without stopping"
for t in 'not ready' 'overview' '/release'; do grep -qF -- "$t" <<<"$step8" || bad "$play: step 8 does not name '$t' in the delivery rule"; done
grep -i 'deliver' "$st" | grep -qF 'owner_said_merge' || bad "$st: no line says the delivery words count, read by owner_said_merge"
grep -E "^$RELEASE_CR_STEP\\. " "$rel" | grep -qi 'deliver' || bad "$rel: step 7 does not accept a delivery to production as the merge word"

if [ "$fails" = 0 ]; then echo "push-guard-docs: all tests pass"; else echo "push-guard-docs: $fails failed"; fi
exit "$fails"
