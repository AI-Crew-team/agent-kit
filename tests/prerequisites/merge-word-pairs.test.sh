#!/usr/bin/env bash
# merge-word and a feature over several repositories: /auto-ship 12 typed in one repository lets `code-host merge` through for
# item 12 there and for exactly the pairs `ship/prerequisites 12 --pairs` prints in the others. Runs the real hook on fake local
# repositories; a copy of the kit, so that the suite can watch the tool and replace it. All names and ids are made up.
# Exit code = number of failures.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../prerequisites/two-repos-lib.sh
source "$src/tests/prerequisites/two-repos-lib.sh"
command -v sqlite3 >/dev/null 2>&1 || incomplete "sqlite3 is not installed: the T3 Code record was not tried"
readonly FEATURE=12 FIRST=13 SECOND=ABC-7 OTHER=14 FOREIGN=6
# Request numbers. In app: FEATURE's, FOREIGN's, and one whose record there names FIRST.
readonly APP_FEATURE=27 APP_FOREIGN=31 APP_OTHER=34 APP_ONLY=48
# In api: FIRST, FEATURE, OTHER, branch name alone, record alone, two ids, a branch with no id and no record.
readonly API_FIRST=41 API_FEATURE=42 API_OTHER=43 API_BY_BRANCH=45 API_BY_RECORD=46 API_TWO=47 API_UNKNOWN=99
readonly WEB_SECOND=51 WEB_FIRST=53 WEB_FEATURE=54 ELSE_FIRST=61
readonly WHY="adds the endpoint" UNTOUCHED=pwned
readonly EXIT_FAILS=1
readonly TYPED=2029-01-01T00:00:00.000Z
readonly T3_SESSION=sess-t3 T3_THREAD=thread-t3
readonly nl=$'\n'
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export AGENT_KIT_MERGE_WORD_LOG="$tmp/state/merge-word.jsonl" T3CODE_HOME="$tmp/t3"
unset AGENT_KIT_MERGE_WORD

# --- the kit copy: the tool is wrapped, so a call of it is on record and a case can put a stand-in in its place ------------------
mkdir -p "$tmp/kit"; cp -R "$src/kit/hooks" "$src/kit/bin" "$tmp/kit/"
readonly hook="$tmp/kit/hooks/merge-word/run.sh"
readonly tool="$tmp/kit/bin/ship/prerequisites"
readonly tool_log="$tmp/tool-calls" tool_stand_in="$tmp/tool-stand-in" net_log="$tmp/net-calls"
mv "$tool" "$tool.real"
cat >"$tool" <<WRAP_EOF
#!/usr/bin/env bash
printf '%s|%s\n' "\$(pwd -P)" "\$*" >>"$tool_log"
[ ! -f "$tool_stand_in" ] || exec bash "$tool_stand_in" "\$@"
exec "$tool.real" "\$@"
WRAP_EOF
chmod +x "$tool"

# --- the repositories: app (home), api and web listed in its adapter, and one that is not -----------------------------------------
two_env "$tmp/world"
app="$tmp/world/app" api="$tmp/world/api" web="$tmp/world/web" other="$tmp/world/other"
two_repo "$app" app "$TWO_APP_DEV" "$TWO_APP_PROD" "{\"api\": \"$(identity api)\", \"web\": \"$(identity web)\"}"
two_repo "$api" api "$TWO_API_DEV" "$TWO_API_PROD" "{\"app\": \"$(identity app)\"}"
two_repo "$web" web "$TWO_API_DEV" "$TWO_API_PROD" "{\"app\": \"$(identity app)\"}"
two_repo "$other" other "$TWO_API_DEV" "$TWO_API_PROD" "{}"
item_in "$app" "$FEATURE"
item_in "$api" "$FIRST" "Needed by: $FEATURE in app ($WHY)"
item_in "$web" "$SECOND" "Needed by: $FEATURE in app ($WHY)"
planned() { prerequisite_plan "$app" "$FEATURE" "- $FIRST in api ($WHY)" "- $SECOND in web ($WHY)"; }
planned
# The fixture itself: the tool lists both pairs, so a refusal below is the hook's and no broken plan.
listed="$(cd "$app" && "$tool.real" "$FEATURE" </dev/null 2>&1 | cut -f1 | tr '\n' ' ')"
[ "$listed" = "$FIRST $SECOND " ] || { echo "  the fixture does not satisfy the tool: $listed"; fails=$((fails+1)); }
readonly PLAN="$app/private/features/$FEATURE-x/planning-handoff.md"

record() {   # record DIR REPO BRANCH ITEM NUMBER: the request record of BRANCH; an empty ITEM leaves the field out
  local f="$1/.git/agent-kit/requests/$3.json"
  mkdir -p "${f%/*}"
  jq -nc --arg b "$3" --arg i "$4" --arg c "https://$(identity "$2")/pull/$5" \
    '{branch: $b, cr: $c} + (if $i == "" then {} else {item: $i} end)' >"$f"
}
link_of() { echo "https://$(identity "$1")/pull/$2"; }   # link_of REPO NUMBER
record "$app" app "feat/$FEATURE-one" "$FEATURE" "$APP_FEATURE"
record "$app" app "feat/$FOREIGN-x" "$FOREIGN" "$APP_FOREIGN"
record "$app" app "feat/$FIRST-app" "$FIRST" "$APP_ONLY"
record "$app" app "feat/$OTHER-app" "$OTHER" "$APP_OTHER"
record "$api" api "feat/$FIRST-x" "$FIRST" "$API_FIRST"
record "$api" api "feat/$FEATURE-x" "$FEATURE" "$API_FEATURE"
record "$api" api "feat/$OTHER-x" "$OTHER" "$API_OTHER"
record "$api" api "feat/$FIRST-y" "" "$API_BY_BRANCH"
record "$api" api feat/login "$FIRST" "$API_BY_RECORD"
record "$api" api "feat/$OTHER-z" "$FIRST" "$API_TWO"
record "$web" web "feat/$SECOND-x" "$SECOND" "$WEB_SECOND"
record "$web" web "feat/$FIRST-w" "$FIRST" "$WEB_FIRST"
record "$web" web "feat/$FEATURE-w" "$FEATURE" "$WEB_FEATURE"
record "$other" other "feat/$FIRST-o" "$FIRST" "$ELSE_FIRST"
git -C "$api" worktree add -q -b "feat/$FIRST-x" "$tmp/world/wt/api-first"
git -C "$api" worktree add -q -b "feat/$FEATURE-x" "$tmp/world/wt/api-feature"
git -C "$app" worktree add -q -b "feat/$FEATURE-one" "$tmp/world/wt/app-feature"
readonly api_wt="$tmp/world/wt/api-first" api_wt_feature="$tmp/world/wt/api-feature" app_wt="$tmp/world/wt/app-feature"
mkdir -p "$tmp/world/outside" "$app/sub"
ln -s "$api" "$tmp/world/api-link"

