#!/usr/bin/env bash
# kit/bin/host/open-request: opens an item's change request through the adapter's `code_host.open_item`, records it and says what
# still blocks the merge. Every project is a fixture repository with a bare origin. The adapter's open_item is a fake script that
# logs its calls and its stdin and pushes the branch like the real one; the code host is a driver script answering from files
# (as in tests/delivery/auto-land.test.sh). A fake `osascript` is first on PATH for the whole file, so no run can show a real
# notification. Hosts, links, sessions and times are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly EXIT_FAILED=1
readonly ITEM=7
readonly SLICE=7.1
readonly OTHER_ITEM=9
readonly BR_DEFAULT=feat/7-thing
readonly BR_NOID=feat/thing
readonly BR_PART=docs/7-plan-thing
readonly TITLE_PART="docs: plan the thing"
readonly DEV=develop
readonly CR1=https://host.test/cr/1
readonly TITLE_BARE="feat: add thing"
readonly TITLE_SUFFIXED="feat: add thing (#7)"
readonly T_CREATED=2026-12-01T09:00:00Z
readonly T_HEAD=2026-12-01T10:00:00Z
readonly AFTER_MINUTES=60
readonly SECONDS_LATER=7200   # past the quiet time
readonly POLL_RUNS=4          # the first read and three more
readonly NO_WAIT=0            # AGENT_KIT_OPEN_REQUEST_POLL: the seconds between two reads of an unknown merge state
readonly ALWAYS_UNKNOWN=99
readonly ONCE_UNKNOWN=1
readonly TWO_READS=2          # one unknown answer, then the real one
readonly SECOND_CALL=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR AGENT_KIT_CHECK_LOCK AGENT_KIT_AUTO_LAND_NOW
OR="$src/kit/bin/host/open-request"
AL="$src/kit/bin/landing/auto-land"
CR="$src/kit/bin/host/cr-record"
LM="$src/kit/bin/landing/landing-message"
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt"
export AGENT_KIT_AUTO_LAND_LOG="$tmp/auto-land.jsonl"
export AGENT_KIT_AUTO_LAND_LOCK_DIR="$tmp/lock"
export AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/check-lock"
export AGENT_KIT_OPEN_REQUEST_POLL="$NO_WAIT"
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
[ -x "$OR" ] || { echo "  open-request: $OR is missing or not executable"; exit 1; }

# The machine's tools that must never run for real: a timer that is loaded (so --applies can say `applies`) and a notifier.
fakebin="$tmp/fakebin"; mkdir -p "$fakebin"
printf '#!/usr/bin/env bash\n[ -e "%s/loaded" ]\n' "$fakebin" >"$fakebin/launchctl"
printf '#!/usr/bin/env bash\necho "%s/program"\n' "$fakebin" >"$fakebin/plutil"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/osascript.log"\n' "$tmp" >"$fakebin/osascript"
chmod +x "$fakebin/launchctl" "$fakebin/plutil" "$fakebin/osascript"
: >"$fakebin/program"; : >"$fakebin/loaded"
export AGENT_KIT_LAUNCH_AGENTS_DIR="$tmp/agents"; mkdir -p "$AGENT_KIT_LAUNCH_AGENTS_DIR"
: >"$AGENT_KIT_LAUNCH_AGENTS_DIR/local.agent-kit.auto-land.plist"
export PATH="$fakebin:$PATH"

# The project's code host: answers from <git dir>/fix, logs each call; `merge` makes one squash commit on the bare origin.
# `unknown-left` N makes the next N snapshots say the merge state is unknown.
cat >"$tmp/driver.sh" <<'DRIVER_EOF'
#!/usr/bin/env bash
fix="$(git rev-parse --path-format=absolute --git-common-dir)/fix"
{ printf '%s\t' "$@" | tr '\n' '|'; echo; } >>"$fix/calls.log"
cmd="$1"; shift
case "$cmd" in
  info) cat "$fix/info.json" ;;
  list) cat "$fix/list" ;;
  find)   # nothing open unless a test says so in `found`; `find-exit` holds the exit code of a host that cannot say
    [ ! -e "$fix/find-exit" ] || exit "$(cat "$fix/find-exit")"
    cat "$fix/found" 2>/dev/null; exit 0 ;;
  snapshot)
    n="${1##*/}"
    if [ -s "$fix/unknown-left" ] && [ "$(cat "$fix/unknown-left")" -gt 0 ]; then
      echo $(( $(cat "$fix/unknown-left") - 1 )) >"$fix/unknown-left"
      jq '.merge = "unknown"' "$fix/snap-$n.json"; exit 0
    fi
    cat "$fix/snap-$n.json" || exit 2 ;;
  merge)
    n="${1##*/}"; shift; msg=""
    while [ $# -gt 0 ]; do case "$1" in --message) msg="$2"; shift 2 ;; *) shift ;; esac; done
    snapf="$fix/snap-$n.json"; head="$(jq -r .head "$snapf")"; title="$(jq -r .title "$snapf")"
    o="$(git remote get-url origin)"
    export GIT_AUTHOR_NAME=h GIT_AUTHOR_EMAIL=h@example.com GIT_COMMITTER_NAME=h GIT_COMMITTER_EMAIL=h@example.com
    new="$(printf '%s\n\n%s\n' "$title" "$msg" | git --git-dir="$o" commit-tree "$(git --git-dir="$o" rev-parse "$head^{tree}")" -p "$(git --git-dir="$o" rev-parse refs/heads/develop)")"
    git --git-dir="$o" update-ref refs/heads/develop "$new"
    jq --arg c "$new" '.state = "merged" | .merge_commit = $c' "$snapf" >"$snapf.t" && mv "$snapf.t" "$snapf"
    echo "merged $new" ;;
  *) exit 3 ;;
