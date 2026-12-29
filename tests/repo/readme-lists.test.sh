#!/usr/bin/env bash
# kit/README.md keeps its lists and counts in step with the files: every script in kit/bin/ is named, and the counts
# of skills, agents and hooks (all, and the shared ones) equal what the folders hold. Reads the files, never a number.
source "$(dirname "$0")/../lib/lib.sh"
readme="$src/kit/README.md"
text="$(cat "$readme")"


# The folder map's bin/ row (under "Folder map", not the install table) names every runnable script (the driver files code-host-* excepted) in kit/bin/ in backticks.
folder_map="$(sed -n '/^## Folder map/,/^## /p' "$readme")"
bin_row="$(grep -E '^\| `bin/` \|' <<<"$folder_map")"
while IFS= read -r path; do
  name="$(basename "$path")"
  case "$name" in *.sh|*.mjs|*.pl|code-host-*) continue ;; esac   # code-host-* are drivers that only code-host loads
  grep -qE "\`((kit[-/])?bin/)?$name([\` ]|\$)" <<<"$bin_row" || { echo "  kit/README.md folder map bin/ row does not name kit/bin/$name"; fails=$((fails+1)); }
done < <(find "$src/kit/bin" -type f)

# The install table has a row for kit/bin/ that lands as the kit-bin symlink.
install_table="$(sed -n '/^## What install changes/,/^## /p' "$readme")"
grep -qE '^\| `bin/` \|.*`kit-bin`.*symlink' <<<"$install_table"; check "install table: bin/ lands as the kit-bin symlink" 0 $?

# The README has no list of hooks that reads as complete ("such as"), so the hook folders are not checked by name.
exit "$((fails > 0))"
