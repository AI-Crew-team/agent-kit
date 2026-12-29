#!/usr/bin/env bash
# kit/bin/gates/brief-ready FILE...: exit 1 while a brief or handoff still holds an owner question without an answer or a
# default, 0 when every question is settled, 2 on bad input. Fixture text is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly MARKED_LINE=3
readonly MARKED_BOLD_LINE=4
readonly SETTLED_DAY=8
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
br="$src/kit/bin/gates/brief-ready"
run() { "$br" "$@" 2>&1; }

printf '# Brief\n\nBuild the widget.\n\n## Decisions\n- Decided: blue.\n' >"$tmp/ready.md"
out="$(run "$tmp/ready.md")"; rc=$?; check "no questions" 0 "$rc"; contains "ready line" "Build status: ready" "$out"

printf '# Brief\n\nOwner question: which colour?\n- **Owner question:** which size?\n' >"$tmp/marked.md"
out="$(run "$tmp/marked.md")"; rc=$?; check "marked questions" 1 "$rc"
contains "counts both" "Build status: not ready, 2 owner questions" "$out"
contains "names file and line" "$tmp/marked.md:$MARKED_LINE:" "$out"; contains "bold marker" "$tmp/marked.md:$MARKED_BOLD_LINE:" "$out"

# A handoff with a questions section passed on to the next session.
printf '# Handoff\n\n## Questions for the owner\n1. A1 which repo layout?\n2. A2 which test runner?\n\n## Next\n- run the build\n' >"$tmp/section.md"
out="$(run "$tmp/section.md")"; rc=$?; check "a questions section" 1 "$rc"
contains "counts the section items" "not ready, 2 owner questions" "$out"; lacks "a later section is not questions" "run the build" "$out"

printf '## Open questions\n- Open: which size? Default for now: medium.\n- Decided: blue, owner %s Dec.\n\nSome prose under it.\n' "$SETTLED_DAY" >"$tmp/settled.md"
out="$(run "$tmp/settled.md")"; rc=$?; check "defaults and decisions are settled" 0 "$rc"
printf '## Open questions\n- Open: which size?\n' >"$tmp/nodefault.md"
out="$(run "$tmp/nodefault.md")"; rc=$?; check "Open without a default" 1 "$rc"

# clarify's `My call: <decision> (<why>)` is settled, like `Decided:`; also under a questions heading and after a bold mark.
printf '## Open questions\n- My call: blue (the code already uses it).\n- **My call:** small (cheap to undo).\n- Owner question: which tone?\n' >"$tmp/mycall.md"
out="$(run "$tmp/mycall.md")"; rc=$?; check "My call lines are settled" 1 "$rc"
contains "only the real question counts" "not ready, 1 owner question" "$out"; lacks "My call is not listed" "My call" "$out"
printf '## Questions\n- my call: blue (why).\n' >"$tmp/mycall2.md"
out="$(run "$tmp/mycall2.md")"; rc=$?; check "My call, any case, alone" 0 "$rc"
printf 'Owner question: My call: x\n' >"$tmp/mycall3.md"
out="$(run "$tmp/mycall3.md")"; rc=$?; check "My call inside a question line stays a question" 1 "$rc"
out="$(run --help)"; contains "--help names My call" "My call:" "$out"

# shellcheck disable=SC2016  # the backticks are Markdown, not a command
printf '# Brief\n```\nOwner question: inside a code block\n## Questions\n- not real\n```\n' >"$tmp/fence.md"
out="$(run "$tmp/fence.md")"; rc=$?; check "code blocks are skipped" 0 "$rc"

out="$(run "$tmp/ready.md" "$tmp/marked.md")"; rc=$?; check "several files" 1 "$rc"; contains "several files counted" "not ready, 2 owner questions" "$out"
out="$(run "$tmp/marked.md" | tail -n 1)"; contains "status is the last line" "Build status:" "$out"

out="$(run)"; rc=$?; check "no arguments" "$EXIT_USAGE" "$rc"
out="$(run "$tmp/missing.md")"; rc=$?; check "missing file" "$EXIT_USAGE" "$rc"
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/gates/brief-ready FILE..." "$out"

# --slice FILE: owner questions, then the fields, the paths and "Nothing else changes". Run in a throwaway worktree.
repo="$tmp/slice-repo"; mkdir -p "$repo/kit/bin"; git init -q "$repo"; echo x >"$repo/kit/bin/real.sh"; echo x >"$repo/README.md"
runs() { (cd "$repo" && "$br" --slice "$@" 2>&1); }
slice() {   # slice FILE [tests-section-body] [extra-line]
  { printf '# Slice\n\n## Goal\nBuild it.\n\n## Done when\n- It works.\n\n## Must not break\n- none (new code)\n\n## Decisions\n- Decided: blue.\n\n## Seams\n- none (single file)\n\n'
    printf '## Existing tests this change can break\n%s\n' "${2:-none (nothing reads it)}"
    [ -z "${3:-}" ] || printf '\n%s\n' "$3"
  } >"$1"
}
slice "$tmp/s-ok.md"
out="$(runs "$tmp/s-ok.md")"; rc=$?; check "complete slice" 0 "$rc"; contains "slice ready" "Brief status: ready" "$out"
for field in "Goal" "Done when" "Must not break" "Decisions" "Seams" "Existing tests this change can break"; do
  /usr/bin/grep -v -F "## $field" "$tmp/s-ok.md" >"$tmp/s-nofield.md"
  out="$(runs "$tmp/s-nofield.md")"; rc=$?; check "missing $field" 1 "$rc"; contains "names $field" "$field" "$out"
  contains "problem count for $field" "Brief status: not ready, 1 problem" "$out"