# --- transcripts, in the shape Claude Code writes ---------------------------------------------------------------------------------
# rec CWD CONTENT: a user record; an empty CWD leaves the field out.
rec() {
  jq -nc --arg c "$1" --arg t "$2" --arg at "$TYPED" '{parentUuid: null, isSidechain: false, userType: "external", sessionId: "s-1",
    version: "2.0.0", type: "user", entrypoint: "cli", message: {role: "user", content: $t}, uuid: "u-1", timestamp: $at}
    + (if $c == "" then {} else {cwd: $c} end)'
}
typed() {   # typed CWD NAME [ARGS]: the record of a typed slash command
  local body="<command-message>$2</command-message>${nl}<command-name>/$2</command-name>"
  [ -z "${3:-}" ] || body="$body${nl}<command-args>$3</command-args>"
  rec "$1" "$body"
}
transcript() {   # transcript LINE...: writes a transcript, prints its path
  local f l; f="$(mktemp "$tmp/t.XXXXXX")"
  for l in "$@"; do printf '%s\n' "$l" >>"$f"; done
  echo "$f"
}
run_of() { transcript "$(typed "$1" auto-ship "$FEATURE")"; }   # run_of CWD: /auto-ship 12 typed in CWD
HOME_RUN="$(run_of "$app")"; readonly HOME_RUN
front() { echo "kit-bin/host/code-host merge $1 --method squash --record p.md"; }
in_api() { echo "cd $api && $(front "$1")"; }
in_web() { echo "cd $web && $(front "$1")"; }

# hook CWD TRANSCRIPT COMMAND [AGENT]: sets decision ("" for none) and reason.
hook() {
  local out
  out="$(jq -nc --arg c "$1" --arg t "$2" --arg cmd "$3" --arg a "${4:-}" \
    '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $c, transcript_path: $t, tool_input: {command: $cmd}} + (if $a == "" then {} else {agent_id: $a, agent_type: "reviewer"} end)' |
    bash "$hook")"
  decision="" reason=""
  [ -z "$out" ] || { decision="$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out")"; reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")"; }
}
fail() { echo "  $*"; fails=$((fails+1)); }
allows() {   # allows LABEL CWD TRANSCRIPT COMMAND
  hook "$2" "$3" "$4"
  [ -z "$decision" ] || fail "$1: want the merge allowed: $4: $reason"
}
denies() {   # denies LABEL CWD TRANSCRIPT COMMAND [AGENT]
  hook "$2" "$3" "$4" "${5:-}"
  [ "$decision" = deny ] || fail "$1: want deny: $4"
}
# refused LABEL CWD TRANSCRIPT COMMAND [TEXT...]: denied by the rule of the pairs: the reason says the run covers the item and
# its listed prerequisites, and holds each TEXT.
refused() {
  local label="$1" part; denies "$1" "$2" "$3" "$4"
  [ "$decision" = deny ] || return 0
  shift; shift; shift; shift
  for part in prerequisite "/auto-ship" "$@"; do
    grep -qiF -- "$part" <<<"$reason" || fail "$label: the reason lacks '$part': $reason"
  done
}

# --- the pairs, from the home folder: cd, env -C, a subshell, a link, -R ----------------------------------------------------------
allows "api pair, cd" "$app" "$HOME_RUN" "$(in_api "$API_FIRST")"
allows "api pair, pushd" "$app" "$HOME_RUN" "pushd $api && $(front "$API_FIRST")"
allows "api pair, subshell" "$app" "$HOME_RUN" "(cd $api && $(front "$API_FIRST"))"
allows "api pair, env -C" "$app" "$HOME_RUN" "env -C $api $(front "$API_FIRST")"
allows "api pair, a symlinked folder" "$app" "$HOME_RUN" "cd $tmp/world/api-link && $(front "$API_FIRST")"
allows "api pair, a link" "$app" "$HOME_RUN" "$(front "$(link_of api "$API_FIRST")")"
allows "api pair, -R with the host" "$app" "$HOME_RUN" "$(front "$API_FIRST -R $(identity api)")"
allows "api pair, -R without the host" "$app" "$HOME_RUN" "$(front "$API_FIRST -R $TWO_OWNER/api")"
allows "web pair, cd" "$app" "$HOME_RUN" "$(in_web "$WEB_SECOND")"
allows "web pair, a link" "$app" "$HOME_RUN" "$(front "$(link_of web "$WEB_SECOND")")"
allows "the branch name alone ties it" "$app" "$HOME_RUN" "$(in_api "$API_BY_BRANCH")"
allows "the record alone ties it" "$app" "$HOME_RUN" "$(in_api "$API_BY_RECORD")"
allows "a branch name for the request" "$app" "$HOME_RUN" "$(in_api "feat/$FIRST-new")"

# Item 12 of the other repository is not the item of the run.
refused "item 12 in api, cd" "$app" "$HOME_RUN" "$(in_api "$API_FEATURE")"
refused "item 12 in api, env -C" "$app" "$HOME_RUN" "env -C $api $(front "$API_FEATURE")"
refused "item 12 in api, a link" "$app" "$HOME_RUN" "$(front "$(link_of api "$API_FEATURE")")"
refused "item 12 in api, -R" "$app" "$HOME_RUN" "$(front "$API_FEATURE -R $(identity api)")"
refused "item 12 in api, a branch name" "$app" "$HOME_RUN" "$(in_api "feat/$FEATURE-x")"
refused "item 12 in web, a link" "$app" "$HOME_RUN" "$(front "$(link_of web "$WEB_FEATURE")")"
refused "another item in api" "$app" "$HOME_RUN" "$(in_api "$API_OTHER")"
refused "another item in api, a link" "$app" "$HOME_RUN" "$(front "$(link_of api "$API_OTHER")")"
refused "api's id in web" "$app" "$HOME_RUN" "$(in_web "$WEB_FIRST")"
refused "api's id in web, a link" "$app" "$HOME_RUN" "$(front "$(link_of web "$WEB_FIRST")")"
refused "api's id in an unlisted repository" "$app" "$HOME_RUN" "cd $other && $(front "$ELSE_FIRST")"
refused "api's id in an unlisted repository, a link" "$app" "$HOME_RUN" "$(front "$(link_of other "$ELSE_FIRST")")"
refused "api's id in a repository that is not on this machine" "$app" "$HOME_RUN" "$(front "$(link_of nowhere "$API_FIRST")")"
# "A request whose item cannot be told passes" does not hold in another repository.
refused "no record for the request" "$app" "$HOME_RUN" "$(in_api "$API_UNKNOWN")"
refused "a branch with no id and no record" "$app" "$HOME_RUN" "$(in_api feat/none)"
refused "a request the hook cannot read" "$app" "$HOME_RUN" "cd $api && $(front '"$N"')"
refused "two ids for one request" "$app" "$HOME_RUN" "$(in_api "$API_TWO")"
# The record counts where the request is: home's record of the same number says nothing about api's request.
refused "only home's record names the id" "$app" "$HOME_RUN" "$(front "$(link_of api "$APP_ONLY")")"
record "$api" api "feat/$FIRST-late" "$FIRST" "$APP_ONLY"
allows "the same, with the record in api" "$app" "$HOME_RUN" "$(front "$(link_of api "$APP_ONLY")")"
rm "$api/.git/agent-kit/requests/feat/$FIRST-late.json"