esac
DRIVER_EOF

# The adapter's open_item: logs the call (folder, branch) and its stdin, pushes the branch, prints what $fix/open-mode says.
#   link (default): `text: written`, then the link   nowrite: the link only   none: `none (<reason>)`
#   nolink: a line that is no link   fail: a message on stderr and exit 1, nothing pushed
cat >"$tmp/open.sh" <<'OPEN_EOF'
#!/bin/sh
fix="$(git rev-parse --path-format=absolute --git-common-dir)/fix"
n=1; [ ! -f "$fix/open-calls" ] || n=$(( $(wc -l <"$fix/open-calls") + 1 ))
printf '%s\t%s\n' "$(pwd -P)" "$(git branch --show-current)" >>"$fix/open-calls"
cat >"$fix/open-stdin.$n"
mode=link; [ ! -f "$fix/open-mode" ] || mode="$(cat "$fix/open-mode")"
case "$mode" in
  fail) echo "host refused to open" >&2; exit 1 ;;
  none) echo "none (this host has no change requests)"; exit 0 ;;
  nolink) echo "nothing to report"; exit 0 ;;
esac
git push -q origin HEAD || exit 1
[ "$mode" = nowrite ] || echo "text: written"
cat "$fix/link"
OPEN_EOF

# mkproj NAME [ADAPTER-FILTER] [BRANCH]: a project with origin, a develop branch, a branch (default feat/7-thing) with one commit
# in its own worktree, not pushed, the fake driver and adapter, and a green request 1 on the branch. Sets P (main folder),
# O (origin), FIX, W (the branch's worktree), HEAD_SHA, BR. The filter is a jq filter applied to the adapter before it is committed.
mkproj() {
  P="$tmp/$1"; O="$tmp/$1-origin.git"; FIX="$P/.git/fix"; W="$tmp/$1-wt"; BR="${3:-$BR_DEFAULT}"; mkdir -p "$FIX"
  git init -q --bare -b main "$O"
  git init -q -b main "$P"
  git -C "$P" config user.email t@example.com; git -C "$P" config user.name t; git -C "$P" config commit.gpgsign false
  git -C "$P" remote add origin "$O"
  git -C "$P" commit -q --allow-empty -m "chore: start"
  git -C "$P" checkout -q -b "$DEV"
  jq -n --argjson after "$AFTER_MINUTES" --arg driver "bash $tmp/driver.sh" --arg open "sh $tmp/open.sh" \
    --arg check "echo CHECK_OUTPUT; echo ran >>$tmp/$1-check.log; true" --arg log "$tmp/$1-moments.log" '
    {environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, auto_merge: {after_minutes: $after}, check: $check,
     code_host: {driver: $driver, open_item: $open}, tracker: {writes: "auto", moments: {"planning-started": null, "spec-approved": null,
       "build-started": null, "build-finished": null, landed: ("echo moment <N> >> " + $log), "release-checked": null, released: null,
       "sent-back": null}}}' | jq "${2:-.}" >"$P/agent-kit.json"
  git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "chore: adapter"
  git -C "$P" push -q origin main "$DEV"
  git -C "$P" worktree add -q -b "$BR" "$W" "$DEV"
  echo thing >"$W/thing.txt"; git -C "$W" add thing.txt; git -C "$W" commit -q -m "feat: add thing"
  HEAD_SHA="$(git -C "$W" rev-parse HEAD)"
  echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["merge","squash"],"closes":null}' >"$FIX/info.json"
  echo "$CR1" >"$FIX/list"; echo "$CR1" >"$FIX/link"
  snap 1
  printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
  rm -f "$AGENT_KIT_AUTO_LAND_LOG" "$AGENT_KIT_OUTCOME_LOG"
}
# snap N [FILTER]: the snapshot of request N: green, open, clean, on the branch; FILTER is a jq filter over it.
snap() {
  jq -n --arg url "https://host.test/cr/$1" --arg head "$HEAD_SHA" --arg br "$BR" --arg hd "$T_HEAD" --arg cr "$T_CREATED" --arg title "$TITLE_SUFFIXED" '
    {url: $url, state: "open", draft: false, title: $title, body: "## Why\n\nThings were missing.\n\n## What changes\n\nAdds thing.",
     base: "develop", branch: $br, head: $head, head_date: $hd, labels: [], created: $cr, merge: "clean", decision: "none",
     queued: false, merge_commit: null, viewer: "v",
     checks: [{id: "1", name: "ci", required: true, url: "u", started: $cr, bucket: "pass"}],
     talk: [], head_marks: [], unresolved: []}' | jq "${2:-.}" >"$FIX/snap-$1.json"
}

# The request's text, as a session hands it on stdin: a title, a blank line, a description with things a shell would expand.
readonly TEXT_ORIG="$tmp/text.md"
TEXT_FILE="$TEXT_ORIG"
cat >"$TEXT_ORIG" <<'TEXT_EOF'
feat: add thing

## Why

Things were missing, see `$(echo no)` and "quotes" and a \ backslash.

## What changes

- Adds thing.

