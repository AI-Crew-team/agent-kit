#!/usr/bin/env bash
# changelog: By hand: update the project's code_host.merge adapter
# Accept only unmodified kit adapters. Reading the script is safe even when running it would merge.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly SCRIPT_CAPTURE=3
readonly COMMAND_RE='^(bash +)?(\./)?([a-zA-Z0-9_][a-zA-Z0-9_/.-]*\.sh) +merge$'
kit="$(cd -P "$(dirname "$0")/.." && pwd)" || exit "$EXIT_CANNOT_CHECK"
# shellcheck source=/dev/null
source "$kit/bin/lib.sh"
cd -- "${1:-}" || exit "$EXIT_CANNOT_CHECK"
adapter="$(project_config)"
if [ -z "$adapter" ]; then
  if [ -f agent-kit.json ]; then adapter=agent-kit.json
  elif [ -f private/agent-kit.json ]; then adapter=private/agent-kit.json
  else exit "$EXIT_NOT_APPLICABLE"
  fi
fi
merge="$(jq -r '.code_host.merge | if . == null or . == "" then "" elif type == "string" and (test("[[:cntrl:]]") | not) then . else "invalid" end' "$adapter")" || exit "$EXIT_CANNOT_CHECK"
[ -n "$merge" ] || exit "$EXIT_NOT_APPLICABLE"

if [[ "$merge" =~ $COMMAND_RE ]]; then
  script="${BASH_REMATCH[SCRIPT_CAPTURE]}"
  interpreter="${BASH_REMATCH[1]}"
  if [[ "$script" == */* && "$script" != /* && "/$script/" != */../* && -f "$script" ]] &&
      { [ -n "$interpreter" ] || [ -x "$script" ]; }; then
    script_dir="$(cd -P -- "$(dirname -- "$script")" && pwd)" || exit "$EXIT_CANNOT_CHECK"
    project_dir="$(pwd -P)" || exit "$EXIT_CANNOT_CHECK"
    for host in git github gitlab; do
      [[ "$script_dir/" == "$project_dir/"* && ! -L "$script" ]] || break
      if cmp -s -- "$script" "$kit/templates/project/code-hosts/$host.sh"; then
        exit 0
      fi
    done
  fi
fi
echo "The configured code_host.merge does not point to a current pinned release adapter."
echo "Copy the current host script from templates/project/code-hosts/ into scripts/code-host.sh and set code_host.merge to 'bash scripts/code-host.sh merge'."
echo "For a copy that nobody edited, kit-bin/projects/refresh-merge-script DIR (the project's main folder) opens a request that does it."
exit 1
