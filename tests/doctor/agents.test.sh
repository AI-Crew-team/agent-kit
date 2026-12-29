#!/usr/bin/env bash
# kit/bin/doctor: a kit agent other than reviewer and brief-reader must have a `RESULT:` line in its Report
# section, else a warning names the agent (a warning, never a failure). The kit here is a made-up minimal one,
# not a git checkout, so doctor skips the checks for a git checkout.
source "$(dirname "$0")/../lib/lib.sh"
readonly WARN_BYTES=300
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
kit="$tmp/kit"; mkdir -p "$kit/bin" "$kit/agents"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"

agent() {   # agent NAME: body on stdin, after valid frontmatter
  { printf -- '---\nname: %s\ndescription: Does %s.\ntier: light\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\n' "$1" "$1"; cat; } >"$kit/agents/$1.md"
}
RES='Last line: `RESULT: done|blocked|disputed|needs-input`, done meaning the work is finished.'

# bare: a Report section, no RESULT line anywhere
agent bare <<'A'
Intro.

## Steps

Do it.

## Report

Under 150 words: what changed.

## Gotchas

- Careful.
A
# okay: RESULT line inside its Report section
agent okay <<A
## Report

Under 150 words: what changed. $RES

## Gotchas

- Careful.
A
# early: RESULT mentioned only before the Report section
agent early <<A
## Steps

When blocked, say RESULT: blocked in your head. $RES

## Report

Under 150 words: what changed.
A
# late: RESULT only in a section after the Report section
agent late <<A
## Report

Under 150 words: what changed.

## Gotchas

- $RES
A
# subhead: the Report is a deeper heading, like researcher's "### 5. Report"
agent subhead <<A
## Steps

### 5. Report

Lead with the answer. $RES

## Gotchas

- Careful.
A
# Exempt: reviewer ends with a verdict line, brief-reader keeps NO_AMBIGUITIES. No RESULT line in either Report section.
agent reviewer <<'A'
## Report

Blockers first. Then one line: `Verdict: merge` or `Verdict: fix first`.
A
agent brief-reader <<'A'
## Report

Output literally `NO_AMBIGUITIES` and nothing else.
A

out="$("$kit/bin/doctor" 2>&1)"; rc=$?
check "doctor with RESULT warnings still exits 0" 0 "$rc"
warns="$(grep -E '^ +warn ' <<<"$out")"
warn_for() { grep -E "(^|[^a-z-])$1([^a-z-]|\$)" <<<"$warns"; }
for a in bare early late; do
  l="$(warn_for "$a")"
  [ -n "$l" ] || { echo "  $a: no warning naming it: $(head -c "$WARN_BYTES" <<<"$warns")"; fails=$((fails+1)); continue; }
  grep -q 'RESULT:' <<<"$l" || { echo "  $a: the warning does not name the RESULT: line: $l"; fails=$((fails+1)); }
done
for a in okay subhead reviewer brief-reader; do
  l="$(warn_for "$a")"
  [ -z "$l" ] || { echo "  $a: should not be warned about: $l"; fails=$((fails+1)); }
done
contains "agents still counted" "agents checked: 7" "$out"

# Adding the line to the Report section clears the warning.
printf '\nLast line: `RESULT: done|blocked|disputed|needs-input`.\n' >>"$kit/agents/early.md"
out="$("$kit/bin/doctor" 2>&1)"; rc=$?; check "doctor after the fix" 0 "$rc"
[ -z "$(grep -E '^ +warn ' <<<"$out" | grep -E '(^|[^a-z-])early([^a-z-]|$)')" ] || { echo "  early: still warned after RESULT: was added to its Report section"; fails=$((fails+1)); }
[ -n "$(grep -E '^ +warn ' <<<"$out" | grep -E '(^|[^a-z-])bare([^a-z-]|$)')" ] || { echo "  bare: warning went away without a fix"; fails=$((fails+1)); }
exit "$fails"