Reviewed-by: Someone
TEXT_EOF
text_with_title() { { printf '%s\n' "$1"; sed '1d' "$TEXT_ORIG"; }; }   # the text with another first line

# orun DIR ARGS...: open-request run in DIR with stdin from $TEXT_FILE; sets out (stdout), err (stderr) and rc. The check is
# left out (the array CHECK_OPT) except where a section turns it on: running it for every case would make the file slow.
CHECK_OPT=(--no-check)
orun() {
  local d="$1"; shift
  (cd "$d" && "$OR" ${CHECK_OPT[@]+"${CHECK_OPT[@]}"} "$@" <"$TEXT_FILE" >"$tmp/out.txt" 2>"$tmp/err.txt"); rc=$?
  out="$(<"$tmp/out.txt")"; err="$(<"$tmp/err.txt")"
}
n_lines() { printf '%s\n' "$1" | awk 'END { print NR }'; }
open_calls() { if [ -f "$FIX/open-calls" ]; then wc -l <"$FIX/open-calls" | tr -d ' '; else echo 0; fi; }
snapshot_calls() { /usr/bin/grep -c '^snapshot' "$FIX/calls.log" 2>/dev/null; true; }
merge_calls() { /usr/bin/grep -c '^merge' "$FIX/calls.log" 2>/dev/null; true; }
check_runs() { if [ -f "$tmp/$1-check.log" ]; then wc -l <"$tmp/$1-check.log" | tr -d ' '; else echo 0; fi; }
on_origin() { git --git-dir="$O" rev-parse --verify --quiet "refs/heads/$BR" >/dev/null; }
record_of() { (cd "$P" && "$CR" show "$BR" 2>/dev/null); }
stdin_of() { cat "$FIX/open-stdin.$1"; }
dev_tip() { git --git-dir="$O" rev-parse "refs/heads/$DEV"; }
# nothing_done LABEL: the adapter was not called, nothing was pushed or recorded, and no request was decided.
nothing_done() {
  eq "$1: the adapter was not called" 0 "$(open_calls)"
  if on_origin; then echo "  $1: the branch was pushed"; fails=$((fails+1)); fi
  [ -z "$(record_of)" ] || { echo "  $1: a request record was written"; fails=$((fails+1)); }
  lacks "$1: no decision line" "merge:" "$out"
}
# refused LABEL RC: a refusal that stops the run before anything is opened, with one line on stderr.
refused() {
  check "$1: exit" "$2" "$rc"
  [ -n "$err" ] || { echo "  $1: nothing on stderr"; fails=$((fails+1)); }
  eq "$1: one line on stderr" 1 "$(n_lines "$err")"
  nothing_done "$1"
}

# --- the header is the help text ------------------------------------------------------------------------------------------------
mkproj help
orun "$W" --help; check "--help: exit" 0 "$rc"; contains "--help: usage" "--no-check" "$out"

# --- step 1: refusals, nothing pushed -------------------------------------------------------------------------------------------
mkproj refuse
orun "$W" --bogus; refused "unknown argument" "$EXIT_USAGE"
orun "$W" --item; refused "--item with no value" "$EXIT_USAGE"
orun "$W" --item 'a b'; refused "--item that is no item id" "$EXIT_USAGE"
TEXT_FILE=/dev/null orun "$W"; refused "empty stdin" "$EXIT_USAGE"
mkdir "$tmp/plain"
orun "$tmp/plain"; check "not a git worktree: exit" "$EXIT_USAGE" "$rc"; [ -n "$err" ] || { echo "  not a git worktree: nothing on stderr"; fails=$((fails+1)); }
orun "$P"; check "the dev branch: exit" "$EXIT_USAGE" "$rc"; [ -n "$err" ] || { echo "  the dev branch: nothing on stderr"; fails=$((fails+1)); }
eq "the dev branch: one line" 1 "$(n_lines "$err")"
eq "the dev branch: nothing opened" 0 "$(open_calls)"
git -C "$P" worktree add -q "$tmp/refuse-main-wt" main
orun "$tmp/refuse-main-wt"; check "the production branch: exit" "$EXIT_USAGE" "$rc"; eq "the production branch: one line" 1 "$(n_lines "$err")"
eq "the production branch: nothing opened" 0 "$(open_calls)"
git -C "$W" checkout -q --detach
orun "$W"; refused "detached HEAD" "$EXIT_USAGE"
git -C "$W" checkout -q "$BR"
nb="$tmp/nojq"; nojq_bin "$nb"
out="$(cd "$W" && PATH="$nb" /bin/bash "$OR" <"$TEXT_FILE" 2>"$tmp/err.txt")"; rc=$?; err="$(<"$tmp/err.txt")"
refused "no jq" "$EXIT_USAGE"
mkproj noadapter 'del(.code_host.open_item)'
orun "$W"; refused "no code_host.open_item in the adapter" "$EXIT_USAGE"
mkproj noadapter2 'del(.code_host)'
orun "$W"; refused "no code_host in the adapter" "$EXIT_USAGE"