# --- the pairs, from a worktree of the other repository ---------------------------------------------------------------------------
allows "from api's worktree, the number" "$api_wt" "$HOME_RUN" "$(front "$API_FIRST")"
allows "from api's worktree, a link" "$api_wt" "$HOME_RUN" "$(front "$(link_of api "$API_FIRST")")"
allows "from api's worktree, its branch" "$api_wt" "$HOME_RUN" "kit-bin/host/code-host merge --method squash --record p.md"
allows "from api's main checkout" "$api" "$HOME_RUN" "$(front "$API_FIRST")"
refused "from api's worktree, item 12" "$api_wt" "$HOME_RUN" "$(front "$API_FEATURE")"
refused "from api's worktree, another item" "$api_wt" "$HOME_RUN" "$(front "$API_OTHER")"
refused "from api's worktree, unknown item" "$api_wt" "$HOME_RUN" "$(front "$API_UNKNOWN")"
refused "from api's worktree of item 12, its branch" "$api_wt_feature" "$HOME_RUN" "kit-bin/host/code-host merge --method squash --record p.md"
refused "from api's main checkout, a branch with no id" "$api" "$HOME_RUN" "kit-bin/host/code-host merge --method squash --record p.md"

# --- the home of the run is where the command was typed ---------------------------------------------------------------------------
allows "typed in a subfolder" "$app" "$(run_of "$app/sub")" "$(in_api "$API_FIRST")"
allows "typed in a worktree of home" "$app_wt" "$(run_of "$app_wt")" "$(in_api "$API_FIRST")"
refused "typed in a worktree of home, item 12 in api" "$app_wt" "$(run_of "$app_wt")" "$(in_api "$API_FEATURE")"
moved="$(transcript "$(rec "$api" 'look at the failing check')" "$(typed "$app" auto-ship "$FEATURE")" "$(rec "$api" 'continue')")"
allows "other records name other folders" "$api_wt" "$moved" "$(front "$API_FIRST")"
refused "other records name other folders, item 12 in api" "$api_wt" "$moved" "$(front "$API_FEATURE")"
again="$(transcript "$(typed "$api" auto-ship "$FEATURE")" "$(typed "$app" auto-ship "$FEATURE")")"
refused "the later typed command counts" "$app" "$again" "$(in_api "$API_FEATURE")"

# --- the usual merge: a request of the home repository is judged as before, and no tool or fetch runs for it ------------------------
printf '#!/usr/bin/env bash\ncase " $* " in *" fetch "* | *" ls-remote "* | *" pull "* | *" clone "*) echo "git $*" >>"%s" ;; esac\nexec "%s" "$@"\n' \
  "$net_log" "$(command -v git)" >"$tmp/git-stub"
printf '#!/usr/bin/env bash\necho "ssh $*" >>"%s"\nexit %s\n' "$net_log" "$EXIT_FAILS" >"$tmp/ssh-stub"
mkdir -p "$tmp/stubs"; mv "$tmp/git-stub" "$tmp/stubs/git"; chmod +x "$tmp/stubs/git" "$tmp/ssh-stub"
real_path="$PATH" real_ssh="$GIT_SSH_COMMAND"
export PATH="$tmp/stubs:$PATH" GIT_SSH_COMMAND="$tmp/ssh-stub"
# The recorders record, so their silence below says something.
: >"$net_log"; git -C "$app" fetch -q origin >/dev/null 2>&1
grep -q '^git ' "$net_log" && grep -q '^ssh ' "$net_log" || { echo "  the network recorders record nothing: $(cat "$net_log")"; fails=$((fails+1)); }
: >"$tool_log"; : >"$net_log"
allows "home request, number" "$app" "$HOME_RUN" "$(front "$APP_FEATURE")"
allows "home request, a link" "$app" "$HOME_RUN" "$(front "$(link_of app "$APP_FEATURE")")"
allows "home request, -R" "$app" "$HOME_RUN" "$(front "$APP_FEATURE -R $(identity app)")"
allows "home request from a worktree of home" "$app_wt" "$HOME_RUN" "$(front "$APP_FEATURE")"
allows "home request, cd to a worktree" "$app" "$HOME_RUN" "cd $app_wt && $(front "$APP_FEATURE")"
allows "home request, unknown item passes as before" "$app" "$HOME_RUN" "$(front "$API_UNKNOWN")"
denies "home request of another item" "$app" "$HOME_RUN" "$(front "$APP_FOREIGN")"
denies "home request of a prerequisite's id" "$app" "$HOME_RUN" "$(front "$APP_ONLY")"
[ ! -s "$tool_log" ] || fail "a home request ran the tool: $(cat "$tool_log")"
[ ! -s "$net_log" ] || fail "a home request reached for the network: $(cat "$net_log")"
allows "a prerequisite, watched" "$app" "$HOME_RUN" "$(in_api "$API_FIRST")"
grep -qxF "$app|$FEATURE --pairs" "$tool_log" || fail "a prerequisite: want the tool run as '$FEATURE --pairs' in $app, got: $(cat "$tool_log")"
[ ! -s "$net_log" ] || fail "a prerequisite reached for the network: $(cat "$net_log")"
export PATH="$real_path" GIT_SSH_COMMAND="$real_ssh"

