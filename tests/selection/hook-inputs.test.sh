#!/usr/bin/env bash
# bin/hook-inputs.tsv, the table that tells bin/tests-affected which hook suites a shared file belongs to: for each shared file, the
# exact hooks. The list below is written by hand from the hooks' sources, not read from the table. Then: the helpers that the
# structure and code-check suites share. Works on a copy with the repository's own hooks, table and suites; runs none of them.
# reads: tests/scaffold-checks tests/scaffold-stops kit/hooks kit/project-checks kit/templates/project/structure tests/structure tests/code-checks tests/lang-checks
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
readonly GUARDS="command-guard leftovers merge-word push-guard"
readonly TABLE=bin/hook-inputs.tsv SELECTOR=bin/tests-affected
# PATH|hooks, in the order of their names
expected="kit/hooks/agy-guard/denied.pl|agy-guard command-guard leftovers
kit/hooks/bg-job/run.sh|bg-job command-guard leftovers
kit/hooks/bg-job/scan.pl|bg-job command-guard leftovers
kit/hooks/cleanup-handback/handback.pl|cleanup-handback
kit/hooks/command-guard/run.sh|command-guard leftovers
kit/hooks/check-guard/run.sh|check-guard command-guard leftovers
kit/hooks/command-guard/maps/common.jq|command-guard leftovers
kit/hooks/empty-search/run.sh|empty-search
kit/hooks/kill-guard/kills.pl|command-guard kill-guard leftovers
kit/hooks/lanify-reminder/run.sh|lanify-reminder
kit/hooks/leftovers/record.sh|command-guard leftovers
kit/hooks/leftovers/session.pl|command-guard leftovers
kit/hooks/leftovers/state.sh|command-guard leftovers
kit/hooks/merge-word/asks.pl|command-guard leftovers merge-word
kit/hooks/merge-word/cheap.sh|command-guard leftovers merge-word
kit/hooks/merge-word/grants.sh|command-guard leftovers merge-word
kit/hooks/merge-word/lands.pl|command-guard leftovers merge-word
kit/hooks/merge-word/request.sh|$GUARDS
kit/hooks/merge-word/rest.pl|command-guard leftovers merge-word
kit/hooks/merge-word/review.sh|command-guard leftovers merge-word
kit/hooks/push-guard/alone.pl|$GUARDS
kit/hooks/push-guard/guard.sh|check-guard command-guard kill-guard leftovers merge-word push-guard spec-guard temp-rm
kit/hooks/push-guard/push-options.pl|$GUARDS
kit/hooks/push-guard/pushes.pl|command-guard leftovers push-guard
kit/hooks/push-guard/shell-reader.pl|agy-guard check-guard cleanup-handback command-guard kill-guard leftovers merge-word push-guard spec-guard temp-rm
kit/hooks/push-guard/tags.sh|$GUARDS
kit/hooks/reviewed-fixture.sh|command-guard merge-word push-guard
kit/hooks/spec-guard/commits.pl|command-guard leftovers spec-guard
kit/hooks/spec-guard/run.sh|command-guard leftovers spec-guard
kit/hooks/temp-rm/run.sh|command-guard leftovers temp-rm
kit/hooks/temp-rm/targets.pl|command-guard leftovers temp-rm
kit/hooks/thread-leave/run.sh|thread-leave
kit/hooks/watch/run.sh|watch
kit/settings/claude/deny.json|command-guard leftovers
kit/bin/cleanup/leftovers|leftovers
kit/bin/checks/check-pipeline|check-guard command-guard leftovers
kit/bin/checks/full-check.pl|check-guard command-guard leftovers
kit/bin/checks/test-run.pl|check-guard command-guard leftovers
kit/bin/checks/commit-hooks|update-check
kit/bin/checks/project-checks|update-check
kit/bin/gates/build-ended|next-step
kit/bin/gates/next-step|next-step
kit/bin/gates/playtest-handoff|next-step
kit/bin/gates/reviewed|$GUARDS
kit/bin/gates/ship-plan|$GUARDS
kit/bin/gates/spec-approved|command-guard leftovers merge-word next-step
kit/bin/stages/feature-docs|command-guard leftovers merge-word next-step spec-guard
kit/bin/host/lanify-sessions|lanify-reminder
kit/bin/host/lanify-shared/connection.sh|lanify-reminder
kit/bin/host/lanify-shared/folder-state.sh|lanify-reminder
kit/bin/landing/branch-cleanup.sh|command-guard leftovers merge-word next-step
kit/bin/landing/landed-refs|leftovers next-step
kit/bin/landing/owner-record.sh|$GUARDS
kit/bin/landing/removal-setting.sh|command-guard leftovers merge-word next-step push-guard session-sweep update-check
kit/bin/landing/sweep|session-sweep
kit/bin/landing/task-files-lib.sh|leftovers next-step
kit/bin/landing/worktree-guard.sh|command-guard leftovers temp-rm
kit/bin/lib.sh|check-guard command-guard lanify-reminder leftovers merge-word next-step push-guard round-limit session-sweep spec-guard thread-leave update-check
kit/bin/machine-settings.sh|update-check
kit/bin/models/model|round-limit
kit/bin/models/resolve-models|update-check
kit/bin/models/tier|round-limit
kit/bin/open-repos.pl|command-guard leftovers push-guard
kit/bin/ship/prerequisites|command-guard leftovers merge-word next-step
kit/bin/ship/prerequisites.sh|command-guard leftovers merge-word next-step
kit/bin/ship/related-repo|command-guard leftovers merge-word next-step
kit/bin/slices/build-order|next-step
kit/bin/slices/parent-command|next-step
kit/bin/slices/session-ids.sh|next-step
kit/bin/stages/autoloop-on|next-step
kit/bin/stages/held|session-sweep
kit/bin/stages/live-note|next-step thread-leave
kit/bin/stages/scratch-clean|command-guard leftovers temp-rm
kit/bin/stages/thread-handoff|next-step
kit/bin/stages/tracker-lib.sh|leftovers next-step update-check
kit/models.json|round-limit update-check
kit/project-checks/code/lib/wired.sh|update-check
kit/project-checks/tracker-mcp.sh|update-check
kit/tiers.json|round-limit update-check
kit/hooks/merge-word/test.sh|merge-word
kit/hooks/push-guard/test.sh|push-guard
kit/hooks/push-guard/meta.yaml|push-guard
kit/project-checks/README.md|
kit/README.md|"

repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/bin" "$repo/kit/templates/project" "$repo/tests"
cp -R "$src/kit/hooks" "$src/kit/project-checks" "$repo/kit/"; cp -R "$src/kit/templates/project/structure" "$repo/kit/templates/project/"
cp -R "$src/tests/structure" "$src/tests/code-checks" "$src/tests/lang-checks" "$src/tests/scaffold-checks" "$src/tests/scaffold-stops" "$repo/tests/"
mkdir "$repo/tests/lib"; echo x >"$repo/tests/lib/cases.sh"
cp "$src/$TABLE" "$src/$SELECTOR" "$repo/bin/"
# the shared files by name only: what is in them does not matter here
while IFS='|' read -r path _; do
  [ -f "$src/$path" ] || { echo "  $path is not in the repository"; fails=$((fails+1)); }
  [ -f "$repo/$path" ] || { mkdir -p "$(dirname "$repo/$path")"; echo x >"$repo/$path"; }
done <<<"$expected"
g add -A; g commit -qm base
hooks() { ( cd "$repo" && "$SELECTOR" --list-paths --hooks-only "${1:-HEAD}" 2>&1 ) | sed 's|^kit/hooks/\(.*\)/test\.sh$|\1|' | tr '\n' ' ' | sed 's/ $//'; }
others() { ( cd "$repo" && "$SELECTOR" --list-paths --non-hooks HEAD 2>&1 ); }
undo() { g reset -q --hard; g clean -qfd; }
drop() { grep -vF -- "$1" "$repo/$TABLE" >"$tmp/table"; cp "$tmp/table" "$repo/$TABLE"; }   # drop TEXT: the rows with it go

