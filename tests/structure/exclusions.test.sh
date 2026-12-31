#!/usr/bin/env bash
# What is source and what is left out: extensions and shebangs, git's modes, dependency folders and `layout.exclude`.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly MODE_EXEC=755
readonly LINK_COUNT=3
readonly SUBMODULE_MODE=160000 FILE_MODE=100644
readonly STAGES=(1 2 3)
# excluding KIND
excluding() { settings "{\"layout\":{\"profile\":\"scripts\",\"exclude\":[{\"path\":\"gen\",\"kind\":\"$1\",\"reason\":\"built elsewhere\"}]}}"; }

new_repo excluded; excluding generated; files gen "$OVER" .js; checked
clean "an excluded folder is not judged"

for kind in generated fixture vendored; do
  new_repo "program-$kind"; excluding "$kind"
  put gen/data.js
  put gen/deploy '#!/usr/bin/env bash' 'echo'
  put gen/start.js
  chmod "$MODE_EXEC" "$R/gen/start.js"
  checked
  if [ "$kind" = vendored ]; then clean "vendored may hold programs"; continue; fi
  exits "$kind exclusion over a program: exit" "$EXIT_FINDINGS"
  rule_says "$kind exclusion hides a program" exclusion-hides-program gen
done

# dependency folders
new_repo deps; flat go-server
files node_modules/pkg "$OVER" .js
files web/.venv/lib "$OVER" .py
files vendor/dep "$OVER" .go
put vendor/modules.txt
checked
clean "node_modules, .venv and a Go vendor folder with modules.txt are left out"
git -C "$R" rm -qf vendor/modules.txt
run
counts "a vendor folder without modules.txt counts" folder-size vendor/dep "$OVER"

# what is source
new_repo source; flat scripts
for suffix in .json .yaml .toml .md .png .txt; do files data "$OVER" "$suffix"; done
files data "$LIMIT" .sh
put data/LICENSE
checked
clean "data, text and images are not source"
put data/hook '#!/usr/bin/env node' 'run()'
checked
counts "a shebang makes a file source" folder-size data "$OVER"
new_repo upper; flat scripts; files tools "$LIMIT" .SH; put tools/Extra.Js; checked
counts "extensions count in any case" folder-size tools "$OVER"

new_repo unclassified; flat scripts
files tools "$LIMIT" .sh
put tools/runner 'data'
chmod "$MODE_EXEC" "$R/tools/runner"
checked
clean "an executable without extension or shebang is no finding and is not counted"
run --list
exits "unclassified: --list" "$EXIT_CLEAN"
contains "the warning" unclassified "$all"
contains "the warning names the file" tools/runner "$all"

# symlinks and submodules are skipped; a file in conflict counts once
new_repo modes; flat scripts
files tools "$LIMIT" .sh
for ((i = 1; i <= LINK_COUNT; i++)); do ln -s "f$i.sh" "$R/tools/link$i.sh"; done
commit seed
git -C "$R" update-index --add --cacheinfo "$SUBMODULE_MODE,$(git -C "$R" rev-parse HEAD),tools/sub.sh"
run
clean "symlinks and submodules are not counted"
blob="$(git -C "$R" rev-parse HEAD:tools/f1.sh)"
{
  printf '0 %040d\ttools/f1.sh\n' 0
  for number in "${STAGES[@]}"; do printf '%s %s %s\ttools/f1.sh\n' "$FILE_MODE" "$blob" "$number"; done
} | git -C "$R" update-index --index-info
run
clean "the stages of a conflict count once"
exit "$fails"
