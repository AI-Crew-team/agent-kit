#!/usr/bin/env bash
# /brainstorm is the interview that writes nothing. It shares the round rules with /interview through one file,
# kit/docs/rounds.md (named kit-docs/rounds.md in the agent config folder), so the rounds cannot drift apart, and that
# file carries no write step.
# The write steps stay in interview/SKILL.md, which /brainstorm is told not to read.
source "$(dirname "$0")/../lib/lib.sh"
k="$src/kit/skills"
rounds="$src/kit/docs/rounds.md"; old_rounds="$k/interview/references/rounds.md"; iv="$k/interview/SKILL.md"; bs="$k/brainstorm/SKILL.md"
need() { grep -qF -- "$2" "$3" || { echo "  $1: ${3#"$src"/} lacks '$2'"; fails=$((fails+1)); }; }
nope() { ! grep -qiF -- "$2" "$3" || { echo "  $1: ${3#"$src"/} has '$2'"; fails=$((fails+1)); }; }

for f in "$rounds" "$iv" "$bs"; do [ -f "$f" ] || { echo "  missing ${f#"$src"/}"; exit 1; }; done

need "both skills are typed only: interview" "disable-model-invocation: true" "$iv"
need "both skills are typed only: brainstorm" "disable-model-invocation: true" "$bs"
readonly ROUNDS_NAME="kit-docs/rounds.md"
need "interview runs by the shared rounds" "$ROUNDS_NAME" "$iv"
need "brainstorm runs by the shared rounds" "$ROUNDS_NAME" "$bs"
[ ! -e "$old_rounds" ] || { echo "  the old rounds file still exists: ${old_rounds#"$src"/}"; fails=$((fails+1)); }
nope "interview no longer names the old path" "references/rounds.md" "$iv"
nope "brainstorm no longer names the old path" "interview/references/rounds.md" "$bs"

# The round rules live once, in rounds.md.
# Statement format marker: the example in rounds.md shows an item line that starts "**3.**" and, below it, a line that
# starts "Alternatives:". Both strings are required; interview and brainstorm must repeat neither.
readonly ITEM_MARK="**3.**"
readonly ALT_MARK="Alternatives:"
for s in "what each one waits for" "no item may depend on another item in the same round" "**My calls**" "$ITEM_MARK" "$ALT_MARK" \
  "Do not edit or add to a round after you send it" "Only a clear yes to this message closes the session" "read-only sub-agent"; do
  need "rounds.md holds the round rules" "$s" "$rounds"
done
# Research first, sourced calls, 8 items a round, most disruptive item first, terse replies, dependants checked again.
readonly RESEARCH_MARK="Open the first round with the answered points"
readonly LIMIT_MARK="Eight items is the limit"
for s in "Wait for its report before the first round" "$RESEARCH_MARK" "With nothing to look at, say so and start" '`guess`' "$LIMIT_MARK" \
  "Put first the item whose rejection would change most of the plan" "yes but 3b" "M2 no" "how you understood the reply" \
  "check everything that depends on it"; do
  need "rounds.md holds the research-first rules" "$s" "$rounds"
done
for s in "$ITEM_MARK" "$ALT_MARK" "$RESEARCH_MARK" "$LIMIT_MARK"; do
  nope "interview does not repeat the round format" "$s" "$iv"
  nope "brainstorm does not repeat the round format" "$s" "$bs"
done

# rounds.md is safe for a session that writes nothing. A word list cannot prove that no write step exists, so three checks:
# the header line that says so stays, the names of interview's own write steps stay out, and no other line uses a writing verb.
# An edit that needs such a verb in rounds.md has to change this test, which is the moment to move the step to interview/SKILL.md.
header="This file covers the talk only: change no file or outside tool because of it."
need "rounds.md says it writes nothing" "$header" "$rounds"
for s in "glossary" "ADR" "domain-modeling" "clarify" "notes file" "the size"; do
  nope "rounds.md has no write step" "$s" "$rounds"
done
verbs='(^|[^a-z])(writ|sav(e|ed|es|ing)|record|stor(e|ed|es|ing)|commit|publish|creat|append)'
hits="$(grep -vF -- "$header" "$rounds" | grep -niE -- "$verbs" || true)"
[ -z "$hits" ] || { echo "  rounds.md uses a writing verb outside its header line:"; echo "$hits" | cut -c1-120 | sed 's/^/    /'; fails=$((fails+1)); }
# The check itself works: a line with a write step in other words is caught.
for line in "Save the playback to docs/decisions.md." "Then record each decision in the issue." "Append it to the log."; do
  echo "$line" | grep -qiE -- "$verbs" || { echo "  the verb check misses: $line"; fails=$((fails+1)); }
done

# interview keeps every write step.
for s in "domain-modeling" "**The size.**" "Then write every settled answer down" "before the session ends" "Then hand over to \`clarify\`"; do
  need "interview keeps its write steps" "$s" "$iv"
done

# brainstorm writes nothing, and a document needs the user's word.
need "brainstorm bans writing" "**Write nothing.**" "$bs"
for s in "No file" "no glossary entry" "no ADR" "no memory" "no brain note" "no tracker item"; do
  need "brainstorm names what it never writes" "$s" "$bs"
done
need "brainstorm lookups are read-only" "read-only sub-agent" "$bs"
need "brainstorm offers to save once" "**Offer to save once.**" "$bs"
need "the offer names the summary and the handoff document" "a summary for you, a handoff document for the next session, or both?" "$bs"
need "brainstorm does not ask again" "do not ask again" "$bs"
need "a file needs the user's word" "**Write only on the user's word:**" "$bs"
need "it writes only what was named" "Write what they named and nothing more." "$bs"
need "the summary has no default place" "ask where before you write" "$bs"
need "a bare yes is not enough" "write nothing until they answer" "$bs"
need "the document follows the handoff skill" "skills/handoff/SKILL.md" "$bs"
nope "brainstorm starts no domain-modeling" "domain-modeling" "$bs"
nope "brainstorm starts no clarify" "clarify\`" "$bs"

# Each description sends the other case to the other command.
need "interview points at /brainstorm" "/brainstorm" "$iv"
need "brainstorm points at /interview" "/interview" "$bs"

[ "$fails" -eq 0 ] || exit 1
exit 0
