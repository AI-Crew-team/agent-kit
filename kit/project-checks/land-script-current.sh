#!/usr/bin/env bash
# changelog: By hand: a project whose land script still calls `kit-bin/final-cut-verdict`
# A project's land script that still calls kit-bin/final-cut-verdict calls a tool that no longer exists, so it cannot land
# an item that /playtest wrote. The land script is the file named by the first word of
# the adapter's `land` key, else scripts/land.sh, else private/scripts/land.sh. A project with no adapter or no land script
# does not apply. Two old forms are flagged: a script that calls kit-bin/final-cut-verdict, and a script that calls
# kit-bin/gates/playtest-verdict (so it is the kit's template or a copy of it) but never calls catch-up, the template from before
# the landing went through catch-up, a script that calls playtest-verdict, catch-up, landing-message or code-host by the flat
# kit-bin path from before kit/bin was sorted into group folders, and a script that calls `catch-up --land noff`, the merge-commit landing that catch-up
# now refuses (a landing is one squash commit: `--land squash --message-file`). A script that calls neither tool is the
# project's own and is left alone.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly ADAPTER=agent-kit.json
readonly PRIVATE_ADAPTER=private/agent-kit.json
readonly LAND_SCRIPTS=(scripts/land.sh private/scripts/land.sh)
readonly OLD_VERDICT_TOOL=final-cut-verdict
readonly VERDICT_TOOL=playtest-verdict
readonly CATCH_UP_TOOL=catch-up
# The tools the template calls, each at its group-folder path since kit/bin was sorted. The flat kit-bin/<tool> path is gone.
readonly GROUPED_TOOLS=(gates/playtest-verdict landing/catch-up landing/landing-message host/code-host)
readonly GONE_LAND_MODE_RE='(^|[^[:alnum:]_])noff([^[:alnum:]_]|$)'
# The two ways out. A project's own land script holds its own landing logic, so copying the template over it would erase that.
template_hint() {   # template_hint SCRIPT OWN_FIX
  echo "If $1 is a copy of the kit template, copy the current kit/templates/project/land.sh over it and set ITEM_BRANCH_PATTERN again if you changed it."
  echo "If $1 is the project's own script, keep it and change only this: $2"
}
if [ -f "$1/$ADAPTER" ]; then f="$1/$ADAPTER"
elif [ -f "$1/$PRIVATE_ADAPTER" ]; then f="$1/$PRIVATE_ADAPTER"
else exit "$EXIT_NOT_APPLICABLE"
fi
command -v jq >/dev/null 2>&1 || exit "$EXIT_CANNOT_CHECK"
land="$(jq -r '.land // empty | strings' "$f" 2>/dev/null)" || exit "$EXIT_CANNOT_CHECK"
first="${land%%[[:space:]]*}"
script=""
for c in "$first" "${LAND_SCRIPTS[@]}"; do
  [ -n "$c" ] && [ -f "$1/$c" ] && { script="$c"; break; }
done
[ -n "$script" ] || exit "$EXIT_NOT_APPLICABLE"
if ! grep -q "$OLD_VERDICT_TOOL" "$1/$script"; then
  if grep -q "$VERDICT_TOOL" "$1/$script" && ! grep -q "$CATCH_UP_TOOL" "$1/$script"; then
    echo "$script calls kit-bin/gates/playtest-verdict but not kit-bin/landing/catch-up, so it is the land script from before catch-up: it refuses a main folder with uncommitted files and never merges the dev branch in."
    template_hint "$script" "make it call kit-bin/landing/catch-up with --land squash --item N --message-file FILE, as the template does."
    exit 1
  fi
  if grep -q "$CATCH_UP_TOOL" "$1/$script" && grep -Eq "$GONE_LAND_MODE_RE" "$1/$script"; then
    echo "$script lands with kit-bin/landing/catch-up --land noff, a merge commit. catch-up now refuses that mode: a landing is one squash commit, --land squash --message-file FILE, with the message composed by kit-bin/landing/landing-message."
    template_hint "$script" "change catch-up --land noff to catch-up --land squash --message-file FILE, with the message composed by kit-bin/landing/landing-message."
    exit 1
  fi
  flat=()
  for g in "${GROUPED_TOOLS[@]}"; do
    t="${g##*/}"
    # a flat use is the literal kit-bin/<tool> path, or the bare name assigned to a variable that is joined to kit-bin
    if grep -Eq "kit-bin/$t([^[:alnum:]_-]|$)|=[\"']?$t[\"']?([[:space:]]|$)" "$1/$script"; then flat+=("kit-bin/$t -> kit-bin/$g"); fi
  done
  if [ "${#flat[@]}" -gt 0 ]; then
    echo "$script calls a kit tool by its flat path from before kit/bin was sorted into group folders, so landing stops: ${flat[*]}."
    template_hint "$script" "move every flat kit-bin/<tool> path to its group folder: kit-bin/gates/playtest-verdict, kit-bin/landing/catch-up, kit-bin/landing/landing-message, kit-bin/host/code-host."
    exit 1
  fi
  exit 0
fi
echo "$script calls kit-bin/final-cut-verdict, the old name of kit-bin/gates/playtest-verdict. That name is gone, so landing stops."
template_hint "$script" "change the one line that calls kit-bin/final-cut-verdict to kit-bin/gates/playtest-verdict, and make the script read playtest.md, which /playtest writes."
exit 1
