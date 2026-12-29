#!/usr/bin/env bash
# kit/bin/gates/playtest-verdict, proof of done: the plan in item.md (`Proof:` lines under `## Done when` and `## Must not break`)
# against the `## Proof` rows of playtest.md. Exit 0 when every planned id has one valid pass, planned late or accepted row;
# 1 for a missing, extra, duplicate, failed or unproven row, a changed type, bad evidence, a stale row, no check pass, a bad
# `Open findings:` line; 2 for a malformed plan or row. `--plan FILE` checks the plan alone. No plan: a warning, exit 0.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_BAD=2
readonly ID_TWO=2
readonly ID_THREE=3
readonly ID_NINE=9
readonly LATE_ID=4   # the late line of the standard plan
readonly PASS_MAX_AGE_SECS=604800   # lib.sh LIB_PASS_MAX_AGE
readonly MORE_B_IDS="2 3 4 5"   # B2 to B5: with B1 that is five Must not break lines
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
fv="$src/kit/bin/gates/playtest-verdict"
adapter="$tmp/adapter.json"
printf '{"check": "true", "test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"
export AGENT_KIT_PROJECT="$adapter"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
g() { git -C "$repo" "$@"; }
put() { mkdir -p "$(dirname "$repo/$1")"; printf '%s\n' "$2" >"$repo/$1"; }   # put PATH TEXT
save() { g add -A; g commit -q -m "$1"; }
put src/a.txt "a1
a2
a3
a4
a5
a6
a7
a8"
put src/b.txt b; put docs.txt d; put tests/t.test.txt "test: refuses a future date"
save base
g checkout -q -b feature
put src/a.txt "A1
a2
a3
a4
a5
a6
a7
a8"
put docs.txt d-item; put tests/t.test.txt "test: refuses a future date (item)"
save item-change
c1="$(g rev-parse HEAD)"

item="$tmp/item"; mkdir -p "$item/manual-check" "$item/proof"
fi="$item/playtest.md"
common="$(g rev-parse --path-format=absolute --git-common-dir)"
tipof() { g rev-parse HEAD; }
mark_checked() {
  local check_cmd out rc
  check_cmd="$(jq -r '.check // empty' "$adapter")"
  [ -n "$check_cmd" ] || return 0
  out="$(cd "$repo" && "$src/kit/bin/checks/check-commit" "$(tipof)" 2>&1)"; rc=$?
  check "fixture check-commit pass" 0 "$rc"
  [ "$rc" -eq 0 ] || echo "$out"
}
unmark_checked() { rm -f "$common/agent-kit/checks/"* "$common/agent-kit/ledger.tsv"; }
write_plan() {   # write_plan [SIZE]: the standard plan
  cat >"$item/item.md" <<EOF
Title: A made-up item
Size: ${1:-M} (owner, 2026-12-01)

## Done when
1. A take made today shows its time.
   Proof: look | open the takes list, dark, en and uk | "Today, HH:MM"
2. A future date is refused.
   Proof: test | POST a take dated tomorrow | 400, nothing stored
3. No doc uses the old name.
   Proof: run | git grep -n final-cut -- docs | no output, exit 1
4. The desktop menu shows it.
   Proof: late | open the desktop build | the entry is there
## Must not break
B1. Nearby: the History table.
   Proof: look | open History | same rows as before
EOF
}
open_line="Open findings: none"
write_record() {   # write_record ROW...: playtest.md with the rows, the open line, and Head: tip
  { printf '# Playtest\n\nSummary.\n\n## Proof\n'; for r in "$@"; do printf -- '- %s\n' "$r"; done
    printf '%s\n\nHead: %s\nVerdict: %s\n' "$open_line" "$(tipof)" "${VERDICT:-ready}"; } >"$fi"
}
evidence() { printf 'saved\n' >"$item/manual-check/1.png"; printf 'saved\n' >"$item/manual-check/b1.png"; printf 'no output, exit 1\n' >"$item/proof/3.txt"; }
good_rows() {   # good_rows [COMMIT]
  local c="${1:-$c1}"
  r1="1 | pass | look | $c | manual-check/1.png | \"Today, 21:46\""
  r2="2 | pass | test | - | tests/t.test.txt#refuses a future date | 400"
  r3="3 | pass | run | $c | proof/3.txt | no output, exit 1"
  r4="4 | late | release | the desktop build, /release step 4"
  rb1="B1 | pass | look | $c | manual-check/b1.png | same rows"
}
good() { write_plan; evidence; mark_checked; good_rows "$@"; open_line="Open findings: none"; VERDICT=ready; write_record "$r1" "$r2" "$r3" "$r4" "$rb1"; }
run() { ( cd "$repo" && "$fv" "$@" 2>&1 ); }
readonly WARN_NO_SECTION='warning:.*Only you can check'   # an older file with no section passes with this one warning on stderr
gate() { out="$(run --rev "$(tipof)" "$fi")"; rc=$?; out="$(grep -v -- "$WARN_NO_SECTION" <<<"$out")"; }
oneline() { [ -n "$2" ] && [ "$(printf '%s\n' "$2" | wc -l | tr -d ' ')" = 1 ] || { echo "  $1: expected one line, got: ${2:-nothing}"; fails=$((fails+1)); }; }
ok() { gate; check "$1" 0 "$rc"; [ -z "$out" ] || { echo "  $1: a passing gate printed: $out"; fails=$((fails+1)); }; }
refused() { gate; check "$1" 1 "$rc"; oneline "$1" "$out"; contains "$1: says why in the usual form" "playtest-verdict: not ready: " "$out"; }   # refused LABEL [TEXT]
malformed() { gate; check "$1" "$EXIT_BAD" "$rc"; }

