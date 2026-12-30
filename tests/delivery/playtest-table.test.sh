#!/usr/bin/env bash
# kit/bin/gates/playtest-verdict, the `## Proof` table of playtest.md (the old list format is covered by playtest-proof.test.sh):
# the same refusals as the list, a status icon that must match its state, an explanation under the table for every ⚠️ or ❌
# row, `--release`, and an old list file that still passes.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_BAD=2
readonly SHORT=7
readonly SLOW_LINE_SECONDS=0.02
readonly B1_FILE=manual-check/b1.png GONE_FILE=manual-check/gone.png
# A UTF-8 locale under which macOS sorts, and so compares, every emoji as equal. A system without it runs in C.
readonly SORTING_LOCALE=en_US.UTF-8
readonly EXTRA_ID=9   # an id the plan does not have
readonly LATE_ID=4    # the late line of the plan
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
fv="$src/kit/bin/gates/playtest-verdict"
adapter="$tmp/adapter.json"
printf '{"test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"
export AGENT_KIT_PROJECT="$adapter"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
g() { git -C "$repo" "$@"; }
put() { mkdir -p "$(dirname "$repo/$1")"; printf '%s\n' "$2" >"$repo/$1"; }   # put PATH TEXT
save() { g add -A; g commit -q -m "$1"; }
put src/a.txt a; put tests/t.test.txt "test: refuses a future date | either zone"
save base
g checkout -q -b feature
put src/a.txt A; save item-change
full="$(g rev-parse HEAD)"; c="$(g rev-parse --short="$SHORT" HEAD)"

item="$tmp/item"; mkdir -p "$item/manual-check" "$item/proof"
fi="$item/playtest.md"
cat >"$item/item.md" <<'PLAN'
Title: A made-up item
Size: M (owner, 2026-12-01)

## Done when
1. A take made today shows its time.
   Proof: look | open the takes list | "Today, HH:MM"
2. A future date is refused.
   Proof: test | POST a take dated tomorrow | 400, nothing stored
3. No doc uses the old name.
   Proof: run | git grep -n final-cut -- docs | no output, exit 1
4. The desktop menu shows it.
   Proof: late | open the desktop build | the entry is there
## Must not break
B1. Nearby: the History table.
   Proof: look | open History | same rows as before
PLAN
printf 'saved\n' >"$item/manual-check/1.png"; printf 'saved\n' >"$item/manual-check/b1.png"
printf 'saved\n' >"$item/manual-check/4.png"; printf 'no output, exit 1\n' >"$item/proof/3.txt"

header='| Status | Line | What was tested | How | Result | Evidence | Commit |'
rule='| --- | --- | --- | --- | --- | --- | --- |'
r1="| ✅ pass (look) | 1 | A take made today shows its time. | Opened the takes list. | Shows Today, 21:46. | manual-check/1.png | $c |"
r2="| ✅ pass (test) | 2 | A future date is refused. | Sent a take dated tomorrow. | Rejected. | \`tests/t.test.txt#refuses a future date \\| either zone\` | - |"
r3="| ✅ pass (run) | 3 | No doc uses the old name. | Searched the docs. | Nothing found. | proof/3.txt | $c |"
r4="| ⚠️ late (late) | 4 | The desktop menu shows it. | Open the desktop build at release. | Not checked yet. | - | - |"
rb1="| ✅ pass (look) | B1 | The History table is unchanged. | Opened History. | Same rows. | manual-check/b1.png | $c |"
e4="- 4: The desktop build only exists after the merge. The web menu is checked. The release tester opens the build."
open="Open findings: none"

