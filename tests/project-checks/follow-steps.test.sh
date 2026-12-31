#!/usr/bin/env bash
# The fix lines of the three project checks, followed word for word on a project with files of its own in scripts/ and in
# scripts/lint/, in either order, end with a passing check and passing project checks: in a fresh project, and in one with old
# findings of each kind (a folder past the limit, a value written in place, logic in a v-if). The folders to copy and the
# commands are read from the lines the checks print, and the wrap of a command that is there is taken as printed, as the text
# of a JSON string. Every place that shows the wrap shows the same one. With AGENT_KIT_TEST_NODE_MODULES the real oxlint and Vue compiler are
# used, run by their paths; without it the fakes, which see no value and no v-if in a .ts or .vue file.
# reads: kit/project-checks kit/templates/project
# shellcheck source=../scaffold-checks/lib/adapt.sh
source "$(dirname "$0")/../scaffold-checks/lib/adapt.sh"
readonly -a CHECKS=(folder-structure code-literals vue-template)
readonly VUE_PACKAGE='{"name":"proj","private":true,"dependencies":{"vue":"^3.5.0"}}'
readonly UPDATE_FLAG=' --update-baseline' HOOK=scripts/ci.sh
readonly PILE_FOLDER=src/shared/util LIMIT=12
readonly OWN_SCRIPTS=4
# the group of the copy step's pattern that holds the folder to copy to
readonly TO_GROUP=2
# the wrap as every place shows it: \n is two characters, as they stand in a JSON string
readonly PLACEHOLDER='<the command that is there>'
readonly WRAP=' && (\n<the command that is there>\n)'
# a printed form: from the call to the bracket that closes the wrap
readonly FORM_PATTERN='(bash|node) .*<the command that is there>[^)]*\)'

real="${AGENT_KIT_TEST_NODE_MODULES:-}"
if [ -n "$real" ] && [ -x "$real/.bin/oxlint" ] && [ -d "$real/vue" ]; then export PATH="$real/.bin:$PATH" NODE_PATH="$real"
else real=""; incomplete "no real oxlint and Vue compiler, so no old finding in a .ts or .vue file is checked; set AGENT_KIT_TEST_NODE_MODULES"; fi
# pile COUNT: that many files in one folder
pile() { local i; for ((i = 1; i <= $1; i++)); do put "$PILE_FOLDER/part$i.ts" 'export {};'; done; }

# project CASE CHECK: an existing Vue project on a branch of its own, with own files in scripts/ and scripts/lint/
project() {
  local i
  repo "$1"; put package.json "$VUE_PACKAGE"; put src/App.vue '<template>' '  <h1></h1>' '</template>'
  put agent-kit.json "$(jq -cn --arg c "$2" '{check: $c, layout: {profile: "vue"}}')"
  for ((i = 1; i <= OWN_SCRIPTS; i++)); do put "scripts/own$i.sh" 'echo own'; done
  put scripts/lint/ours.sh 'echo ours'; put "$HOOK" 'set -e'
  commit; git -C "$P" checkout -q -b wire
}
# fresh CASE: nothing of its own but the app and the hook
fresh_project() {
  repo "$1"; put package.json "$VUE_PACKAGE"; put src/App.vue '<template>' '  <h1></h1>' '</template>'
  put agent-kit.json '{"check":"make check","layout":{"profile":"vue"}}'; put "$HOOK" 'set -e'
  commit; git -C "$P" checkout -q -b wire
}
# old_project CASE: one old finding of each kind, committed before the checks arrive
old_project() {
  project "$1" 'make check'
  git -C "$P" checkout -q main
  pile "$((LIMIT + 1))"; put scripts/own1.sh "echo $MAGIC"
  put src/wait.ts "setTimeout(() => {}, $MAGIC);"
  put src/App.vue '<script setup lang="ts">' 'defineProps<{ count: number; open: boolean }>();' '</script>' \
    '<template>' "  <h1 v-if=\"open && count > $MAGIC\"></h1>" '</template>'
  git -C "$P" add -A; git -C "$P" commit -q -m old
  git -C "$P" branch -q -f develop; git -C "$P" branch -q -D wire; git -C "$P" checkout -q -b wire
}
# old_cases_kept LABEL: the baselines hold the old findings
old_cases_kept() {
  matches "$1: the pile is in the structure baseline" "^folder-size $PILE_FOLDER $((LIMIT + 1))\$" "$(cases "$P/$STRUCTURE_BASELINE")"
  matches "$1: the value is in the literals baseline" "$MAGIC" "$(cat "$P/$LITERALS_BASELINE" 2>&1)"
  [ -z "$real" ] || matches "$1: the v-if is in the template baseline" 'App\.vue' "$(cat "$P/$VUE_BASELINE" 2>&1)"
}
# set_check TEXT: the adapter's check command
set_check() { jq --arg c "$1" '.check = $c' "$P/agent-kit.json" >"$tmp/adapter" && cp "$tmp/adapter" "$P/agent-kit.json"; }
# follow NAME: does what the fix lines of the check say
follow() {
  local said line update="" from="" to="" call form="" escaped decoded
  said="$("$RUNNER" "$P" --only "$1" 2>&1)"
  while IFS= read -r line; do
    if [[ "$line" =~ templates/project/([a-z]+)/\ to\ ([^ ]+/) ]]; then from="${BASH_REMATCH[1]}" to="${BASH_REMATCH[TO_GROUP]}"; fi
    case "$line" in *"$UPDATE_FLAG"*) update="${line##*: }" ;; esac
    if [[ "$line" =~ $FORM_PATTERN ]]; then form="${BASH_REMATCH[0]}"; fi
  done <<<"$said"
  [ -n "$from" ] && [ -n "$update" ] || { fail "$1: no folder to copy or no baseline command in: $said"; return; }
  mkdir -p "$P/$to"; cp -R "$TPL/$from/." "$P/$to"
  (cd "$P" && bash -c "$update") >"$tmp/step.log" 2>&1 || fail "$1: '$update' failed: $(head -c "$SHOWN_BYTES" "$tmp/step.log")"
  call="${update%"$UPDATE_FLAG"}"
  if [[ "$said" == *"$PLACEHOLDER"* ]]; then
    [[ "$form" == *"$PLACEHOLDER"* ]] || { fail "$1: the printed form lacks the placeholder: '$form'"; return; }
    # only the placeholder is replaced, by the command that is there as a JSON string holds it
    escaped="$(jq -cn --arg c "$(key .check)" '$c')"; escaped="${escaped#\"}"; escaped="${escaped%\"}"
    decoded="$(printf '"%s"' "${form%%"$PLACEHOLDER"*}$escaped${form#*"$PLACEHOLDER"}" | jq -r . 2>&1)" ||
      fail "$1: the printed form is not the text of a JSON string: '$form'"
    set_check "$decoded"
  else
    printf '%s\n' "$call" >>"$P/$HOOK"
  fi
  git -C "$P" add -A; git -C "$P" commit -q -m "$1" || fail "$1: nothing to commit"
}
# green LABEL: the check, the hook's calls and the three project checks pass
green() {
  local name
  check_passes "$1"
  out="$(cd "$P" && bash "$HOOK" 2>&1)"; rc=$?; exits "$1: the calls added to the hook pass" "$EXIT_DONE"
  for name in "${CHECKS[@]}"; do
    out="$("$RUNNER" "$P" --only "$name" --all 2>&1)"; rc=$?
    matches "$1: $name passes" "^ok +$name\$" "$out"
  done
}