# --- exit 0 ---------------------------------------------------------------------------------------------------------------------
good; ok "control: every planned line has a valid row (pass, pass, pass, late, pass)"
good; write_record "$r1" "$r2" "$r3" "4 | accepted | owner, 2026-12-18 | the desktop build is not at hand" "$rb1"
ok "an accepted row by the owner counts"
good; write_record "$r1" "$r2" "$r3" "4 | pass | look | $c1 | manual-check/1.png | seen" "$rb1"
ok "a planned late line proved early with a pass row counts"
good; open_line="Open findings: older: B12, B13"; write_record "$r1" "$r2" "$r3" "$r4" "$rb1"
ok "Open findings: older: <filed ids> is allowed"
good; VERDICT="ready (owner accepted: the layout of slice a)"; write_record "$r1" "$r2" "$r3" "$r4" "$rb1"
ok "the same record under an owner-accepted verdict"

# --- exit 1: the rows -----------------------------------------------------------------------------------------------------------
good; write_record "$r1" "$r2" "$r4" "$rb1"
refused "row 3 missing"; contains "names the line" "$ID_THREE" "$out"; contains "says what to do" "Prove it" "$out"
good; write_record "$r1" "$r2" "$r3" "$r4" "$rb1" "9 | pass | look | $c1 | manual-check/1.png | x"
refused "an extra row (9 is not in the plan)"; contains "names the extra row" "$ID_NINE" "$out"
good; write_record "$r1" "$r1" "$r2" "$r3" "$r4" "$rb1"
refused "a duplicate row"; contains "names the duplicate" "2 proof rows for 1" "$out"
good; write_record "1 | fail | the time shows 21:46 without Today" "$r2" "$r3" "$r4" "$rb1"
refused "a fail row"; contains "names the line" "1 failed" "$out"
good; write_record "$r1" "$r2" "3 | unproven | no shell here | run it on the owner's machine" "$r4" "$rb1"
refused "an unproven row"; contains "names the next step" "run it on the owner" "$out"
good; write_record "$r1" "$r2" "$r3" "4 | accepted | autoloop, 2026-12-18 | tired" "$rb1"
refused "an accepted row by anyone but the owner"
good; write_record "$r1" "$r2" "$r3" "4 | accepted | owner, 2026-12-18 | fine" "2 | late | release | later" "$rb1"
refused "a row marked late for a line the plan did not plan as late"
good; write_record "$r1" "2 | late | release | later" "$r3" "$r4" "$rb1"
refused "no line becomes late after planning"; contains "says so" "late" "$out"