done
printf '# Slice\n### goal\nx\n## DONE WHEN\n- x\n## Must not break\nnone (x)\n## Decisions\nnone (x)\n## Seams\nnone (x)\n## Existing tests this change can break\nnone (x)\n' >"$tmp/s-case.md"
out="$(runs "$tmp/s-case.md")"; rc=$?; check "heading case and level" 0 "$rc"
sed 's/^- none (new code)$//' "$tmp/s-ok.md" >"$tmp/s-empty.md"
out="$(runs "$tmp/s-empty.md")"; rc=$?; check "empty section" 1 "$rc"; contains "empty section named" "Must not break" "$out"

slice "$tmp/s-path.md" "none (x)" '- Edit `kit/bin/missing.sh` and `kit/bin/real.sh`.'
out="$(runs "$tmp/s-path.md")"; rc=$?; check "missing path" 1 "$rc"
pl="$(/usr/bin/grep -n -F "missing.sh" "$tmp/s-path.md" | cut -d: -f1)"; contains "path line" "$tmp/s-path.md:$pl: no such path" "$out"
contains "missing path printed" "no such path: kit/bin/missing.sh" "$out"; lacks "real path passes" "no such path: kit/bin/real.sh" "$out"
slice "$tmp/s-new.md" "none (x)" '- Add `kit/bin/missing.sh` (new).'
out="$(runs "$tmp/s-new.md")"; rc=$?; check "(new) path skipped" 0 "$rc"
# shellcheck disable=SC2016  # the backticks are Markdown, not a command
slice "$tmp/s-nonpath.md" "none (x)" 'See `https://example.com/a/b`, run `kit/bin/real.sh --flag now`, glob `kit/bin/*.sh`, `kit-bin/stages/loop`, `kit-docs/stages.md`, `foo`.'
out="$(runs "$tmp/s-nonpath.md")"; rc=$?; check "url, command, glob, kit-bin are not paths" 0 "$rc"

slice "$tmp/s-else.md" "- \`README.md\`" 'Nothing else changes.'
out="$(runs "$tmp/s-else.md")"; rc=$?; check "Nothing else changes with a listed test" 1 "$rc"; contains "says why" "Nothing else changes" "$out"
slice "$tmp/s-else-ok.md" "none (no test reads it)" 'NOTHING ELSE CHANGES.'
out="$(runs "$tmp/s-else-ok.md")"; rc=$?; check "Nothing else changes with none" 0 "$rc"

# The section may be prose with no path; only a listed path refuses it.
slice "$tmp/s-else-prose.md" "No test file reads these docs; affected-tests printed nothing." 'Nothing else changes.'
out="$(runs "$tmp/s-else-prose.md")"; rc=$?; check "Nothing else changes with a prose section" 0 "$rc"; contains "prose section is ready" "Brief status: ready" "$out"
git -C "$repo" add kit/bin/real.sh README.md
slice "$tmp/s-else-tab.md" "$(printf 'kit/bin/real.sh\tnames kit/bin/other.sh')" 'Nothing else changes.'
out="$(runs "$tmp/s-else-tab.md")"; rc=$?; check "Nothing else changes with an affected-tests line" 1 "$rc"; contains "tab line named" "Nothing else changes" "$out"
slice "$tmp/s-tab-only.md" "$(printf 'kit/bin/real.sh\tnames kit/bin/other.sh')"
out="$(runs "$tmp/s-tab-only.md")"; rc=$?; check "an affected-tests line without the sentence" 0 "$rc"
slice "$tmp/s-else-word.md" "Only the word README appears here, no path." 'Nothing else changes.'
out="$(runs "$tmp/s-else-word.md")"; rc=$?; check "a first word that is no tracked file" 0 "$rc"

slice "$tmp/s-q.md" "none (x)" 'Owner question: which colour?'
out="$(runs "$tmp/s-q.md")"; rc=$?; check "owner question in a slice" 1 "$rc"; contains "question printed" "Owner question: which colour" "$out"

out="$(runs)"; rc=$?; check "--slice without a file" "$EXIT_USAGE" "$rc"
out="$(runs "$tmp/none.md")"; rc=$?; check "--slice missing file" "$EXIT_USAGE" "$rc"
out="$(run --slice "$tmp/s-ok.md" "$tmp/s-ok.md")"; rc=$?; check "--slice with two files" "$EXIT_USAGE" "$rc"
out="$(run "$tmp/ready.md")"; rc=$?; check "old form still works" 0 "$rc"; contains "old form status" "Build status: ready" "$out"

[ "$fails" = 0 ] && echo "brief-ready: all tests pass"
exit "$fails"