# --- step 2: the origin and the item --------------------------------------------------------------------------------------------
# Made another way: the item comes from the branch name only.
mkproj other
orun "$W"; check "other: exit" 0 "$rc"
eq "other: origin" other "$(record_of | jq -r .origin)"
eq "other: item" "$ITEM" "$(record_of | jq -r .item)"
eq "other: branch" "$BR" "$(record_of | jq -r .branch)"
eq "other: cr" "$CR1" "$(record_of | jq -r .cr)"
on_origin || { echo "  other: the adapter did not push the branch"; fails=$((fails+1)); }
eq "other: --item with the branch's id and a leading #" "$ITEM" "$(orun "$W" --item "#$ITEM"; record_of | jq -r .item)"
mkproj otheritem
orun "$W" --item "$OTHER_ITEM"; refused "other: --item names another id than the branch" "$EXIT_USAGE"
contains "other: the line says what to name the branch" "/$OTHER_ITEM-" "$err"
mkproj noid '.' "$BR_NOID"
orun "$W"; refused "other: a branch with no id" "$EXIT_USAGE"
contains "other: no id: the line gives the name form" "<slug>" "$err"
orun "$W" --item "$ITEM"; refused "other: --item on a branch with no id" "$EXIT_USAGE"
contains "other: --item, no id: the line says what to name it" "/$ITEM-" "$err"
# The workflow: --workflow, a request record that says so, or a handoff folder that names the branch.
mkproj flow
orun "$W" --workflow; check "workflow: exit" 0 "$rc"
eq "workflow: origin" workflow "$(record_of | jq -r .origin)"
eq "workflow: the item from the branch name" "$ITEM" "$(record_of | jq -r .item)"
orun "$W"; check "workflow: a second run, no flag" 0 "$rc"
eq "workflow: the record keeps its origin" workflow "$(record_of | jq -r .origin)"
mkproj flowitem '.' "$BR_NOID"
orun "$W" --workflow; refused "workflow: no item from the branch or --item" "$EXIT_USAGE"
orun "$W" --workflow --item "$ITEM"; check "workflow: --item on a branch with no id" 0 "$rc"
eq "workflow: the item from --item" "$ITEM" "$(record_of | jq -r .item)"
mkproj flowother
orun "$W" --workflow --item "$OTHER_ITEM"; check "workflow: --item names another id than the branch" 0 "$rc"
eq "workflow: that item is recorded" "$OTHER_ITEM" "$(record_of | jq -r .item)"
mkproj flowhand
mkdir -p "$P/private/features/$ITEM-thing"
printf 'Integration branch: %s\n' "$BR" >"$P/private/features/$ITEM-thing/playtest-handoff.md"
orun "$W"; check "workflow by handoff folder: exit" 0 "$rc"
eq "workflow by handoff folder: origin" workflow "$(record_of | jq -r .origin)"
mkproj flowslice
orun "$W" --workflow --item "$SLICE"; check "workflow, a slice: exit" 0 "$rc"
eq "workflow, a slice: the slice id is recorded" "$SLICE" "$(record_of | jq -r .item)"
eq "workflow, a slice: the title carries the parent's id" "$TITLE_SUFFIXED" "$(stdin_of 1 | head -n 1)"

# --- --part: a plan or a first step that does not finish its item -----------------------------------------------------------------
mkproj part '.' "$BR_PART"
TEXT_FILE="$tmp/text-part.md"; text_with_title "$TITLE_PART" >"$TEXT_FILE"
orun "$W" --part; check "--part: exit" 0 "$rc"
eq "--part: the title as it is, no task id" "$TITLE_PART" "$(stdin_of 1 | head -n 1)"
eq "--part: the description is unchanged" "$({ printf '%s\n' "$TITLE_PART"; sed '1d' "$TEXT_FILE"; })" "$(stdin_of 1)"
eq "--part: the record says part" true "$(record_of | jq -r .part)"
eq "--part: origin other" other "$(record_of | jq -r .origin)"
eq "--part: the item from the branch name" "$ITEM" "$(record_of | jq -r .item)"
orun "$W"; eq "no --part on a second run: the record says not part" false "$(record_of | jq -r .part)"
eq "no --part: the title gets its task id" "$TITLE_PART (#$ITEM)" "$(stdin_of "$SECOND_CALL" | head -n 1)"
# A docs request needs --part, in a project that shares its feature docs. Prose that starts with the same words is only prose.
mkproj docsprose '.feature_docs = "shared"' "$BR_PART"
TEXT_FILE="$tmp/text-prose.md"; { text_with_title "$TITLE_PART"; printf 'Feature: dark mode for settings.\nCleanup: removed old code\n'; } >"$TEXT_FILE"
orun "$W"; check "prose: exit" 0 "$rc"
mkproj docspart '.feature_docs = "shared"' "$BR_PART"
TEXT_FILE="$tmp/text-docs.md"; { text_with_title "$TITLE_PART"; printf 'Feature: %s\nSpec: docs/features/%s-thing/spec.md\n' "$ITEM" "$ITEM"; } >"$TEXT_FILE"
orun "$W"; refused "a docs request without --part" "$EXIT_USAGE"
orun "$W" --part; check "a docs request with --part" 0 "$rc"
# However many spaces follow the colon, the landing check takes it for a docs request, so this does too.
mkproj docsspaces '.feature_docs = "shared"' "$BR_PART"
{ text_with_title "$TITLE_PART"; printf 'Feature: %s\nSpec:  docs/features/%s-thing/spec.md\n' "$ITEM" "$ITEM"; } >"$TEXT_FILE"
orun "$W"; refused "a docs request with two spaces, without --part" "$EXIT_USAGE"
readonly DOCS_REQUEST=81 DOCS_COMMIT=0123456789012345678901234567890123456789
mkproj docsclean '.feature_docs = "shared"' "$BR_PART"
{ text_with_title "$TITLE_PART"; printf 'Cleanup:  %s %s %s\n' "$ITEM" "$DOCS_REQUEST" "$DOCS_COMMIT"; } >"$TEXT_FILE"
orun "$W"; refused "a cleanup with two spaces, without --part" "$EXIT_USAGE"
mkproj partflow '.' "$BR_PART"
orun "$W" --part --workflow; refused "--part with --workflow" "$EXIT_USAGE"
mkproj partsign '.' "$BR_PART"
mkdir -p "$P/private/features/$ITEM-thing"
printf 'Integration branch: %s\n' "$BR" >"$P/private/features/$ITEM-thing/playtest-handoff.md"
orun "$W" --part; refused "--part on a branch with a sign of the flow" "$EXIT_USAGE"
mkproj partsuffix '.' "$BR_PART"
TEXT_FILE="$tmp/text-part-suffix.md"; text_with_title "$TITLE_PART (#$ITEM)" >"$TEXT_FILE"
orun "$W" --part; check "--part: a title with the task id" "$EXIT_FAILED" "$rc"; nothing_done "--part with a suffixed title"
mkproj partrefs '.' "$BR_PART"
TEXT_FILE="$tmp/text-part-refs.md"; { text_with_title "$TITLE_PART"; printf 'Refs: #%s\n' "$ITEM"; } >"$TEXT_FILE"
orun "$W" --part; check "--part: a Refs trailer" "$EXIT_FAILED" "$rc"; nothing_done "--part with a Refs trailer"
TEXT_FILE="$TEXT_ORIG"