good; write_record
refused "a Proof section with no row at all (bash 3.2 and an empty array)"; contains "names the first line" "no proof row for 1" "$out"
# changed proof type
good; write_record "$r1" "$r2" "3 | pass | test | - | tests/t.test.txt#refuses a future date | 400" "$r4" "$rb1"
refused "type differs from the plan, no Changed: line"; contains "names the Changed: line" "Changed:" "$out"
good; write_record "$r1" "$r2" "3 | pass | test | - | tests/t.test.txt#refuses a future date | 400" "$r4" "$rb1"
perl -0pi -e 's/(   Proof: run[^\n]*\n)/$1   Changed: test (a test is cheaper and proves the same)\n/' "$item/item.md"
ok "type differs, a Changed: line under the plan line"
good; perl -0pi -e 's/(   Proof: run[^\n]*\n)/$1   Changed: look (it was a screen)\n/; s/Proof: run/Proof: late/' "$item/item.md"
write_record "$r1" "$r2" "$r3" "$r4" "$rb1"
refused "a Changed: line that makes a planned line late"; contains "says late" "late" "$out"

# evidence
good; : >"$item/manual-check/1.png"
refused "an empty evidence file"; contains "names it" "manual-check/1.png" "$out"
good; rm -f "$item/proof/3.txt"
refused "a missing evidence file"; contains "names it" "proof/3.txt" "$out"
good; write_record "$r1" "2 | pass | test | - | tests/gone.test.txt#refuses a future date | 400" "$r3" "$r4" "$rb1"
refused "a test file that is not at the tip"; contains "names the file" "tests/gone.test.txt" "$out"
good; write_record "$r1" "2 | pass | test | - | tests/t.test.txt#refuses tomorrow | 400" "$r3" "$r4" "$rb1"
refused "a test name that is not in the file"; contains "names the text" "refuses tomorrow" "$out"
good; unmark_checked
refused "no recorded check pass for the tip"; contains "says how to get one" "check-commit" "$out"
good; unmark_checked; mkdir -p "$common/agent-kit/checks"; date -u +%Y-%m-%dT%H:%M:%SZ >"$common/agent-kit/checks/$(tipof)"
refused "a bare marker is no recorded check pass"; contains "a bare marker: says how to get a pass" "check-commit" "$out"
good; AGENT_KIT_LEDGER_NOW=$(( $(date +%s) + PASS_MAX_AGE_SECS + 1 )) refused "an expired check pass"
contains "an expired pass: says how to get one" "check-commit" "$out"
good; printf '{"check": "true # another check", "test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"
refused "a pass of another check than the declared one"; contains "another check: says how to get a pass" "check-commit" "$out"
printf '{"check": "true", "test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"
good; printf '{"test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"; unmark_checked
ok "a project with no check key has no record to read: not blocked"
printf '{"check": "true", "test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"

# open findings
good; open_line="Open findings: a defect of this change in the date parser"; write_record "$r1" "$r2" "$r3" "$r4" "$rb1"
refused "Open findings: a defect of this change"
good; open_line=""; write_record "$r1" "$r2" "$r3" "$r4" "$rb1"; { grep -v '^$' "$fi" | grep -v '^Open findings:' >"$fi.new"; mv "$fi.new" "$fi"; }
refused "no Open findings line"; contains "says what to write" "Open findings: none" "$out"
good; open_line="Open findings: older:"; write_record "$r1" "$r2" "$r3" "$r4" "$rb1"
refused "older: with no filed id"
good; { grep -v '^## Proof' "$fi" | grep -v '^- ' | grep -v '^Open findings' >"$fi.new"; mv "$fi.new" "$fi"; }
refused "no Proof section at all"; contains "names the section" "## Proof" "$out"