check "no change" "" "$(hooks)"
while IFS='|' read -r path want; do
  echo '# m' >>"$repo/$path"; check "$path changed" "$want" "$(hooks)"; g checkout -q -- "$path"
done <<<"$expected"
# every input of the table is in the list above; a folder counts through the files in it
while IFS=$'\t' read -r name kind path; do
  case "$name$kind$path" in "#"* | *-) continue ;; esac
  grep -qF -- "$path" <<<"$expected" || { echo "  $path is in $TABLE but not in this suite's list"; fails=$((fails+1)); }
done <"$src/$TABLE"

# a file that goes or moves: the hooks that read it before, too
g rm -q kit/bin/open-repos.pl; drop kit/bin/open-repos.pl
check "a deleted input, its row gone with it" "command-guard leftovers push-guard" "$(hooks)"; undo
g mv kit/bin/models/tier kit/bin/models/level; perl -pi -e 's{bin/models/tier$}{bin/models/level}' "$repo/$TABLE"
check "a moved input" "round-limit" "$(hooks)"; undo
g rm -q kit/bin/open-repos.pl
contains "a deleted input that still has its row" "not there: kit/bin/open-repos.pl" "$(hooks)"; undo

# a change to the table alone: the hooks whose inputs changed, those that read another hook whole included
printf 'watch\truntime\tkit/bin/lib.sh\n' >>"$repo/$TABLE"; perl -ni -e 'print unless /^watch\tnone/' "$repo/$TABLE"
check "a new input for one hook" "watch" "$(hooks)"; undo
drop kit/bin/open-repos.pl; check "an input that push-guard lost" "command-guard leftovers push-guard" "$(hooks)"; undo
echo '# a comment' >>"$repo/$TABLE"; check "a comment in the table" "" "$(hooks)"; undo

# a base from before the table knows no former readers: every hook runs
all="$(cd "$repo/kit/hooks" && for d in */; do printf '%s ' "${d%/}"; done | sed 's/ $//')"
g rm -q --cached "$TABLE"; g commit -qm "before the table"; g add "$TABLE"; g commit -qm "the table"
check "a base without the table" "$all" "$(hooks HEAD~1)"
check "the table is in the base" "" "$(hooks HEAD)"

# the helpers that a folder of suites shares, and the program that only the helper names
structure="$(cd "$repo" && printf '%s\n' tests/structure/*.test.sh)"
importers="$(cd "$repo" && grep -lE '^source .*lib/code-checks\.sh"' tests/code-checks/*.test.sh tests/lang-checks/*.test.sh)"
contains "the structure suites are there" "tests/structure/baseline.test.sh" "$structure"
contains "code-checks has readers in both folders" "tests/lang-checks/" "$importers"
echo '// m' >>"$repo/kit/templates/project/structure/check-structure.mjs"; check "the structure check changed" "$structure" "$(others | grep '^tests/structure/')"; undo
echo '# m' >>"$repo/tests/structure/lib/project.sh"; check "the structure suites' helper changed" "$structure" "$(others)"; undo
echo '# m' >>"$repo/tests/code-checks/lib/code-checks.sh"; check "the code-check suites' helper changed" "$importers" "$(others)"; undo
# standins.sh sources it at the end of a line: `declare -F case_slot ... || source "$src/tests/lib/cases.sh"`
stops="$(cd "$repo" && grep -lE '^source .*/standins\.sh"' tests/scaffold-checks/*.test.sh tests/scaffold-stops/*.test.sh)"
contains "the stop suites are there" "tests/scaffold-stops/stop.test.sh" "$stops"
echo '# m' >>"$repo/tests/lib/cases.sh"; check "a helper that a helper sources behind a condition" "$stops" "$(others)"; undo

[ "$fails" = 0 ] && echo "hook-inputs: all tests pass"
exit "$fails"