# --- a home request merged from a folder of another repository: its item is home's, whatever that repository calls the number -----
: >"$tool_log"
from_api() {   # from_api LABEL: item 12's request is merged and item 14's is not, by link and by -R, after cd and in api's worktree
  local by req
  for by in "$(link_of app "$APP_FEATURE")" "$APP_FEATURE -R $(identity app)" "$APP_FEATURE -R $TWO_OWNER/app"; do
    allows "$1: home's item 12 after cd" "$app" "$HOME_RUN" "$(in_api "$by")"
    allows "$1: home's item 12 from a worktree" "$api_wt" "$HOME_RUN" "$(front "$by")"
  done
  for req in "$(link_of app "$APP_OTHER")" "$APP_OTHER -R $(identity app)" "$APP_OTHER -R $TWO_OWNER/app"; do
    denies "$1: home's item 14 after cd" "$app" "$HOME_RUN" "$(in_api "$req")"
    denies "$1: home's item 14 from a worktree" "$api_wt" "$HOME_RUN" "$(front "$req")"
  done
}
from_api "api knows neither number"
# api's records give the same numbers the opposite answer, so a look into them shows.
record "$api" api "feat/$OTHER-same" "$OTHER" "$APP_FEATURE"
record "$api" api "feat/$FEATURE-same" "$FEATURE" "$APP_OTHER"
from_api "api has both numbers under other items"
rm "$api/.git/agent-kit/requests/feat/$OTHER-same.json" "$api/.git/agent-kit/requests/feat/$FEATURE-same.json"
denies "home's item 14 from home, as before" "$app" "$HOME_RUN" "$(front "$(link_of app "$APP_OTHER")")"
[ ! -s "$tool_log" ] || fail "a home request from api ran the tool: $(cat "$tool_log")"

# --- several merges in one command: each must pass --------------------------------------------------------------------------------
both="$(in_api "$API_FIRST") && $(in_web "$WEB_SECOND")"
allows "two pairs" "$app" "$HOME_RUN" "$both"
allows "home's item and a pair" "$app" "$HOME_RUN" "$(front "$APP_FEATURE") && $(in_api "$API_FIRST")"
refused "a pair and then one that is none" "$app" "$HOME_RUN" "$(in_api "$API_FIRST") && $(in_web "$WEB_FIRST")"
refused "one that is none and then a pair" "$app" "$HOME_RUN" "$(in_api "$API_FEATURE") && $(in_web "$WEB_SECOND")"
refused "home's item and then item 12 of api" "$app" "$HOME_RUN" "$(front "$APP_FEATURE") && $(in_api "$API_FEATURE")"
denies "a pair and then another item of home" "$app" "$HOME_RUN" "$(in_api "$API_FIRST") && cd $app && $(front "$APP_FOREIGN")"

# --- a ship plan's Item: line names the run like an argument ----------------------------------------------------------------------
mkdir -p "$app/private/ship"
printf '# Plan\n\nItem: %s\n\n## Unresolved\n\nnone\n' "$FEATURE" >"$app/private/ship/p.md"
by_plan="$(transcript "$(typed "$app" auto-ship private/ship/p.md)")"
allows "a plan: a pair" "$app" "$by_plan" "$(in_api "$API_FIRST")"
allows "a plan: home's item" "$app" "$by_plan" "$(front "$APP_FEATURE")"
refused "a plan: item 12 in api" "$app" "$by_plan" "$(in_api "$API_FEATURE")"
allows "a plan by its full path, from api's worktree" "$api_wt" "$(transcript "$(typed "$app" auto-ship "$app/private/ship/p.md")")" "$(front "$API_FIRST")"

# --- what the plan must be, and the tool ------------------------------------------------------------------------------------------
pair_merge="$(in_api "$API_FIRST")"
printf 'Spec: approved\n\n## Build order\n\n- %s in api (%s)\n' "$FIRST" "$WHY" >"$PLAN"
refused "no such section" "$app" "$HOME_RUN" "$pair_merge"
planned
allows "the section is back" "$app" "$HOME_RUN" "$pair_merge"
perl -pi -e 's/^Spec: approved$/Spec: in progress/' "$PLAN"
refused "the plan is not approved" "$app" "$HOME_RUN" "$pair_merge" "is not approved"
allows "not approved, home's item as before" "$app" "$HOME_RUN" "$(front "$APP_FEATURE")"
planned
item_in "$api" "$FIRST"
refused "the prerequisite has no Needed by line" "$app" "$HOME_RUN" "$pair_merge" "Needed by"
item_in "$api" "$FIRST" "Needed by: $FEATURE in app ($WHY)"
prerequisite_plan "$app" "$FEATURE" "- $FIRST in api (\$(touch $tmp/$UNTOUCHED) \`touch $tmp/$UNTOUCHED\`)"
allows "shell text in a reason is data" "$app" "$HOME_RUN" "$pair_merge"
prerequisite_plan "$app" "$FEATURE" "- $FIRST in \$(touch\${IFS}$tmp/$UNTOUCHED) ($WHY)"
refused "shell text as a name" "$app" "$HOME_RUN" "$pair_merge"
[ ! -e "$tmp/$UNTOUCHED" ] || fail "text of the plan was run"
planned

stand_in() { printf '%s\n' "$@" >"$tool_stand_in"; }   # stand_in LINE...: the script that answers for the tool
good_row="printf '%s\\t%s\\t%s\\n' $FIRST api $api"
stand_in "$good_row"
allows "a stand-in that prints the pair" "$app" "$HOME_RUN" "$pair_merge"
stand_in "$good_row" "echo 'prerequisites: the disk went away' >&2" "exit $EXIT_FAILS"
refused "the tool fails, rows or not" "$app" "$HOME_RUN" "$pair_merge" "the disk went away"
stand_in "echo 'here are your prerequisites: $FIRST in api'"
refused "output that is no row" "$app" "$HOME_RUN" "$pair_merge"
stand_in "printf '%s\\t%s\\n' $FIRST api"
refused "a row without its path" "$app" "$HOME_RUN" "$pair_merge"
stand_in "printf '%s\\t%s\\t%s\\n' $FIRST api $tmp/world/nothing"
refused "a path that is not there" "$app" "$HOME_RUN" "$pair_merge"
stand_in "printf '%s\\t%s\\t%s\\n' $FIRST api $web"
refused "a path of another repository" "$app" "$HOME_RUN" "$pair_merge"
rm "$tool_stand_in"
mv "$tool" "$tool.away"
refused "the tool is missing" "$app" "$HOME_RUN" "$pair_merge"
mv "$tool.away" "$tool"
allows "the tool is back" "$app" "$HOME_RUN" "$pair_merge"

# --- what stays -------------------------------------------------------------------------------------------------------------------
allows "a subagent's twin: the session itself" "$app" "$HOME_RUN" "$pair_merge"
denies "a subagent" "$app" "$HOME_RUN" "$pair_merge" sub-1
for c in "gh pr merge $API_FIRST" "gh -R $TWO_OWNER/api pr merge $API_FIRST" "kit-bin/host/code-host-github merge $API_FIRST"; do
  denies "not the front door" "$app" "$HOME_RUN" "cd $api && $c"