# --- step 3: the text -----------------------------------------------------------------------------------------------------------
mkproj text
orun "$W"; check "text: exit" 0 "$rc"
eq "text: the title gets the task id" "$TITLE_SUFFIXED" "$(stdin_of 1 | head -n 1)"
eq "text: title plus the description, unchanged" "$({ printf '%s\n' "$TITLE_SUFFIXED"; sed '1d' "$TEXT_FILE"; })" "$(stdin_of 1)"
mkproj suffixed
TEXT_FILE="$tmp/text-suffixed.md"; text_with_title "$TITLE_SUFFIXED" >"$TEXT_FILE"
orun "$W"; check "a title with the suffix: exit" 0 "$rc"
eq "a title with the suffix keeps one" "$TITLE_SUFFIXED" "$(stdin_of 1 | head -n 1)"
eq "a title with the suffix: the description is unchanged" "$(cat "$TEXT_FILE")" "$(stdin_of 1)"
mkproj key '.' feat/ENG-42-thing
TEXT_FILE="$tmp/text-key.md"; text_with_title "$TITLE_BARE" >"$TEXT_FILE"
orun "$W"; check "a tracker key: exit" 0 "$rc"
eq "a tracker key: the suffix" "$TITLE_BARE (ENG-42)" "$(stdin_of 1 | head -n 1)"
eq "a tracker key: the record" ENG-42 "$(record_of | jq -r .item)"
mkproj notitle
TEXT_FILE="$tmp/text-bad.md"; text_with_title "Add thing" >"$TEXT_FILE"
orun "$W"; check "no Conventional Commits title: exit" "$EXIT_FAILED" "$rc"
[ -n "$err" ] || { echo "  no Conventional Commits title: nothing on stderr"; fails=$((fails+1)); }
contains "no Conventional Commits title: the line is landing-message's" "Conventional Commits" "$err"
nothing_done "no Conventional Commits title"
TEXT_FILE="$tmp/text-nobody.md"; printf '%s\n' "$TITLE_BARE" >"$TEXT_FILE"
orun "$W"; check "no description: exit" "$EXIT_FAILED" "$rc"
[ -n "$err" ] || { echo "  no description: nothing on stderr"; fails=$((fails+1)); }
nothing_done "no description"
TEXT_FILE="$TEXT_ORIG"

CHECK_OPT=()
# --- step 4: the check ----------------------------------------------------------------------------------------------------------
mkproj check
orun "$W"; check "check: exit" 0 "$rc"
eq "check: it ran once" 1 "$(check_runs check)"
contains "check: its output goes to stderr" CHECK_OUTPUT "$err"
lacks "check: its output stays off stdout" CHECK_OUTPUT "$out"
orun "$W"; eq "check: a second run on the same commit asks for no new run" 1 "$(check_runs check)"
mkproj nocheck
orun "$W" --no-check; check "--no-check: exit" 0 "$rc"
eq "--no-check: the check did not run" 0 "$(check_runs nocheck)"
eq "--no-check: the request was opened" 1 "$(open_calls)"
eq "--no-check: it is recorded" "$CR1" "$(record_of | jq -r .cr)"
mkproj redcheck ".check = \"echo CHECK_RED; false\""
orun "$W"; check "a red check: exit" "$EXIT_FAILED" "$rc"
contains "a red check: its output is on stderr" CHECK_RED "$err"
nothing_done "a red check"
mkproj dirty
echo stray >"$W/stray.txt"
orun "$W"; check "an untracked file: exit is check-commit's" "$EXIT_USAGE" "$rc"
nothing_done "an untracked file"
mkproj nokey 'del(.check)'
orun "$W"; check "no check key: exit" 0 "$rc"
[ -n "$err" ] || { echo "  no check key: no line on stderr"; fails=$((fails+1)); }
contains "no check key: the line names the check" check "$err"
eq "no check key: the request was opened" 1 "$(open_calls)"

