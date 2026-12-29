#!/usr/bin/env bash
# For tests of a run that dies halfway: `ln` and `rm` that fail for paths inside one folder and work for all others.
# A folder without write permission no longer does it: install checks its folders before it writes anything.
#   dead_run_tools DIR          makes the two commands in DIR
#   dying DIR FOLDER COMMAND…   runs COMMAND with them; an ln or rm whose last argument is in FOLDER fails
dead_run_tools() {
  local dir="$1" tool real
  mkdir -p "$dir"
  for tool in ln rm; do
    real="$(type -P "$tool")"
    # shellcheck disable=SC2016  # the made script expands these
    printf '#!/usr/bin/env bash\nfor last in "$@"; do :; done\ncase "${last:-}" in "$DIE_IN"/*) echo "%s: $last: refused by the test" >&2; exit 1 ;; esac\nexec %q "$@"\n' "$tool" "$real" >"$dir/$tool"
    chmod +x "$dir/$tool"
  done
}
dying() {
  local dir="$1"; shift; local folder="$1"; shift
  DIE_IN="$folder" PATH="$dir:$PATH" "$@"
}