# record LINE...: playtest.md with the lines as the Proof section, then the open line, Head: and Verdict:.
record() {
  { printf '# Playtest\n\nSummary.\n\n## Proof\n\n'; printf '%s\n' "$@"
    printf '\n%s\n\nHead: %s\nVerdict: ready\n' "$open" "$(g rev-parse HEAD)"; } >"$fi"
}
# table ROW...: the table with those rows, then the standard explanation of row 4.
table() { record "$header" "$rule" "$@" "" "$e4"; }
run() { ( cd "$repo" && "$fv" "$@" 2>&1 ); }
readonly WARN_NO_SECTION='warning:.*Only you can check'   # an older file with no section passes with this one warning on stderr
gate() { out="$(run --rev "$(g rev-parse HEAD)" "$fi")"; rc=$?; raw="$out"; out="$(grep -v -- "$WARN_NO_SECTION" <<<"$out")"; }
ok() { gate; check "$1" 0 "$rc"; [ -z "$out" ] || { echo "  $1: a passing gate printed: $out"; fails=$((fails+1)); }; }
refused() { gate; check "$1" 1 "$rc"; contains "$1: the usual form" "playtest-verdict: not ready: " "$out"; contains "$1: says why" "$2" "$out"; }   # refused LABEL TEXT
malformed() { gate; check "$1" "$EXIT_BAD" "$rc"; contains "$1: says why" "$2" "$out"; }   # malformed LABEL TEXT

# --- 1: the gate reads the table ------------------------------------------------------------------------------------------------
table "$r1" "$r2" "$r3" "$r4" "$rb1"; ok "a full table with short hashes, a backticked evidence cell and an escaped pipe"
table "${r1/$c/$full}" "$r2" "$r3" "$r4" "$rb1"; ok "a full hash is accepted too"
table "$r1" "$r2" "${r4}" "$rb1"; refused "a missing row" "no proof row for 3"
table "$r1" "$r2" "$r3" "$r4" "$rb1" "${r1/| 1 |/| $EXTRA_ID |}"; refused "an extra row" "a proof row for $EXTRA_ID"
table "$r1" "$r1" "$r2" "$r3" "$r4" "$rb1"; refused "a duplicate row" "2 proof rows for 1"
fail1="| ❌ fail (look) | 1 | A take made today shows its time. | Opened the takes list. | No Today label. | - | $c |"
record "$header" "$rule" "$fail1" "$r2" "$r3" "$r4" "$rb1" "" "- 1: The label is gone. The time is right. A fix closes it." "$e4"
refused "a fail row" "1 failed: No Today label."
un3="| ❌ unproven (run) | 3 | No doc uses the old name. | Run it on the owner's machine. | No shell here. | - | - |"
record "$header" "$rule" "$r1" "$r2" "$un3" "$r4" "$rb1" "" "- 3: No shell. Nothing is covered. A run on the owner's machine closes it." "$e4"
refused "an unproven row" "3 is unproven"
acc4="| ⚠️ accepted (late) | 4 | The desktop menu shows it. | Not opened. | The build is not at hand. | owner, 2026-12-18 | - |"
table "$r1" "$r2" "$r3" "$acc4" "$rb1"; ok "an owner-accepted row"
table "$r1" "$r2" "$r3" "${acc4/owner,/autoloop,}" "$rb1"; refused "accepted by someone else" "only the owner"
table "$r1" "$r2" "${r3/pass (run)/pass (test)}" "$r4" "$rb1"; malformed "a test row with a commit" "Commit"
table "$r1" "$r2" "| ✅ pass (test) | 3 | No doc uses the old name. | A test. | Passed. | tests/t.test.txt#refuses a future date | - |" "$r4" "$rb1"
refused "a changed type with no Changed: line" "Changed:"
table "$r1" "$r2" "$r3" "$r4" "${rb1/$B1_FILE/$GONE_FILE}"; refused "missing evidence" "$GONE_FILE"
table "$r1" "$r2" "$r3" "$r4" "${rb1/$B1_FILE/-}"; malformed "a pass row with no evidence" "evidence"
table "$r1" "$r2" "${r3/| $c |/| zzzzzzz |}" "$r4" "$rb1"; malformed "a commit that is no hash" "Commit"
table "${r1/Opened the takes list./}" "$r2" "$r3" "$r4" "$rb1"; malformed "an empty How cell" "How"
table "${r1/| $c |/|}" "$r2" "$r3" "$r4" "$rb1"; malformed "a row with six cells" "seven"
table "${r1/✅ /}" "$r2" "$r3" "$r4" "$rb1"; malformed "a row with no icon" "Status"
record "${header/How/Method}" "$rule" "$r1" "$r2" "$r3" "$r4" "$rb1" "" "$e4"; malformed "another header" "header"
record "$header" "$r1" "$r2" "$r3" "$r4" "$rb1" "" "$e4"; malformed "no rule under the header" "---"
table "$r1" "$r2" "$r3" "$r4" "" "$rb1"; malformed "a row below a gap is outside the table" "outside the table"
record "$header" "$rule" "$r1" "$r2" "$r3" "$r4" "$rb1" "" "$e4" "- 1 | pass | look | $full | manual-check/1.png | seen"
malformed "an old list row beside the table" "old list"
table "$r1" "$r2" "$r3" "$r4" "$rb1" "" "some prose"; malformed "prose in the section" "not a table row"