for order in first last; do
  for kind in own fresh old; do
    case "$kind" in own) project "$kind-$order" 'make check' ;; fresh) fresh_project "$kind-$order" ;; old) old_project "$kind-$order" ;; esac
    if [ "$order" = first ]; then for name in "${CHECKS[@]}"; do follow "$name"; done
    else follow code-literals; follow vue-template; follow folder-structure; fi
    green "$kind project, structure $order"
    [ "$kind" != old ] || old_cases_kept "old project, structure $order"
  done
done

# a command that ends in a comment: the printed wrap still closes, and keeps both failures
project comment 'make check # the build'
for name in "${CHECKS[@]}"; do follow "$name"; done
green "an own check that ends in a comment"
pile "$((LIMIT + 1))"; git -C "$P" add -A
run_check
[ "$rc" != "$EXIT_DONE" ] || fail "an own check that ends in a comment: a folder past the limit passes"
matches "an own check that ends in a comment: it fails for the folder" "folder-size $PILE_FOLDER" "$out"

# an old command of several: the step as printed keeps the structure check's failure
project several 'make check; make check'
for name in "${CHECKS[@]}"; do follow "$name"; done
green "an own check of two commands"
# the structure check reads git's index, so the new files are staged
pile "$((LIMIT + 1))"; git -C "$P" add -A
run_check
[ "$rc" != "$EXIT_DONE" ] || fail "an own check of two commands: a folder past the limit passes"
matches "an own check of two commands: it fails for the folder" "folder-size $PILE_FOLDER" "$out"

# --- every place that shows the wrap shows the same one -----------------------------------------------------------------------
# the request that adopts the checks changes agent-kit.json, so a person merges it: it never lands by itself
readonly PERSON_MERGES='[Pp]erson[a-z ]* merges|[Mm]erged by a person'
readonly BY_ITSELF='(lands|merges) by itself'
# by_hand LABEL TEXT: TEXT, a note about adopting in an existing project, says so
by_hand() {
  matches "$1: a person merges the adopting request" "$PERSON_MERGES" "$2"
  no_ "$1: it promises no landing by itself" grep -qE -- "$BY_ITSELF" <<<"$2"
}
# agrees LABEL TEXT: TEXT shows the wrap, and no line of it shows another
agrees() {
  local line
  [[ "$2" == *"$PLACEHOLDER"* ]] || { fail "$1: it does not show the wrap"; return; }
  while IFS= read -r line; do
    [[ "$line" != *"$PLACEHOLDER"* || "$line" == *"$WRAP"* ]] || fail "$1: another form: $(head -c "$SHOWN_BYTES" <<<"$line")"
  done <<<"$2"
}
# every_note FUNCTION: FUNCTION LABEL TEXT for each place that speaks of adopting in an existing project
every_note() {
  local name
  for name in "${CHECKS[@]}"; do "$1" "$name's lines" "$("$RUNNER" "$P" --only "$name" 2>&1)"; done
  "$1" structure.md "$(<"$src/kit/docs/structure.md")"
  "$1" "the lint README" "$(<"$TPL/lint/README.md")"
  for name in "${CHECKS[@]}"; do
    "$1" "the changelog's By hand line for $name" "$(grep -E "^- By hand:.*project-checks/(code/)?$name\.sh" "$src/CHANGELOG.md" | head -n 1)"
  done
}
project shown 'make check'
every_note agrees
every_note by_hand
end_suite "$fails"