# --- exit 2: malformed ----------------------------------------------------------------------------------------------------------
good; write_record "$r1" "$r2" "3 | pass | run | nothex | proof/3.txt | x" "$r4" "$rb1"
malformed "a run row with a commit that is not 40 hex"
good; write_record "$r1" "$r2" "3 | pass | run | $c1 | proof/3.txt" "$r4" "$rb1"
malformed "a pass row with five fields"
good; write_record "$r1" "$r2" "$r3" "4 | maybe | x" "$rb1"
malformed "an unknown row status"
good; write_record "$r1" "$r2" "$r3" "$r4" "$rb1" "this is not a row"; sed -i.bak 's/^- this is not a row/this is not a row/' "$fi"; rm -f "$fi.bak"
malformed "a line in the Proof section that is no row"
good; perl -0pi -e 's/   Proof: test[^\n]*\n//' "$item/item.md"
malformed "a plan line with no Proof: line"; contains "names the line" "$ID_TWO" "$out"
good; perl -0pi -e 's/Proof: look \| open the takes list, dark, en and uk \|/Proof: look | open the takes list |/' "$item/item.md"; sed -i.bak 's/| "Today, HH:MM"/| a | b/' "$item/item.md"; rm -f "$item/item.md.bak"
malformed "a Proof: line with four fields"
good; perl -0pi -e 's/Proof: look \| open the takes list/Proof: peek | open the takes list/' "$item/item.md"
malformed "a proof type that is not test, run, look or late"
good; perl -0pi -e 's/## Must not break\n.*//s' "$item/item.md"
malformed "no Must not break section"
good; perl -0pi -e 's/B1\. Nearby: the History table\.\n   Proof: look \| open History \| same rows as before\n/none (a new screen, nothing near it)\n/' "$item/item.md"
write_record "$r1" "$r2" "$r3" "$r4"
ok "Must not break: none (<reason>) needs no B rows"

# --- --plan ---------------------------------------------------------------------------------------------------------------------
good; out="$(run --plan "$item/item.md")"; rc=$?; check "--plan: a good plan" 0 "$rc"
write_plan XS; printf 'B2. Another.\n   Proof: test | x | y\nB3. A third.\n   Proof: test | x | y\n' >>"$item/item.md"
out="$(run --plan "$item/item.md")"; rc=$?; check "--plan: three Must not break lines on an XS item" "$EXIT_BAD" "$rc"; contains "--plan: says the limit" "Must not break" "$out"
write_plan M; for n in $MORE_B_IDS; do printf 'B%s. More.\n   Proof: test | x | y\n' "$n" >>"$item/item.md"; done
out="$(run --plan "$item/item.md")"; rc=$?; check "--plan: five Must not break lines on an M item" 0 "$rc"
printf 'B6. One too many.\n   Proof: test | x | y\n' >>"$item/item.md"
out="$(run --plan "$item/item.md")"; rc=$?; check "--plan: six Must not break lines on an M item" "$EXIT_BAD" "$rc"
write_plan; perl -0pi -e 's/   Proof: late[^\n]*\n//' "$item/item.md"
out="$(run --plan "$item/item.md")"; rc=$?; check "--plan: a line with no Proof:" "$EXIT_BAD" "$rc"
out="$(run --plan "$tmp/nope.md")"; rc=$?; check "--plan: unreadable plan" "$EXIT_BAD" "$rc"

