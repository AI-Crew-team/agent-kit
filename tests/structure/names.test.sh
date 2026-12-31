#!/usr/bin/env bash
# family-name: catch-all and numbered folder names are findings; versions and folders something else fixes are not.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly BAD=(a/misc b/other c/others d/util e/utils f/utilities g/helper h/helpers i/common j/stuff k/Utils l/COMMON)
readonly NUMBERED=(m/part2 n/part-2 o/group_1 p/batch3 q/chunk1 r/split2 s/section1 t/set1 u/2024 w/tasks1 w/tasks2)
readonly GOOD=(api/v1 api/v2 auth/oauth2 app/settings app/commons app/partners app/utility-bills one/report1 two/report2)
readonly TREES=2

new_repo names; flat scripts
for d in "${BAD[@]}" "${NUMBERED[@]}" "${GOOD[@]}"; do put "$d/run.sh"; done
checked
exits "names: exit" "$EXIT_FINDINGS"
for d in "${BAD[@]}"; do finds "catch-all name $d" family-name "$d"; done
for d in "${NUMBERED[@]}"; do finds "numbered partition $d" family-name "$d"; done
for d in "${GOOD[@]}"; do no_finding "good name $d" "$d"; done
total "names: one finding per bad folder" "$(( ${#BAD[@]} + ${#NUMBERED[@]} ))"

# once, at the top-most such folder with source below it
new_repo topmost; flat scripts
put lib/utils/deep/run.sh
put lib/helpers/common/run.sh
put notes/misc/readme.md
checked
finds "reported at the named folder, not below" family-name lib/utils
finds "nested bad names: the upper one" family-name lib/helpers
total "one finding per tree; a folder without source is not judged" "$TREES"

# folders not judged: testdata, fixtures, inside migrations, route trees
new_repo exempt; flat go-server
put internal/platform/testdata/run.sh
put internal/platform/fixtures/run.sh
put internal/platform/testdata/misc/a.go
put internal/platform/fixtures/set1/a.go
put internal/platform/migrations/2024/001_init.sql
checked
clean "testdata, fixtures and migrations are not judged"
new_repo route-tree; flat astro-worker
put src/pages/common/index.astro
put src/pages/2024/index.astro
checked
clean "route trees are not judged"
exit "$fails"