put src/a.txt A2; save "own fix"
table "$r1" "$r2" "$r3" "$r4" "$rb1"; refused "a stale look or run row" "row 1 was made at"
g reset -q --hard "$full"

# --- 2: the icon matches the state, and every ⚠️ or ❌ row is explained ---------------------------------------------------------
table "${r1/✅/❌}" "$r2" "$r3" "$r4" "$rb1"; refused "a pass row with the failed icon" "row 1"
table "$r1" "$r2" "$r3" "${r4/⚠️/✅}" "$rb1"; refused "a late row with the passed icon" "row 4"
table "${r1/✅/❌}" "$r2" "$r3" "$r4" "$rb1"; LC_ALL="$SORTING_LOCALE" refused "a pass row with the failed icon, in a sorting locale" "row 1"
table "$r1" "$r2" "$r3" "${r4/⚠️/✅}" "$rb1"; LC_ALL="$SORTING_LOCALE" refused "a late row with the passed icon, in a sorting locale" "row 4"
table "$r1" "$r2" "$r3" "${r4/⚠️/⚠}" "$rb1"; ok "the warning sign without its variation selector"
record "$header" "$rule" "$r1" "$r2" "$r3" "$r4" "$rb1"; refused "a late row with no explanation" "explanation"
record "$header" "$rule" "$r1" "$r2" "$r3" "$r4" "$rb1" "" "- $LATE_ID:"; refused "an empty explanation" "explanation"
record "$header" "$rule" "$fail1" "$r2" "$r3" "$r4" "$rb1" "" "$e4"; refused "a fail row with no explanation" "explanation"
record "$header" "$rule" "$r1" "$r2" "$r3" "$acc4" "$rb1"; refused "an accepted row with no explanation" "explanation"
record "$e4" "" "$header" "$rule" "$r1" "$r2" "$r3" "$r4" "$rb1"; malformed "an explanation above the table" "under the table"

# --- 3: --release -----------------------------------------------------------------------------------------------------------------
release() { out="$(run --release "$fi")"; rc=$?; }
r4pass="| ✅ pass (look) | 4 | The desktop menu shows it. | Opened the desktop build on dev. | The entry is there. | manual-check/4.png | $c |"
table "$r1" "$r2" "$r3" "$r4" "$rb1" "$r4pass"; release; check "--release: a later pass row" 0 "$rc"
table "$r1" "$r2" "$r3" "$rb1" "$r4pass" "$r4"; release; check "--release: the pass comes before the late row" 1 "$rc"; contains "--release: names it" "row 4" "$out"
table "$r1" "$r2" "$r3" "$r4" "$rb1"; release; check "--release: nothing later" 1 "$rc"
table "$r1" "$r2" "$r3" "$r4" "$rb1" "${r4pass/4.png/gone.png}"; release; check "--release: later pass without evidence" 1 "$rc"; contains "--release: names the evidence" "gone.png" "$out"
record "$header" "$rule" "$r1" "$r2" "$r3" "$r4" "$rb1" "$r4pass"; release; check "--release: an unexplained late row" 1 "$rc"; contains "--release: asks for it" "explanation" "$out"

# --- 4: the old list format is still accepted -------------------------------------------------------------------------------------
record "- 1 | pass | look | $full | manual-check/1.png | seen" "- 2 | pass | test | - | tests/t.test.txt#refuses a future date | 400" \
  "- 3 | pass | run | $full | proof/3.txt | nothing" "- 4 | late | release | the desktop build" "- B1 | pass | look | $full | manual-check/b1.png | same"
ok "an old list file needs no icon and no explanation"