CHECK_OPT=(--no-check)
# --- step 5: the adapter --------------------------------------------------------------------------------------------------------
mkproj adapter
mkdir -p "$W/sub"
orun "$W/sub"; check "adapter: exit" 0 "$rc"
eq "adapter: run in the worktree's top folder" "$W" "$(cut -f1 "$FIX/open-calls")"
eq "adapter: on the item's branch" "$BR" "$(cut -f2 "$FIX/open-calls")"
contains "adapter: its link is passed through" "$CR1" "$out"
contains "adapter: text: written is passed through" "text: written" "$out"
lacks "adapter: written text, no warning" "ignored" "$err"
echo nowrite >"$FIX/open-mode"
orun "$W"; check "a link without text: written: exit" 0 "$rc"
contains "a link without text: written: stderr says the adapter ignored the text" "ignored" "$err"
contains "a link without text: written: the title to set by hand" "$TITLE_SUFFIXED" "$err"
eq "a link without text: written: still recorded" "$CR1" "$(record_of | jq -r .cr)"
mkproj none
echo none >"$FIX/open-mode"
orun "$W"; check "none (reason): exit" 0 "$rc"
contains "none (reason): printed" "none (this host has no change requests)" "$out"
[ -z "$(record_of)" ] || { echo "  none (reason): a record was written"; fails=$((fails+1)); }
lacks "none (reason): no decision line" "merge:" "$out"
lacks "none (reason): no applies line" "applies" "$out"
# the one host call is the look for an open request before the adapter; auto-land would add info, list and snapshot
eq "none (reason): auto-land was not asked" "$(printf 'find\t%s\t' "$BR")" "$(cat "$FIX/calls.log" 2>/dev/null)"
mkproj nolink
echo nolink >"$FIX/open-mode"
orun "$W"; check "no link: exit" 0 "$rc"
[ -z "$(record_of)" ] || { echo "  no link: a record was written"; fails=$((fails+1)); }
lacks "no link: no decision line" "merge:" "$out"
mkproj adapterfail
echo fail >"$FIX/open-mode"
orun "$W"; check "the adapter fails: exit" "$EXIT_FAILED" "$rc"
[ -z "$(record_of)" ] || { echo "  the adapter fails: a record was written"; fails=$((fails+1)); }
lacks "the adapter fails: no decision line" "merge:" "$out"

# --- step 6: the record ---------------------------------------------------------------------------------------------------------
mkproj recfail
: >"$P/.git/agent-kit"   # a file where the state folder should be: cr-record cannot write
orun "$W" --no-check; check "the record cannot be written: exit" "$EXIT_FAILED" "$rc"
[ -n "$err" ] || { echo "  the record cannot be written: nothing on stderr"; fails=$((fails+1)); }

# --- step 7: what still blocks --------------------------------------------------------------------------------------------------
mkproj blocks
orun "$W"; check "decision: exit" 0 "$rc"
contains "decision: the applies line" "applies: into $DEV after $AFTER_MINUTES quiet minutes" "$out"
contains "decision: the quiet time blocks" "merge: waits: quiet time not over" "$out"
eq "decision: the applies line comes first" "applies" "$(printf '%s\n' "$out" | /usr/bin/grep -n -e '^applies' -e '^merge:' | head -n 1 | cut -d: -f2)"
lacks "decision: the project name is left out" "blocks" "$(printf '%s\n' "$out" | /usr/bin/grep '^merge:')"
lacks "decision: the link is left out" "$CR1" "$(printf '%s\n' "$out" | /usr/bin/grep '^merge:')"
eq "decision: nothing merged" 0 "$(merge_calls)"
[ ! -e "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  decision: a pending row was written"; fails=$((fails+1)); }
mkproj ready
AGENT_KIT_AUTO_LAND_NOW=$(( $(date +%s) + SECONDS_LATER )) orun "$W"; check "ready: exit" 0 "$rc"
contains "ready: the decision" "merge: would merge" "$out"
eq "ready: nothing merged" 0 "$(merge_calls)"
mkproj unlisted
: >"$AGENT_KIT_AUTO_LAND_PROJECTS"
orun "$W"; check "not listed: exit" 0 "$rc"
contains "not listed: the applies line says so" "not set up: the project is not on the auto-land list" "$out"
mkproj redci
snap 1 '.checks[0].bucket = "fail"'
orun "$W"; check "a red check on the host: exit" 0 "$rc"; contains "a red check on the host: the decision" "merge: waits: red check ci" "$out"
mkproj flowblock
orun "$W" --workflow; check "a workflow request: exit" 0 "$rc"
contains "a workflow request with no handoff folder: the decision" "handoff folder" "$out"
mkproj taking '.auto_merge = false'
orun "$W"; check "the project takes no part: exit" 0 "$rc"
contains "the project takes no part: the applies line" "does not apply: auto_merge is false" "$out"
contains "the project takes no part: no decision is known" "merge: not known (" "$out"
contains "the project takes no part: the first line of auto-land's output" "skipped: auto_merge is false" "$out"
# an unknown merge state: the host is still computing; read again up to three times
mkproj unknown
echo "$ALWAYS_UNKNOWN" >"$FIX/unknown-left"
orun "$W"; check "unknown merge state: exit" 0 "$rc"
contains "unknown merge state: the decision" "merge: waits: merge state unknown" "$out"
eq "unknown merge state: one decision line" 1 "$(printf '%s\n' "$out" | /usr/bin/grep -c '^merge:')"
eq "unknown merge state: read $POLL_RUNS times, no more" "$POLL_RUNS" "$(snapshot_calls)"
mkproj clears
echo "$ONCE_UNKNOWN" >"$FIX/unknown-left"
orun "$W"; check "unknown that clears: exit" 0 "$rc"
contains "unknown that clears: the real decision" "merge: waits: quiet time not over" "$out"
lacks "unknown that clears: no unknown line" "merge state unknown" "$out"
eq "unknown that clears: two reads" "$TWO_READS" "$(snapshot_calls)"
mkproj settled
orun "$W"; eq "a known state is read once" 1 "$(snapshot_calls)"