done
ship="$(typed "$app" auto-ship "$FEATURE")"
denies "a stop" "$app" "$(transcript "$ship" "$(rec "$app" 'stop')")" "$pair_merge"
denies "a stop, then continue" "$app" "$(transcript "$ship" "$(rec "$app" 'stop')" "$(rec "$app" 'continue')")" "$pair_merge"
denies "another command" "$app" "$(transcript "$ship" "$(typed "$app" build "$FOREIGN")")" "$pair_merge"
denies "/approve-ship" "$app" "$(transcript "$(typed "$app" approve-ship "$FEATURE")")" "$pair_merge"
allows "a neutral message keeps the run" "$app" "$(transcript "$ship" "$(rec "$app" 'what is the status?')")" "$pair_merge"
narrowed="$(transcript "$ship" "$(rec "$app" "merge #$FIRST")" "$(rec "$app" 'what is the status?')")"
allows "narrowed to the api item" "$app" "$narrowed" "$pair_merge"
denies "narrowed away from web's pair" "$app" "$narrowed" "$(in_web "$WEB_SECOND")"
denies "narrowed away from home's item" "$app" "$narrowed" "$(front "$APP_FEATURE")"
denies "narrowing opens no third repository" "$app" "$narrowed" "$(in_web "$WEB_FIRST")"
to_feature="$(transcript "$ship" "$(rec "$app" "merge #$FEATURE")" "$(rec "$app" 'what is the status?')")"
denies "narrowed to 12: api's item 12 stays out" "$app" "$to_feature" "$(in_api "$API_FEATURE")"

# A narrowed run reads a home request at home too: api's records give its number the opposite answer.
record "$api" api "feat/$OTHER-same" "$OTHER" "$APP_FEATURE"
record "$api" api "feat/$FEATURE-same" "$FEATURE" "$APP_OTHER"
home_feature="$(link_of app "$APP_FEATURE")" home_other="$(link_of app "$APP_OTHER")"
said_now="$(transcript "$ship" "$(rec "$app" "merge #$FEATURE")")"
for t in "$to_feature" "$said_now"; do
  label="narrowed to 12"; [ "$t" = "$to_feature" ] || label="latest message 'merge #12'"
  allows "$label: home's 12 by link after cd" "$app" "$t" "$(in_api "$home_feature")"
  allows "$label: home's 12 by link from api's worktree" "$api_wt" "$t" "$(front "$home_feature")"
  denies "$label: home's 14 by link after cd" "$app" "$t" "$(in_api "$home_other")"
  denies "$label: home's 14 by link from api's worktree" "$api_wt" "$t" "$(front "$home_other")"
done
rm "$api/.git/agent-kit/requests/feat/$OTHER-same.json" "$api/.git/agent-kit/requests/feat/$FEATURE-same.json"

# The latest message itself names the pair's id: that is no word for the same number in a third repository.
named_now="$(transcript "$ship" "$(rec "$app" "merge #$FIRST")")"
allows "the latest message names a pair" "$app" "$named_now" "$pair_merge"
refused "the latest message names 13: web's 13" "$app" "$named_now" "$(in_web "$WEB_FIRST")"
refused "the latest message names 13: an unlisted repository's 13" "$app" "$named_now" "cd $other && $(front "$ELSE_FIRST")"

# A run with no item id is as before, and runs no tool.
: >"$tool_log"
no_id="$(transcript "$(typed "$app" auto-ship 'fix the typo')")"
allows "no id: a request in api" "$app" "$no_id" "$(in_api "$API_UNKNOWN")"
allows "no id: api's item 12" "$app" "$no_id" "$(in_api "$API_FEATURE")"
[ ! -s "$tool_log" ] || fail "a run with no id ran the tool: $(cat "$tool_log")"

# Without a home repository today's rule holds for the whole call: item 12 by the record, whatever the repository.
for where in "" "$tmp/world/outside" "$tmp/world/gone"; do
  homeless="$(run_of "$where")"
  : >"$tool_log"
  allows "home '$where': item 12 in api" "$app" "$homeless" "$(in_api "$API_FEATURE")"
  allows "home '$where': unknown item in api" "$app" "$homeless" "$(in_api "$API_UNKNOWN")"
  denies "home '$where': api's item 13" "$app" "$homeless" "$(in_api "$API_FIRST")"
  denies "home '$where': two merges, one of another item" "$app" "$homeless" "$(in_api "$API_FEATURE") && $(in_web "$WEB_FIRST")"
  [ ! -s "$tool_log" ] || fail "home '$where' ran the tool: $(cat "$tool_log")"
done

# --- T3 Code: the same record, with T3's database saying the owner wrote it -------------------------------------------------------
if command -v sqlite3 >/dev/null 2>&1; then
  mkdir -p "$T3CODE_HOME/userdata"
  sqlite3 "$T3CODE_HOME/userdata/statev2.sqlite" "CREATE TABLE orchestration_v2_projection_provider_threads (payload_json TEXT);
    CREATE TABLE orchestration_v2_projection_messages (thread_id TEXT, role TEXT, created_at TEXT, payload_json TEXT);
    INSERT INTO orchestration_v2_projection_provider_threads VALUES (json_object('appThreadId', '$T3_THREAD', 'nativeThreadRef', json_object('nativeId', '$T3_SESSION')));
    INSERT INTO orchestration_v2_projection_messages VALUES ('$T3_THREAD', 'user', '$TYPED', json_object('createdBy', 'user', 'text', '/auto-ship $FEATURE'));"
  in_t3="$(transcript "$(typed "$app" auto-ship "$FEATURE" | jq -c --arg s "$T3_SESSION" '.entrypoint = "t3-code" | .sessionId = $s | .turnOrigin = "sdk" | .promptSource = "sdk"')")"
  allows "T3: a pair" "$app" "$in_t3" "$pair_merge"
  refused "T3: item 12 in api" "$app" "$in_t3" "$(in_api "$API_FEATURE")"