# --- the section "Only you can check" --------------------------------------------------------------------------------------
# A file that has the section is new: every rule applies at any date. A file without it passes (with a warning) while its Head is
# dated before 2027-01-01, and is refused from then on, with a plan or without one.
readonly OLD_DAY="2026-12-20T12:00:00Z" NEW_DAY="2027-01-05T12:00:00Z"
readonly OWNER_LINE="- Log in with the owner's account | secret | tried a test account; the real one needs a code | enter the code from your phone"
dated() { GIT_AUTHOR_DATE="$1" GIT_COMMITTER_DATE="$1" g commit -q --allow-empty -m "$2"; }
withsec() {   # withsec LINE...: the standard table, then the section with those lines, above Head:
  { printf '# Playtest\n\nSummary.\n\n## Proof\n\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n\n%s\n\n%s\n\n## Only you can check\n\n' "$header" "$rule" "$r1" "$r2" "$r3" "$r4" "$rb1" "$e4" "$open"
    printf '%s\n' "$@"; printf '\nHead: %s\nVerdict: ready\n' "$(g rev-parse HEAD)"; } >"$fi"
}
withfree() { withsec none; sed -i.bak "s/^Summary\\./$1/" "$fi"; rm -f "$fi.bak"; }   # withfree TEXT: a new file with TEXT in place of the summary
unset AGENT_KIT_OWNER_SECTION_FROM
dated "$OLD_DAY" "written before the cutoff"
table "$r1" "$r2" "$r3" "$r4" "$rb1"; ok "an old file with no section passes"; contains "an old file: the warning names the section" "Only you can check" "$raw"
withsec "- a | convenience | b | c"; malformed "an old-dated file that has the section is new: an unknown reason" "convenience"
withfree "Not tested: the reset command."; refused "an old-dated file that has the section: a free line" "Not tested"
dated "$NEW_DAY" "written after the cutoff"
table "$r1" "$r2" "$r3" "$r4" "$rb1"; refused "a file with no section after the cutoff" "Only you can check"
withsec none; ok "none"
withsec "$OWNER_LINE"; ok "one owner-only check"
# A sed that writes line by line, as on Alpine: the check has its hit while sed still writes.
mkdir -p "$tmp/slow-sed"
printf '#!/usr/bin/env bash\nset -o pipefail\n"%s" "$@" | while IFS= read -r line; do printf "%%s\\n" "$line"; sleep "%s"; done\n' \
  "$(command -v sed)" "$SLOW_LINE_SECONDS" >"$tmp/slow-sed/sed"
chmod +x "$tmp/slow-sed/sed"
real_path="$PATH"; PATH="$tmp/slow-sed:$PATH"; ok "a sed that is still writing"; PATH="$real_path"
withsec "- a | secret | b | c" "- d | device | e | f" "- g | person | h | i"; ok "three checks, one per reason"
withsec "- a | convenience | b | c"; malformed "an unknown reason" "convenience"
withsec "- a | secret | b"; malformed "a line with three fields" "fields"
withsec "- a | secret | b | c | d"; malformed "a line with five fields" "fields"
withsec "none" "- a | secret | b | c"; malformed "none beside a check" "none"
withsec "a prose line"; malformed "prose in the section" "reads"
withsec; malformed "an empty section" "empty"
# free lines, every variant refused
for free in "Unproven: the setup command." "Not tested: the reset." "**Unproven:** the reset." "What is unproven: the reset." "Not tried: the reset." "Not checked: the reset." \
  "## Not tested" "### Unproven" "1. Not tested: the reset." "- Not checked: the reset." "Unproven commands: the reset." "Not tested yet: the reset." "> Not tested: the reset."; do
  withfree "$free"; refused "a free line: $free" "Test it now"
done
# ordinary prose is not a free line
for prose in "The agent tested the setup command and nothing is unproven." "Everything the change touches was tried, so no check is left." "Unprovenance is not a word we use."; do
  withfree "$prose"; ok "prose passes: $prose"
done
# honest lines that only look like a label: a name that starts with the word, and a wrapped line with no colon
for prose in "Untested exits: none" "Not checked items: stay in the list." "not run" "not checked by default" "Not tested by hand is not a thing here."; do
  withfree "$prose"; ok "prose passes: $prose"