# --- a second run on an open request: text, record and answer are updated ------------------------------------------------------
mkproj again
orun "$W" --workflow; check "first run: exit" 0 "$rc"
first_opened="$(record_of | jq -r .opened)"
TEXT_FILE="$tmp/text-again.md"; { printf '%s\n' "$TITLE_BARE"; printf '\n## Why\n\nA better reason.\n\n## What changes\n\n- Adds thing, differently.\n'; } >"$TEXT_FILE"
orun "$W"; check "second run: exit" 0 "$rc"
eq "second run: the adapter was called again" "$SECOND_CALL" "$(open_calls)"
eq "second run: the new text went on" "$({ printf '%s\n' "$TITLE_SUFFIXED"; sed '1d' "$TEXT_FILE"; })" "$(stdin_of "$SECOND_CALL")"
eq "second run: still one record, the first opening kept" "$first_opened" "$(record_of | jq -r .opened)"
eq "second run: the workflow origin stays" workflow "$(record_of | jq -r .origin)"
contains "second run: the answer is printed again" "merge:" "$out"
TEXT_FILE="$TEXT_ORIG"

CHECK_OPT=()
# --- end to end: open-request, then auto-land merges it with no other step ------------------------------------------------------
mkproj e2e
orun "$W"; check "e2e: open-request exit" 0 "$rc"
contains "e2e: it waits for the quiet time" "merge: waits: quiet time not over" "$out"
eq "e2e: open-request merged nothing" 0 "$(merge_calls)"
BEFORE="$(dev_tip)"
out="$(cd "$P" && AGENT_KIT_AUTO_LAND_NOW=$(( $(date +%s) + SECONDS_LATER )) "$AL" 2>&1)"; rc=$?
check "e2e: auto-land exit" 0 "$rc"
NEW="$(dev_tip)"
contains "e2e: auto-land merged the request" "e2e $CR1: merged" "$out"
eq "e2e: one new commit on the dev branch" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"
eq "e2e: the landing's subject" "$TITLE_SUFFIXED" "$(git --git-dir="$O" log -n 1 --format=%s "$NEW")"
(cd "$P" && "$LM" --check "$NEW" --item "$ITEM") >/dev/null 2>&1; check "e2e: landing-message --check" 0 $?
[ -z "$(record_of)" ] || { echo "  e2e: the record is still there after the merge"; fails=$((fails+1)); }
# A part of an item merges by itself, and the item does not look landed.
LR="$src/kit/bin/landing/landed-refs"
mkproj e2epart '.' "$BR_PART"
TEXT_FILE="$tmp/text-part.md"
orun "$W" --part; check "e2e part: open-request exit" 0 "$rc"
snap 1 ".title = \"$TITLE_PART\""
out="$(cd "$P" && AGENT_KIT_AUTO_LAND_NOW=$(( $(date +%s) + SECONDS_LATER )) "$AL" 2>&1)"; rc=$?
check "e2e part: auto-land exit" 0 "$rc"
contains "e2e part: auto-land merged the request" "e2epart $CR1: merged" "$out"
contains "e2e part: the result says part of the item" "(part of item $ITEM)" "$out"
eq "e2e part: the landing's subject has no task id" "$TITLE_PART" "$(git --git-dir="$O" log -n 1 --format=%s "$(dev_tip)")"
(cd "$P" && git fetch -q origin && "$LR" "$ITEM" "origin/$DEV") >/dev/null 2>&1; check "e2e part: landed-refs does not find the item" 1 $?
[ ! -e "$tmp/e2epart-moments.log" ] || { echo "  e2e part: a landed moment ran"; fails=$((fails+1)); }
TEXT_FILE="$TEXT_ORIG"
# A request the adapter opened alone, as before: no record, so the timer leaves it alone.
mkproj alone '.' "$BR_NOID"
(cd "$W" && sh "$tmp/open.sh" <"$TEXT_FILE" >/dev/null); check "alone: the adapter ran" 0 $?
[ -z "$(record_of)" ] || { echo "  alone: there is a record"; fails=$((fails+1)); }
out="$(cd "$P" && AGENT_KIT_AUTO_LAND_NOW=$(( $(date +%s) + SECONDS_LATER )) "$AL" 2>&1)"; rc=$?
check "alone: auto-land exit" 0 "$rc"
contains "alone: it waits" "waits: not opened by this machine's agents" "$out"
eq "alone: nothing merged" 0 "$(merge_calls)"
# The same request through open-request is refused unless it is named with its id.
orun "$W"; check "alone: open-request refuses the branch" "$EXIT_USAGE" "$rc"

