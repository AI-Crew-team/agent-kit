#!/usr/bin/env bash
# changelog: By hand: a project with `clients/apple/` runs `git mv clients/apple clients/macos`
# A project's clients/ folders are named after exactly the platform each app runs on, its copy of check-layout.sh holds no closed
# list of names, and agent-kit.json names no client folder that is gone. The kit's own check-layout.sh judges the names, so the rule
# and the fix are written once. Other layout problems are left to the project's check. A project without `parts`, or with neither the
# script nor clients/, does not apply.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly ADAPTER=agent-kit.json
readonly CLIENTS_DIR=clients
readonly LAYOUT_SCRIPT=scripts/check-layout.sh
readonly CLOSED_LIST_RE='^(readonly )?CLIENT_ALLOWED='
readonly CLIENT_LINE_RE="^check-layout: ($CLIENTS_DIR/.*)\$"
readonly PATH_RE="(?<![A-Za-z0-9._/-])$CLIENTS_DIR/[A-Za-z0-9_-]+"   # a client folder at the repo root, inside any value
here="$(cd -P "$(dirname "$0")" && pwd)"
readonly TEMPLATE="$here/../templates/project/check-layout.sh"
[ -f "$1/$ADAPTER" ] || exit "$EXIT_NOT_APPLICABLE"
command -v jq >/dev/null 2>&1 && [ -f "$TEMPLATE" ] || exit "$EXIT_CANNOT_CHECK"
jq -e '.parts | type == "object"' "$1/$ADAPTER" >/dev/null 2>&1 || exit "$EXIT_NOT_APPLICABLE"
[ -f "$1/$LAYOUT_SCRIPT" ] || [ -d "$1/$CLIENTS_DIR" ] || exit "$EXIT_NOT_APPLICABLE"

fixes=()
while IFS= read -r line; do
  if [[ "$line" =~ $CLIENT_LINE_RE ]]; then fixes+=("${BASH_REMATCH[1]}"); fi
done < <(bash "$TEMPLATE" "$1" 2>/dev/null)
if grep -Eq "$CLOSED_LIST_RE" "$1/$LAYOUT_SCRIPT" 2>/dev/null; then
  fixes+=("$LAYOUT_SCRIPT accepts only a closed list of client names. Copy the kit's templates/project/check-layout.sh over it. If the project changed its copy, keep those changes.")
fi
# A rename that leaves an old path behind passes every other check: the globs match nothing, so the part's tests go unguarded.
while IFS= read -r path; do
  [ -z "$path" ] || [ -e "$1/$path" ] || fixes+=("$ADAPTER still names $path, which does not exist. Change every $path in it to the folder's new name, in test_paths and runtime_paths too, and in the CI files, the native project and the other files that name it.")
done < <(jq -r --arg re "$PATH_RE" '[.. | strings | scan($re)] | unique[]' "$1/$ADAPTER" 2>/dev/null)
[ "${#fixes[@]}" -gt 0 ] || exit 0
echo "This project has not finished naming each folder under $CLIENTS_DIR/ after exactly the platform its app runs on"
printf '%s\n' "${fixes[@]}"
exit 1