fi
# --- a bare number in a later message speaks of the repository the run was typed in ----------------------------------------------
# Every merge here is pinned to a commit on record, so today's rule about the commit refuses none of them.
readonly OWNER_TYPED_FIX="fix the typo"
readonly QUESTION="what is the status?"
head_of() { git -C "$1" rev-parse HEAD; }   # head_of DIR
shown() {   # shown REPO-DIR REPO BRANCH NUMBER: the owner was shown the commit of BRANCH, request NUMBER
  (cd "$1" && "$tmp/kit/bin/gates/reviewed" set --branch "$3" --cr "$(link_of "$2" "$4")" >/dev/null) || fail "fixture: no reviewed record for $2 $3"
  printf 'Head: %s\n' "$(head_of "$1")" >"$1/.git/9a-record.md"
}
shown "$app" app "feat/$FEATURE-one" "$APP_FEATURE"
shown "$api" api "feat/$FIRST-x" "$API_FIRST"
shown "$api" api "feat/$FEATURE-x" "$API_FEATURE"
shown "$api" api "feat/$OTHER-x" "$API_OTHER"
shown "$web" web "feat/$FIRST-w" "$WEB_FIRST"
shown "$web" web "feat/$SECOND-x" "$WEB_SECOND"
shown "$other" other "feat/$FIRST-o" "$ELSE_FIRST"

# The three commands that merge. front_pin, gh_pin, glab_pin: DIR REF, the command for a request of the repository of DIR.
front_pin() { echo "kit-bin/host/code-host merge $2 --method squash --record $1/.git/9a-record.md"; }
gh_pin() { echo "gh pr merge $2 --match-head-commit $(head_of "$1")"; }
glab_pin() { echo "glab mr merge $2 --sha $(head_of "$1")"; }
readonly BY_ALL="front_pin gh_pin glab_pin"

# said CWD TEXT...: /auto-ship 12 typed in app, then each TEXT as a later message recorded in CWD.
said() {
  local cwd="$1" t; shift
  local lines=("$(typed "$app" auto-ship "$FEATURE")")
  for t in "$@"; do lines+=("$(rec "$cwd" "$t")"); done
  transcript "${lines[@]}"
}
unrun() { transcript "$(rec "$app" "$1")"; }   # unrun TEXT: the same words with no run open

# B's own item 12 and a bare number. Each command, each way to reach the request, each wording.
for words in "merge #$FEATURE" "merge $FEATURE" "yes, merge #$FEATURE"; do
  t="$(said "$app" "$words")"
  # Every command for the first wording, one for the others: what differs there is the reading of the message.
  commands=gh_pin
  [ "$words" != "merge #$FEATURE" ] || commands="$BY_ALL"
  for by in $commands; do
    b="$("$by" "$api" "$API_FEATURE")"
    denies "'$words', $by, B's 12 from B's worktree" "$api_wt" "$t" "$b"
    denies "'$words', $by, B's 12 from B's main checkout" "$api" "$t" "$b"
    denies "'$words', $by, B's 12 after cd" "$app" "$t" "cd $api && $b"
    denies "'$words', $by, B's 12 by link, from B" "$api" "$t" "$("$by" "$api" "$(link_of api "$API_FEATURE")")"
    denies "'$words', $by, B's 12 by link, from home" "$app" "$t" "$("$by" "$api" "$(link_of api "$API_FEATURE")")"
    # Twins: home's 12 as today, and B's 12 once the message names it by its link.
    allows "'$words', $by, home's 12" "$app" "$t" "$("$by" "$app" "$APP_FEATURE")"
    link_said="$(said "$app" "merge $(link_of api "$API_FEATURE")")"
    allows "$by, B's 12 named by link, from B's worktree" "$api_wt" "$link_said" "$b"
    allows "$by, B's 12 named by link, from B's main checkout" "$api" "$link_said" "$b"
    allows "$by, B's 12 named by link, link on the command line from B" "$api" "$link_said" "$("$by" "$api" "$(link_of api "$API_FEATURE")")"
    # Twin: the same words with no run open.
    allows "'$words', no run, $by, B's 12" "$api_wt" "$(unrun "$words")" "$b"
  done
done
to_twelve="$(said "$app" "merge #$FEATURE")"
# Only the front door merges home's request from B's folder: gh and glab merge in the repository they run in.
allows "front door, home's 12 by link from B" "$api_wt" "$to_twelve" "$(front_pin "$app" "$(link_of app "$APP_FEATURE")")"
denies "gh -R in B, B's item $FEATURE" "$api" "$to_twelve" "$(gh_pin "$api" "$API_FEATURE") -R $TWO_OWNER/api"
denies "glab -R in B, B's item $FEATURE" "$api" "$to_twelve" "$(glab_pin "$api" "$API_FEATURE") -R $TWO_OWNER/api"
allows "gh -R at home, home's item $FEATURE" "$app" "$to_twelve" "$(gh_pin "$app" "$APP_FEATURE") -R $TWO_OWNER/app"

# A number that names the request itself is as bare: only a listed pair passes.
for form in "PR " "!"; do
  denies "merge $form$API_FEATURE: B's unlisted request" "$api" "$(said "$app" "merge $form$API_FEATURE")" "$(gh_pin "$api" "$API_FEATURE")"
  allows "merge $form$API_FIRST: B's listed request" "$api" "$(said "$app" "merge $form$API_FIRST")" "$(gh_pin "$api" "$API_FIRST")"
  allows "merge $form$API_FEATURE, no run" "$api" "$(unrun "merge $form$API_FEATURE")" "$(gh_pin "$api" "$API_FEATURE")"
done

# Another item of B that the plan does not list.
for by in $BY_ALL; do
  denies "$by: 'merge #$OTHER', B's unlisted item" "$api_wt" "$(said "$app" "merge #$OTHER")" "$("$by" "$api" "$API_OTHER")"
  allows "$by: 'merge #$OTHER', no run" "$api_wt" "$(unrun "merge #$OTHER")" "$("$by" "$api" "$API_OTHER")"
done

# "merge #13": B's pair, and 13 in a third repository.
to_first="$(said "$app" "merge #$FIRST")"
for by in $BY_ALL; do
  allows "$by: 13, B's pair from B's worktree" "$api_wt" "$to_first" "$("$by" "$api" "$API_FIRST")"
  allows "$by: 13, B's pair after cd" "$app" "$to_first" "cd $api && $("$by" "$api" "$API_FIRST")"
  denies "$by: 13, web's 13" "$web" "$to_first" "$("$by" "$web" "$WEB_FIRST")"
  denies "$by: 13, web's 13 after cd" "$app" "$to_first" "cd $web && $("$by" "$web" "$WEB_FIRST")"
  denies "$by: 13, an unlisted repository's 13" "$other" "$to_first" "$("$by" "$other" "$ELSE_FIRST")"
  allows "$by: web's 13 named by link" "$web" "$(said "$app" "merge $(link_of web "$WEB_FIRST")")" "$("$by" "$web" "$WEB_FIRST")"
  allows "$by: web's 13, no run" "$web" "$(unrun "merge #$FIRST")" "$("$by" "$web" "$WEB_FIRST")"