# --- the record says this clone's agents opened the request ------------------------------------------------------------------
readonly NOT_OURS="waits: not opened by this machine's agents"
# GitHub and GitLab links, from the linked worktree: the record makes the timer merge the request.
for link in https://github.com/o/r/pull/12 https://gitlab.example.com/g/p/-/merge_requests/12; do
  name="shape-${link//[^a-z]/}"
  mkproj "$name"
  echo "$link" >"$FIX/link"; echo "$link" >"$FIX/list"; snap 1 ".url = \"$link\""; mv "$FIX/snap-1.json" "$FIX/snap-12.json"
  orun "$W"; check "$name: exit" 0 "$rc"
  eq "$name: the record names the request" "$link" "$(record_of | jq -r .cr)"
  out="$(cd "$P" && AGENT_KIT_AUTO_LAND_NOW=$(( $(date +%s) + SECONDS_LATER )) "$AL" --dry-run 2>&1)"
  contains "$name: the timer would merge it" "$link: would merge" "$out"
done
# Somebody else's request, open before this run: updating its text claims nothing.
mkproj theirs
echo "$CR1" >"$FIX/found"
orun "$W"; check "theirs: exit" 0 "$rc"
eq "theirs: the adapter still ran" 1 "$(open_calls)"
[ -z "$(record_of)" ] || { echo "  theirs: a record was written"; fails=$((fails+1)); }
contains "theirs: says why" "leaves it alone" "$err"
contains "theirs: the decision" "merge: $NOT_OURS" "$out"
# This clone's own request, open already: the second run updates its record.
mkproj mine
orun "$W"; echo "$CR1" >"$FIX/found"
orun "$W" --workflow; check "mine: exit" 0 "$rc"
eq "mine: the record is updated" workflow "$(record_of | jq -r .origin)"
lacks "mine: nothing about leaving it" "leaves it alone" "$err"
# The record of an earlier request on the branch does not claim the one that is open now.
mkproj stale
(cd "$P" && "$CR" add --branch "$BR" --origin other --cr https://host.test/cr/2 >/dev/null)
echo "$CR1" >"$FIX/found"
orun "$W"; eq "stale: the record is left as it is" https://host.test/cr/2 "$(record_of | jq -r .cr)"
contains "stale: the decision" "merge: $NOT_OURS" "$out"

# --- any doubt: no record is written, an existing one stays, and stderr says why in one line -----------------------------------
CHECK_OPT=(--no-check)
readonly FIND_FAILED=1        # a driver's exit when the host refused or failed
readonly FIND_NO_REQUESTS=3   # the plain-git driver's: this host has no change requests
readonly CR_ELSEWHERE=https://host.test/cr/2
readonly BROKEN='not json'
rec_path() { echo "$P/.git/agent-kit/requests/$BR.json"; }
break_record() { mkdir -p "$(dirname "$(rec_path)")"; echo "$BROKEN" >"$(rec_path)"; }
# unclaimed LABEL WHY: the run succeeded, the adapter's link came through, and stderr is one line that says WHY.
unclaimed() {
  check "$1: exit" 0 "$rc"
  contains "$1: the link is passed through" "$CR1" "$out"
  contains "$1: says why" "$2" "$err"
  contains "$1: says what follows" "leaves it alone" "$err"
  eq "$1: one line on stderr" 1 "$(n_lines "$err")"
}
for code in "$FIND_FAILED" "$FIND_NO_REQUESTS"; do
  mkproj "findfail$code"
  echo "$code" >"$FIX/find-exit"
  orun "$W"; unclaimed "find exit $code" "find failed"
  [ -z "$(record_of)" ] || { echo "  find exit $code: a record was written"; fails=$((fails+1)); }
done
mkproj findfailmine
orun "$W"; echo "$FIND_FAILED" >"$FIX/find-exit"
orun "$W" --workflow; check "find failed, our record: exit" 0 "$rc"
eq "find failed, our record: it is updated" workflow "$(record_of | jq -r .origin)"
lacks "find failed, our record: nothing about leaving it" "leaves it alone" "$err"
mkproj findfailstale
(cd "$P" && "$CR" add --branch "$BR" --origin other --cr "$CR_ELSEWHERE" >/dev/null)
echo "$FIND_FAILED" >"$FIX/find-exit"
orun "$W"; unclaimed "find failed, another request's record" "find failed"
eq "find failed, another request's record: left as it is" "$CR_ELSEWHERE" "$(record_of | jq -r .cr)"
mkproj brokenopen
break_record; echo "$CR1" >"$FIX/found"
orun "$W"; unclaimed "open before, unreadable record" "unreadable"
eq "open before, unreadable record: left as it is" "$BROKEN" "$(cat "$(rec_path)")"
mkproj brokenfail
break_record; echo "$FIND_FAILED" >"$FIX/find-exit"
orun "$W"; unclaimed "find failed, unreadable record" "unreadable"
eq "find failed, unreadable record: left as it is" "$BROKEN" "$(cat "$(rec_path)")"
mkproj brokennew
break_record
orun "$W"; check "nothing open, unreadable record: exit" 0 "$rc"
eq "nothing open, unreadable record: the request is ours" "$CR1" "$(record_of | jq -r .cr)"
mkproj theirsline
echo "$CR1" >"$FIX/found"
orun "$W"; unclaimed "open before, no record" "open before this run"

# --- no run showed a notification -----------------------------------------------------------------------------------------------
[ ! -e "$tmp/osascript.log" ] || { echo "  osascript was called: $(cat "$tmp/osascript.log")"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "open-request: all tests pass"
exit "$fails"