# --- no plan: a warning and a pass ------------------------------------------------------------------------------------------------
good; printf 'Title: old item\n\n## Done when\n1. A.\n' >"$item/item.md"
gate; check "no Proof: lines in item.md: pass" 0 "$rc"; contains "no plan: warns" "warning" "$out"
good; rm -f "$item/item.md"
gate; check "no item.md: pass" 0 "$rc"; contains "no item.md: warns" "warning" "$out"

# --- develop merged in: proof keyed on contents ---------------------------------------------------------------------------------
# main moves: first a commit in another file than the item's, then one in the file the item changed (another line of it).
sed_commit() { sed "s/$c1/$t/" <<<"$1"; }   # a row made again at the commit in $t
g checkout -q main
put src/b.txt b-develop; save "develop: other file"
# a rebase: the row's commit is no longer on the branch, the contents the item changed are the same
g checkout -q -b rebased main; g cherry-pick "$c1" >/dev/null 2>&1
good; ok "a rebase onto develop: rows made at the old commit count, their files are the same"
g checkout -q -f feature; g branch -q -D rebased
g merge -q --no-ff --no-edit main >/dev/null 2>&1
good; ok "develop merged in, no overlap: look and run rows made before the merge still count"
g checkout -q main
put src/a.txt "a1
a2
a3
a4
a5
a6
a7
A8"; save "develop: same file as the item"
g checkout -q feature; g merge -q --no-ff --no-edit main >/dev/null 2>&1
good; refused "develop merged in with overlap: src/a.txt differs between the proof and the tip"; contains "names the row" "row 1" "$out"; contains "says what to redo" "again" "$out"
good; t="$(tipof)"; write_record "$r1" "$r2" "$(sed_commit "$r3")" "$r4" "$rb1"
refused "only stale rows are done again: row 1 is still stale"; contains "names row 1" "row 1" "$out"
good; t="$(tipof)"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")"
ok "every stale row done again at the tip"

# an own fix after the proof
put src/a.txt "A1
a2
a3
a4
a5
a6
a7
A8-fixed"; save "own fix to the item's file"
good; refused "an own fix in a file the item changed at the proof: the rows are stale"
good; t="$(tipof)"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")"
ok "the same rows made at the new tip"

# test_paths are ignored; with runtime files changed, only runtime_paths count (rows made at the fix above)
fixc="$(tipof)"
put tests/t.test.txt "test: refuses a future date (item, again)"; save "touch a test file"
good "$fixc"; ok "a test file the item changed differs: ignored (test_paths)"
put docs.txt d-later; save "touch a doc"
good "$fixc"; ok "a doc the item changed differs, the item also changed runtime files: only src/** counts"
printf '{"check": "true", "test_paths": ["tests/**"], "runtime_paths": ["nothing/**"]}\n' >"$adapter"
good "$fixc"; refused "the item changed no runtime file: every changed file counts, and docs.txt differs"
printf '{"check": "true", "test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"

# --- the fast track: ready (fast track: <url>), --base, and the check row of a project with no `check` key ------------------------
# The first block above ran last on `feature`; go back to a clean state: rows made at the tip, no check key in the adapter.
g checkout -q -f feature
printf '{"test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"
fast="ready (fast track: https://example.com/pr/1)"
good; t="$(tipof)"; unmark_checked
write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")"
VERDICT="$fast"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")"
refused "fast track, no adapter check key, no check row"; contains "asks for the check row" "check" "$out"
printf 'ran the check\n' >"$item/proof/check.txt"
VERDICT="$fast"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")" "check | pass | run | $t | proof/check.txt | green"
ok "fast track: a check row at the tip counts, and the verdict form is accepted"
g checkout -q -b same-tree feature; g commit -q --allow-empty -m "same tree, new commit"
t="$(g rev-parse HEAD~1)"
VERDICT="$fast"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")" "check | pass | run | $t | proof/check.txt | green"
ok "a check row stays valid while its commit's tree equals the tip's"
put src/b.txt "b-again"; save "a tree change after the check"
VERDICT="$fast"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")" "check | pass | run | $t | proof/check.txt | green"
refused "a check row whose commit's tree differs from the tip's"; contains "names the check row" "check" "$out"
g checkout -q -f feature; g branch -q -D same-tree
VERDICT=ready; t="$(tipof)"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")"
ok "a plain ready needs no check row when the adapter has no check key"
VERDICT="ready (fast track: )"; write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")"
malformed_or_refused() { gate; [ "$rc" -ne 0 ] || { echo "  $1: expected a refusal, got 0"; fails=$((fails+1)); }; }
malformed_or_refused "fast track with an empty url"
# --base: the base the staleness reads
printf '{"check": "true", "test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"
good "$fixc"; mark_checked
out="$(run --rev "$(tipof)" --base nobranch "$fi")"; rc=$?; check "--base: a ref that is not a commit" "$EXIT_BAD" "$rc"
out="$(run --rev "$(tipof)" --base main "$fi")"; rc=$?; check "--base: a ref that is a commit, rows made at the fix" 0 "$rc"