done

# One check runs the tool once in the shell that reads the latest message and once in the check's own: each start costs, and
# too many of them end the check at its deadline.
readonly PAIR_RUNS_MOST=2
: >"$tool_log"
allows "13, B's pair after cd, counted" "$app" "$to_first" "cd $api && $(front_pin "$api" "$API_FIRST")"
runs="$(grep -c . "$tool_log")"
[ "$runs" -gt 0 ] && [ "$runs" -le "$PAIR_RUNS_MOST" ] || fail "one check ran the tool $runs times, want 1 to $PAIR_RUNS_MOST"

# Several merges in one command: each must pass.
to_thirteen="$(said "$app" "merge #$FIRST")"
two_thirteens="$(gh_pin "$api" "$API_FIRST") && cd $web && $(gh_pin "$web" "$WEB_FIRST")"
denies "B's 13 and then web's 13" "$api" "$to_thirteen" "$two_thirteens"
allows "B's 13 twice" "$api" "$to_thirteen" "$(gh_pin "$api" "$API_FIRST") && $(gh_pin "$api" "$API_FIRST")"

# Two bare numbers close the run, and the message that closed it is still held to the pairs.
for words in "merge #$FEATURE and #$FIRST" "merge #$FEATURE, #$FIRST"; do
  t="$(said "$app" "$words")"
  denies "'$words': B's unlisted 12" "$api" "$t" "$(gh_pin "$api" "$API_FEATURE")"
  allows "'$words': home's 12" "$app" "$t" "$(gh_pin "$app" "$APP_FEATURE")"
  allows "'$words': B's listed 13" "$api" "$t" "$(gh_pin "$api" "$API_FIRST")"
done
# This form is no approval today, so it has no allowed twin.
denies "'merge' twice: B's unlisted 12" "$api" "$(said "$app" "merge #$FEATURE and merge #$FIRST")" "$(gh_pin "$api" "$API_FEATURE")"
both_numbers="merge #$FEATURE and #$FIRST"
denies "two numbers, front door: B's unlisted 12" "$api" "$(said "$app" "$both_numbers")" "$(front_pin "$api" "$API_FEATURE")"
denies "two numbers, then a question: B's unlisted 12" "$api" "$(said "$api" "$both_numbers" "$QUESTION")" "$(gh_pin "$api" "$API_FEATURE")"
allows "two numbers after a stop: nothing is filtered" "$api" "$(said "$app" "stop" "$both_numbers")" "$(gh_pin "$api" "$API_FEATURE")"
ended="$(transcript "$(typed "$app" auto-ship "$FEATURE")" "$(typed "$app" build "$FOREIGN")" "$(rec "$app" "$both_numbers")")"
allows "two numbers after another command: nothing is filtered" "$api" "$ended" "$(gh_pin "$api" "$API_FEATURE")"

# The refusal says how to name the request.
hook "$api" "$(said "$app" "merge #$FEATURE")" "$(gh_pin "$api" "$API_FEATURE")"
grep -qw link <<<"$reason" || fail "the refusal does not say to name the request by its link: $reason"

# The approval kept past a harmless question (grants.sh), also when the message was recorded in B's folder.
for at in "$app" "$api"; do
  kept="$(said "$at" "merge #$FEATURE" "$QUESTION")"
  latest="$(said "$at" "merge #$FEATURE")"
  for by in $BY_ALL; do
    b="$("$by" "$api" "$API_FEATURE")"
    for t in "$latest" "$kept"; do
      label="$by, said in ${at##*/}"; [ "$t" = "$latest" ] || label="$label, then a question"
      denies "$label: B's 12 from B" "$api" "$t" "$b"
      denies "$label: B's 12 after cd" "$app" "$t" "cd $api && $b"
    done
    # An item id approved in B's folder is no approval at home, so home's twin is for the run's own folder only.
    [ "$at" != "$app" ] || allows "$by, then a question: home's 12" "$app" "$kept" "$("$by" "$app" "$APP_FEATURE")"
  done
done
for by in $BY_ALL; do
  b="$("$by" "$api" "$API_FEATURE")"
  allows "$by: B's 12 by link, then a question" "$api" "$(said "$app" "merge $(link_of api "$API_FEATURE")" "$QUESTION")" "$b"
  allows "$by: B's 13 by number, then a question" "$api" "$(said "$api" "merge #$FIRST" "$QUESTION")" "$("$by" "$api" "$API_FIRST")"
  denies "$by: web's 13 by number, then a question" "$web" "$(said "$web" "merge #$FIRST" "$QUESTION")" "$("$by" "$web" "$WEB_FIRST")"
done

# A plan's Item: line is an id too.
plan_said="$(transcript "$(typed "$app" auto-ship private/ship/p.md)" "$(rec "$app" "merge #$FEATURE")")"
denies "a plan's run: B's 12" "$api" "$plan_said" "$(gh_pin "$api" "$API_FEATURE")"
allows "a plan's run: home's 12" "$app" "$plan_said" "$(gh_pin "$app" "$APP_FEATURE")"

# What does not change: a run that is over, a run with no id, a home that is not known.
stopped="$(said "$app" "stop" "merge #$FEATURE")"
other_command="$(transcript "$(typed "$app" auto-ship "$FEATURE")" "$(typed "$app" build "$FOREIGN")" "$(rec "$app" "merge #$FEATURE")")"
no_id_said="$(transcript "$(typed "$app" auto-ship "$OWNER_TYPED_FIX")" "$(rec "$app" "merge #$FEATURE")")"
for by in $BY_ALL; do
  b="$("$by" "$api" "$API_FEATURE")"
  allows "$by: a stopped run" "$api" "$stopped" "$b"
  allows "$by: a run ended by another command" "$api" "$other_command" "$b"
  allows "$by: a run with no id" "$api" "$no_id_said" "$b"
  for where in "" "$tmp/world/outside" "$tmp/world/gone"; do
    allows "$by: home '$where'" "$api" "$(transcript "$(typed "$where" auto-ship "$FEATURE")" "$(rec "$app" "merge #$FEATURE")")" "$b"
  done
done