done
# a heading that nearly matches is refused, never read as "no section"; trailing blanks are fine
nearhead() { withsec "- a | secret | b | c"; NEAR="$1" perl -pi -e 's/^## Only you can check$/$ENV{NEAR}/' "$fi"; }
for near in "## Only you can check:" "## Only You Can Check" "### Only you can check" "# Only you can check" "## Only you can check :" "##Only you can check"; do
  nearhead "$near"; malformed "a near heading: $near" "## Only you can check"
  out="$(run --owner-checks "$fi")"; rc=$?; check "--owner-checks, a near heading: $near" "$EXIT_BAD" "$rc"; contains "--owner-checks, a near heading: names the right one" "## Only you can check" "$out"
done
nearhead "## Only you can check  "; ok "a heading with trailing blanks"
out="$(run --owner-checks "$fi")"; rc=$?; check "--owner-checks, a heading with trailing blanks" 1 "$rc"; contains "--owner-checks, trailing blanks: prints the line" "- a | secret | b | c" "$out"
# a Proof table row that says "Not checked yet." is untouched (r4 above is such a row)
# no plan: the section is still required after the cutoff, and a free line is still refused in a file that has it
mv "$item/item.md" "$item/item.md.keep"; printf 'Title: no plan here\n' >"$item/item.md"
withsec none; gate; check "no plan, the section is there" 0 "$rc"
{ printf '# Playtest\n\nSummary.\n\nHead: %s\nVerdict: ready\n' "$(g rev-parse HEAD)"; } >"$fi"; refused "no plan, no section, after the cutoff" "Only you can check"
withfree "Not tested: the reset."; refused "no plan, a free line" "Not tested"
mv "$item/item.md.keep" "$item/item.md"
# the date override must be a whole number
for bad in abc "" x1.5 -1; do
  out="$(AGENT_KIT_OWNER_SECTION_FROM="$bad" run --rev "$(g rev-parse HEAD)" "$fi")"; rc=$?; check "a bad AGENT_KIT_OWNER_SECTION_FROM '$bad'" "$EXIT_BAD" "$rc"; contains "a bad override: says why" "AGENT_KIT_OWNER_SECTION_FROM" "$out"
done
# --owner-checks
withsec none; out="$(run --owner-checks "$fi")"; rc=$?; check "--owner-checks: none" 0 "$rc"; [ -z "$out" ] || { echo "  --owner-checks: printed $out"; fails=$((fails+1)); }
withsec "- a | secret | b | c"; out="$(run --owner-checks "$fi")"; rc=$?; check "--owner-checks: one open" 1 "$rc"; contains "--owner-checks: prints the line" "- a | secret | b | c" "$out"
table "$r1" "$r2" "$r3" "$r4" "$rb1"; out="$(run --owner-checks "$fi")"; rc=$?; check "--owner-checks: no section" 0 "$rc"
# a fast-track record written as ship-workflow.md says (a table, the section, a fast-track verdict) passes with a Head after the cutoff
printf 'ran the check\n' >"$item/proof/check.txt"
chk="| ✅ pass (run) | check | The project's check. | Ran it on the branch. | Green. | proof/check.txt | $c |"
withsec none; sed -i.bak 's/^Verdict: ready$/Verdict: ready (fast track: https:\/\/example.com\/pr\/1)/; s/^\(| ✅ pass (look) | B1 .*\)$/\1\n'"$(printf '%s' "$chk" | sed 's/[&|\\/]/\\&/g')"'/' "$fi"; rm -f "$fi.bak"
gate; check "a fast-track record with the section, after the cutoff" 0 "$rc"; [ -z "$out" ] || echo "  fast track printed: $out"
export AGENT_KIT_OWNER_SECTION_FROM=9999999999   # the rest of the suite is about older files
# --- the fast track's check row ---------------------------------------------------------------------------------------------------
printf 'ran the check\n' >"$item/proof/check.txt"
chk="| ✅ pass (run) | check | The project's check. | Ran it on the branch. | Green. | proof/check.txt | $c |"
record_fast() { table "$@"; sed -i.bak 's/^Verdict: ready$/Verdict: ready (fast track: https:\/\/example.com\/pr\/1)/' "$fi"; rm -f "$fi.bak"; }
record_fast "$r1" "$r2" "$r3" "$r4" "$rb1"; refused "fast track with no check row" "no 'check' row"
record_fast "$r1" "$r2" "$r3" "$r4" "$rb1" "$chk"; ok "fast track: a check row with a short hash"

exit "$fails"