# --- --release: a late row needs a later pass row, or a line under `## After release (exception)` in manual-check.md -------------
g checkout -q -f feature
printf '{"check": "true", "test_paths": ["tests/**"], "runtime_paths": ["src/**"]}\n' >"$adapter"
release() { out="$(run --release "$fi")"; rc=$?; }
r4pass="4 | pass | look | $c1 | manual-check/4.png | the entry is there"
good; printf 'saved\n' >"$item/manual-check/4.png"
write_record "$r1" "$r2" "$r3" "$r4" "$rb1" "$r4pass"
release; check "--release: a late row with a later pass row" 0 "$rc"; [ -z "$out" ] || { echo "  --release: a passing run printed: $out"; fails=$((fails+1)); }
good; printf 'saved\n' >"$item/manual-check/4.png"
write_record "$r1" "$r2" "$r3" "$rb1" "$r4pass" "$r4"
release; check "--release: the pass row comes before the late row" 1 "$rc"; oneline "--release: before" "$out"; contains "--release: names the row" "row 4" "$out"
good
release; check "--release: a late row and nothing later" 1 "$rc"; oneline "--release: nothing later" "$out"
contains "--release: says what to do" "release" "$out"
good; write_record "$r1" "$r2" "$r3" "$r4" "$rb1" "$r4pass"; rm -f "$item/manual-check/4.png"
release; check "--release: the later pass row has no evidence" 1 "$rc"; contains "--release: names the evidence" "manual-check/4.png" "$out"
good; printf '# Manual check\n- 1: pass\n\n## After release (exception)\n- %s: no CDP endpoint for the desktop build\n' "$LATE_ID" >"$item/manual-check.md"
release; check "--release: a late line under After release (exception)" 0 "$rc"
good; printf '# Manual check\n\n## Left for the release\n- %s: the desktop menu\n\n## After release (exception)\n- %s: something else\n' "$LATE_ID" "$ID_NINE" >"$item/manual-check.md"
release; check "--release: the exception names another line, and the late line is listed only under Left for the release" 1 "$rc"
good; write_record "$r1" "$r2" "$r3" "$r4" "$rb1" "4 | pass | maybe | $c1 | manual-check/4.png | x"
release; check "--release: a malformed row" "$EXIT_BAD" "$rc"
good; write_record "$r1" "$r2" "$r3" "$rb1"
release; check "--release: no late row at all" 0 "$rc"
good; printf 'saved\n' >"$item/manual-check/4.png"; t="$(tipof)"
write_record "$(sed_commit "$r1")" "$r2" "$(sed_commit "$r3")" "$r4" "$(sed_commit "$rb1")" "$r4pass"
gate; check "the land gate still refuses two rows for one id" 1 "$rc"; contains "the land gate names the duplicate" "2 proof rows for 4" "$out"

exit "$fails"