# The owner's yes to the agent's question names its requests by link, and stays as it is.
asks_then() {   # asks_then QUESTION ANSWER: /auto-ship 12, the agent's QUESTION, the owner's ANSWER
  transcript "$(typed "$app" auto-ship "$FEATURE")" \
    "$(jq -nc --arg c "$app" --arg t "$1" --arg at "$TYPED" '{type: "assistant", isSidechain: false, cwd: $c, timestamp: $at,
      message: {role: "assistant", content: [{type: "text", text: $t}]}}')" \
    "$(rec "$app" "$2")"
}
l12="$(link_of api "$API_FEATURE")" l13="$(link_of web "$WEB_FIRST")"
for by in $BY_ALL; do
  b="$("$by" "$api" "$API_FEATURE")" w="$("$by" "$web" "$WEB_FIRST")"
  allows "$by: yes to a question with a link" "$api" "$(asks_then "Can I merge $l12?" yes)" "$b"
  allows "$by: merge both" "$web" "$(asks_then "Can I merge $l12 and $l13?" "merge both")" "$w"
  allows "$by: yes to all" "$web" "$(asks_then "1. Can I merge $l12?${nl}2. Can I merge $l13?" "yes to all")" "$w"
done

: two worktrees of it are one repository -------------------------------------------------------------
git -C "$app" remote remove origin
allows "no origin: a worktree of home" "$app_wt" "$HOME_RUN" "$(front "$APP_FEATURE")"
allows "no origin: unknown item passes as before" "$app_wt" "$HOME_RUN" "$(front "$API_UNKNOWN")"
allows "no origin: cd from home to its worktree" "$app" "$HOME_RUN" "cd $app_wt && $(front "$API_UNKNOWN")"
refused "no origin: the tool cannot list the pairs" "$app" "$HOME_RUN" "$pair_merge" "origin"

# --- a record file that cannot be read as one record does not count and hides no other ----------------------------------------------
readonly REC_CR=77 REC_OTHER_CR=78
recs="$tmp/recs"; git init -q "$recs"; mkdir -p "$recs/.git/agent-kit/requests"
good="$recs/.git/agent-kit/requests/good.json" odd="$recs/.git/agent-kit/requests/odd.json"
cr_record() { printf '{"cr":"%s"}' "$1"; }   # cr_record CR: no final newline
# listed_records FIRST SECOND: what request_records prints when find gives the two files in this order.
listed_records() {
  (
    source "$tmp/kit/bin/lib.sh"; source "$tmp/kit/hooks/merge-word/request.sh"
    first="$1" second="$2"
    find() { printf '%s\n' "$first" "$second"; }
    request_records "$recs" "$REC_CR" 2>/dev/null
  )
}
records_case() {   # records_case LABEL GOOD_END TEXT: odd.json holds TEXT; only good.json names the request
  local label="$1" got order
  printf '%s%s' "$(cr_record "$REC_CR")" "$2" >"$good"
  printf '%s' "$3" >"$odd"
  for order in "$good $odd" "$odd $good"; do
    # shellcheck disable=SC2086  # two paths without blanks
    got="$(listed_records $order)"
    [ "$got" = "$good" ] || fail "records, $label (${order##*/} last): want good.json alone, got: $got"
  done
}
records_case "a broken file" "$nl" "{\"cr\":\"$REC_CR\""
records_case "a file with two documents" "$nl" "$(cr_record "$REC_CR")$nl$(cr_record "$REC_CR")$nl"
records_case "an empty file" "$nl" ""
records_case "no final newline" "" "$(cr_record "$REC_OTHER_CR")"
records_case "halves that join into one document" "" "}"

# A file jq reads in one way as a whole input and may read in another from a variable (a NUL or an RS byte, with jq 1.6):
# it counts when jq reads it alone as one record that names the request.
readonly NUL_BYTE='\000' RS_BYTE='\036'
alone_counts() { jq -e -s --arg cr "$REC_CR" 'length == 1 and .[0].cr == $cr' "$1" >/dev/null 2>&1; }
byte_case() {   # byte_case LABEL FORMAT: odd.json is printf FORMAT of a record that names the request
  local label="$1" got want="$good"
  printf '%s\n' "$(cr_record "$REC_CR")" >"$good"
  # shellcheck disable=SC2059  # the format is the case
  printf "$2" "$(cr_record "$REC_CR")" >"$odd"
  ! alone_counts "$odd" || want="$good$nl$odd"
  got="$(listed_records "$good" "$odd")"
  [ "$got" = "$want" ] || fail "records, $label: want ${want//$nl/ }, got: ${got//$nl/ }"
}
byte_case "a NUL byte after the document" "%s$NUL_BYTE"
byte_case "a NUL byte after the final newline" "%s\\n$NUL_BYTE"
byte_case "an RS byte before the document" "$RS_BYTE%s\\n"

# \u0000 in a record: a caller reads the item and the branch as if it were not there, one whole line each.
readonly REC_ITEM=12 REC_BRANCH_ITEM=14 REC_NAME_ITEM=3
# items_case LABEL ITEM BRANCH WANT...: request_items for one record with these JSON string bodies prints the lines WANT.
items_case() {
  local label="$1" got want
  printf '{"cr":"%s","item":"%s","branch":"%s"}\n' "$REC_CR" "$2" "$3" >"$good"
  shift; shift; shift
  want="$(printf '<%s>' "$@")"
  got="$(
    source "$tmp/kit/bin/lib.sh"; source "$tmp/kit/hooks/merge-word/request.sh"
    # an assignment first: as an argument, bash 3.2 expands the braces inside the quotes
    code="$(sed -n "/^readonly ITEM_JQ=/,/'\$/p" "$hook"; sed -n '/^request_items() {/,/^}/p' "$hook")"
    eval "$code"
    find() { printf '%s\n' "$good"; }
    while IFS= read -r line; do printf '<%s>' "$line"; done < <(request_items "$recs" "$REC_CR")
  )"
  [ "$got" = "$want" ] || fail "items, $label: want $want, got: $got"
}
items_case "NUL at the end of the item" "$FOREIGN\u0000" feat/login "$FOREIGN"
items_case "NUL in the branch" "$REC_ITEM" 'feat/1\u00004-x' "$REC_ITEM" "$REC_BRANCH_ITEM"
items_case "NUL in the item" '1\u00004' "feat/$REC_NAME_ITEM-x" "$REC_BRANCH_ITEM" "$REC_NAME_ITEM"
# The same through the hook: a request of home whose record names another item with a NUL after it is not the run's.
readonly APP_NUL=57
printf '{"cr":"%s","item":"%s\\u0000","branch":"feat/login"}\n' "$(link_of app "$APP_NUL")" "$FOREIGN" >"$app/.git/agent-kit/requests/nul.json"
denies "a record's item with a NUL after it" "$app" "$HOME_RUN" "$(front "$APP_NUL")"
rm "$app/.git/agent-kit/requests/nul.json"

[ "$fails" -eq 0 ] && echo "merge-word-pairs: all tests pass"
end_suite "$fails"
