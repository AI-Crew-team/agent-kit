#!/usr/bin/env bash
# kit/bin/landing/auto-land: the decision (which requests would merge, which wait and why), the merge, and what follows it. Every
# project is a fixture repository with a bare origin; its code host is a driver script answering from files and logging
# each call. Hosts, links, sessions and times are made up.
# This suite: the decision. The merge, the stuck notice, and parts, ownership and After lines are in tests/landing/.
# reads: kit/bin/checks/check-lock.pl kit/bin/gates/may-merge kit/bin/host/cr-record kit/bin/landing/landed-refs kit/bin/landing/landing-message kit/bin/stages/held kit/bin/stages/started kit/docs/new-machine.md tests/fixtures/shared-plan.md tests/fixtures/shared-spec.md
# shellcheck source=../setup/auto-land.sh
source "$(dirname "$0")/../setup/auto-land.sh"

# --- a request that is ready and quiet would merge ----------------------------------------------------------------------
mkproj ready
dry
check "ready, quiet: dry run" 0 "$rc"
eq "ready, quiet: the line" "ready $CR1: would merge" "$out"
eq "dry run merges nothing" 0 "$(merge_calls)"
[ ! -e "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  dry run: wrote a pending row"; fails=$((fails+1)); }
eq "dry run: the dev branch of origin did not move" "$(git -C "$P" rev-parse "$DEV")" "$(git --git-dir="$O" rev-parse "$DEV")"
last="$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG")"
eq "log: project" ready "$(jq -r .project <<<"$last")"
eq "log: cr" "$CR1" "$(jq -r .cr <<<"$last")"
eq "log: branch" "$BR" "$(jq -r .branch <<<"$last")"
eq "log: item" "$ITEM" "$(jq -r .item <<<"$last")"
eq "log: result" "would merge" "$(jq -r .result <<<"$last")"
for k in ts reason commit; do jq -e "has(\"$k\")" <<<"$last" >/dev/null || { echo "  log: no key $k"; fails=$((fails+1)); }; done
run --dry-run --project "$P"; check "--project" 0 "$rc"; eq "--project: the line" "ready $CR1: would merge" "$out"

# --- each condition alone -----------------------------------------------------------------------------------------------
decide "draft" '.draft = true' "waits: draft"
decide "closed" '.state = "closed"' "waits: not open"
decide "wait-for-owner waits" '.labels = ["wait-for-owner"]' "waits: label wait-for-owner"
decide "other labels do not wait" '.labels = ["bug"]' "would merge"
decide "changes requested" '.decision = "changes_requested"' "waits: changes requested"
decide "conflict" '.merge = "dirty"' "waits: conflict"
for w in behind blocked unknown unstable; do decide "merge $w" ".merge = \"$w\"" "waits: merge state $w"; done
decide "red check never merges" '.checks[0].bucket = "fail"' "waits: red check ci"
decide "pending check waits" '.checks[0].bucket = "pending"' "waits: pending check ci"
decide "one red among green" '.checks += [{name: "lint", bucket: "fail"}]' "waits: red check lint"
decide "queued by the host" '.queued = true' "waits: queued"
# a red check also stops --now
snap 1 '.checks[0].bucket = "fail"'; run --dry-run --now "$CR1"; check "red check with --now" 0 "$rc"; contains "red check with --now" "waits: red check ci" "$out"
# wait-for-owner: waits without --now, merges with it
snap 1 '.labels = ["wait-for-owner"]'
run --dry-run --now "$CR1"; check "wait-for-owner with --now" 0 "$rc"; contains "wait-for-owner with --now" "would merge" "$out"
dry; contains "wait-for-owner without --now" "waits: label wait-for-owner" "$out"

# --- no CI at all: a recorded local pass ----------------------------------------------------------------------------------
snap 1 '.checks = []'
dry; contains "no CI, no pass" "waits:" "$out"; contains "no CI, no pass names the check" "check-commit" "$out"
fixture_check="$(cd "$W" && "$src/kit/bin/checks/check-commit" "$HEAD_SHA" 2>&1)"; fixture_rc=$?
check "fixture check-commit pass" 0 "$fixture_rc"
[ "$fixture_rc" -eq 0 ] || echo "$fixture_check"
dry; contains "no CI, recorded pass" "would merge" "$out"
# Only evidence of a pass of the declared check counts: a bare marker, an expired pass and a pass of another check are no pass.
state_dir="$(git -C "$P" rev-parse --path-format=absolute --git-common-dir)/agent-kit"
marker="$state_dir/checks/$HEAD_SHA"
rm -rf "$tmp/pass.saved"; mkdir -p "$tmp/pass.saved"; cp -R "$state_dir/." "$tmp/pass.saved/"
rm -f "$state_dir/ledger.tsv"; date -u +%Y-%m-%dT%H:%M:%SZ >"$marker"
dry; contains "no CI, a bare marker is no pass" "check-commit" "$out"; lacks "no CI, a bare marker never merges" "would merge" "$out"
rm -f "$marker"; dry; contains "no CI, no marker and no ledger row" "check-commit" "$out"
rm -rf "$state_dir"; mkdir -p "$state_dir"; cp -R "$tmp/pass.saved/." "$state_dir/"
dry; contains "no CI, the recorded pass is back" "would merge" "$out"
AGENT_KIT_LEDGER_NOW=$(( $(date +%s) + PASS_MAX_AGE_SECS + 1 )) dry
contains "no CI, an expired pass waits" "check-commit" "$out"; lacks "no CI, an expired pass never merges" "would merge" "$out"
jq '.check = "true # another check"' "$P/agent-kit.json" >"$P/a.t" && mv "$P/a.t" "$P/agent-kit.json"
dry; contains "no CI, a pass of another check waits" "check-commit" "$out"; lacks "no CI, a pass of another check never merges" "would merge" "$out"
git -C "$P" checkout -q -- agent-kit.json
dry; contains "no CI, the declared check is back" "would merge" "$out"
git -C "$P" worktree list >/dev/null
jq 'del(.check)' "$P/agent-kit.json" >"$P/a.t" && mv "$P/a.t" "$P/agent-kit.json"
dry; contains "no CI, no check key in the adapter" "check-commit" "$out"
git -C "$P" checkout -q -- agent-kit.json

# --- the session ------------------------------------------------------------------------------------------------------------
snap 1; record other "$SESSION"
session "$(human 'go on' $T_OWNER_EARLY)" "$(say 'Shall I merge this now?')"
dry; contains "a question in text holds nothing" "would merge" "$out"
session "$(human 'go on' $T_OWNER_EARLY)" "$(ask)"
dry; contains "open question waits" "waits: the session asks the owner a question" "$out"
session "$(ask)" "$(human 'yes' $T_OWNER_ANSWER)"
dry; contains "answered question does not wait" "would merge" "$out"
session "$(say 'Shall I merge this now?')" "$(human 'yes' "$T_ACTIVE")"
dry; contains "an owner message restarts the hour" "waits: quiet time not over, minutes left: 30" "$out"
snap 1 '.talk = [{kind: "comment", who: "a", bot: false, at: "'"$T_ACTIVE_COMMENT"'", url: "u", body: "hm", thread: null}]'
session "$(say 'Done.')"
dry; contains "a human comment restarts the hour" "waits: quiet time not over, minutes left: 30" "$out"
snap 1 '.talk = [{kind: "comment", who: "bot", bot: true, at: "'"$T_BOT_COMMENT"'", url: "u", body: "report", thread: null}]'
dry; contains "a bot comment does not restart it" "would merge" "$out"
rm -f "$P/.git/agent-kit/requests/$BR.json"; record other

# --- quiet time --------------------------------------------------------------------------------------------------------------
snap 1
export AGENT_KIT_AUTO_LAND_NOW="$(( $(epoch "$T_HEAD") + MINUTES_SHORT * SECONDS_PER_MINUTE ))"
dry; contains "59 minutes after the head" "waits: quiet time not over, minutes left: 1" "$out"
run --dry-run --now "$CR1"; contains "--now skips the quiet time" "would merge" "$out"
export AGENT_KIT_AUTO_LAND_NOW="$(( $(epoch "$T_HEAD") + AFTER_MINUTES * SECONDS_PER_MINUTE ))"
dry; contains "60 minutes after the head" "would merge" "$out"
export AGENT_KIT_AUTO_LAND_NOW="$NOW_BASE"
jq --argjson m "$AFTER_LONG" '.auto_merge.after_minutes = $m' "$P/agent-kit.json" >"$P/a.t" && mv "$P/a.t" "$P/agent-kit.json"
dry; contains "after_minutes 120" "waits: quiet time not over, minutes left: 30" "$out"
git -C "$P" checkout -q -- agent-kit.json

# --- where the request came from -----------------------------------------------------------------------------------------------
record workflow
dry; contains "a workflow request with no handoff folder waits" "waits:" "$out"; contains "no folder: the reason says so" "handoff folder" "$out"
workflow_folder notready
dry; contains "a workflow request whose verdict refuses waits" "waits: playtest verdict" "$out"
workflow_folder
dry; contains "a workflow request with a passing record" "would merge" "$out"
printf '# Playtest\n\n## Only you can check\n\n- Log in with the real account | secret | tried a test account | enter the code from your phone\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$P/private/features/$ITEM-thing/playtest.md"
dry; contains "a ready item with an owner check waits" "waits: the owner has a check to do first" "$out"
printf '# Playtest\n\n## Only you can check:\n\n- Log in with the real account | secret | tried a test account | enter the code from your phone\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$P/private/features/$ITEM-thing/playtest.md"
dry; contains "an owner check under a heading that nearly matches still holds the request" "waits:" "$out"; lacks "a near heading does not merge" "would merge" "$out"
workflow_folder
rm -f "$P/private/features/$ITEM-thing/playtest.md"
dry; contains "a workflow request with no playtest.md waits" "waits: no playtest.md" "$out"
rm -f "$P/.git/agent-kit/requests/$BR.json"; record other
# the handoff names the branch: also the workflow, with its item from the folder name
workflow_folder
printf 'Integration branch: %s\n' "$BR" >"$P/private/features/$ITEM-thing/playtest-handoff.md"
printf 'Door: two-way (playtest, 2026-12-01)\n' >"$P/private/features/$ITEM-thing/item.md"
dry; contains "a handoff names the branch" "would merge" "$out"
rm -f "$P/private/features/$ITEM-thing/playtest.md"
dry; contains "handoff names the branch, no playtest.md" "waits: no playtest.md" "$out"
rm -r "${P:?}/private"
# another way: the item id comes from the branch name
dry; contains "made another way" "would merge" "$out"
git -C "$W" branch -q -m "$BR" "$BR_NOID"
record_for "$BR_NOID" "$CR1"
snap 1 ".branch = \"$BR_NOID\""
dry; contains "no item id in the branch name" "waits: no item id in the branch name" "$out"
git -C "$W" branch -q -m "$BR_NOID" "$BR"

# --- the message must compose ---------------------------------------------------------------------------------------------------
decide "a title that is no Conventional Commits header" '.title = "Add thing"' "waits: landing message"
decide "a Conventional Commits title without the task id suffix" '.title = "feat: add thing"' "waits: the request's title does not end with the task id"

# --- projects ------------------------------------------------------------------------------------------------------------------
# No auto_merge key: the hourly merge is off, like `false`, and no code host is called. `{}` turns it on, with 60 minutes.
readonly NO_KEY="no auto_merge key: the hourly merge is off"
mkproj nokey 'del(.auto_merge)'
dry; check "no auto_merge key" 0 "$rc"; eq "no auto_merge key: the line" "nokey: skipped: $NO_KEY" "$out"
run; check "no auto_merge key, a real run" 0 "$rc"; eq "no auto_merge key, a real run: the line" "nokey: skipped: $NO_KEY" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  no auto_merge key: the code host was called"; fails=$((fails+1)); }
run --now "$CR1"; check "--now with no auto_merge key" "$EXIT_USAGE" "$rc"; contains "--now with no auto_merge key says why" "$NO_KEY" "$out"
mkproj nullkey '.auto_merge = null'
dry; eq "auto_merge null: the line" "nullkey: skipped: $NO_KEY" "$out"
mkproj off '.auto_merge = false'
dry; check "auto_merge false" 0 "$rc"; eq "auto_merge false: the line" "off: skipped: auto_merge is false" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  auto_merge false: the code host was called"; fails=$((fails+1)); }
run --now "$CR1"; check "--now with auto_merge false" "$EXIT_USAGE" "$rc"
mkproj badkey '.auto_merge = {after_minutes: 0}'
dry; contains "after_minutes 0" "skipped:" "$out"
mkproj badkey2 '.auto_merge = "yes"'
dry; contains "auto_merge not an object" "skipped:" "$out"
mkproj defmin '.auto_merge = {}'
dry; contains "auto_merge {}: on" "would merge" "$out"
AGENT_KIT_AUTO_LAND_NOW=$(( $(epoch "$T_HEAD") + MINUTES_SHORT * SECONDS_PER_MINUTE )) dry
contains "after_minutes defaults to 60" "waits: quiet time not over, minutes left: 1" "$out"
run --now "$CR1"; check "--now with auto_merge {}" 0 "$rc"; contains "--now with auto_merge {}" "merged" "$out"
# the owner's typed merge ends the Playtest note of its session for the Lanify connector, also when the tracker's own moment cannot run
mkproj notes '.auto_merge = {} | .tracker.name = "Lanify" | .tracker.project = "DEM" | del(.tracker.moments)'
NOTE_FILE="$HOME/.config/lanify-connect/notes/$SESSION.json"; mkdir -p "${NOTE_FILE%/*}"; echo '{"/a": {"written": "0"}}' >"$HOME/.config/lanify-connect/setup.json"
printf '{"role": "Playtest", "task": "DEM-%s"}\n' "$ITEM" >"$NOTE_FILE"
CLAUDE_CODE_SESSION_ID="$SESSION" dry
eq "a dry run changes no note" '{"role": "Playtest", "task": "DEM-7"}' "$(cat "$NOTE_FILE")"
CLAUDE_CODE_SESSION_ID="$SESSION" run --now "$CR1"; contains "--now merges with no moments" "merged" "$out"
eq "--now ends the Playtest note" '{"role": "Playtest", "task": "DEM-7", "end": "SUCCEEDED"}' "$(cat "$NOTE_FILE")"
mkproj notes2 '.auto_merge = {} | .tracker.name = "Lanify" | .tracker.project = "DEM" | del(.tracker.moments)'
printf '{"role": "Playtest", "task": "DEM-%s"}\n' "$ITEM" >"$NOTE_FILE"
CLAUDE_CODE_SESSION_ID="$SESSION" run; eq "a run of the timer ends no note" '{"role": "Playtest", "task": "DEM-7"}' "$(cat "$NOTE_FILE")"
# an ordinary chat that opened a thread for the item holds only a leave: its typed merge of that item ends nothing
mkproj notes3 '.auto_merge = {} | .tracker.name = "Lanify" | .tracker.project = "DEM" | del(.tracker.moments)'
printf '{"leave": "DEM-%s"}\n' "$ITEM" >"$NOTE_FILE"
CLAUDE_CODE_SESSION_ID="$SESSION" run --now "$CR1"; contains "--now merges beside a leave" "merged" "$out"
eq "--now after a launch for the item writes no end" '{"leave": "DEM-7"}' "$(cat "$NOTE_FILE")"
rm -rf "$HOME/.config/lanify-connect"
mkproj nodev 'del(.environments.dev)'
dry; contains "no dev branch" "skipped:" "$out"
mkproj nocr
echo '{"driver":"git","change_requests":false,"viewer":null,"default_branch":"develop","merge_methods":[],"closes":null}' >"$FIX/info.json"
dry; contains "no change requests" "skipped: the code host has no change requests" "$out"
echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["merge"],"closes":null}' >"$FIX/info.json"
dry; contains "no squash" "skipped:" "$out"; contains "no squash: says squash" "squash" "$out"

# --- --applies: whether the hourly merge really happens (a fake launchctl stands for the timer) ------------------------------------
fakebin="$tmp/fakebin"; mkdir -p "$fakebin"
printf '#!/usr/bin/env bash\n[ -e "%s/loaded" ]\n' "$fakebin" >"$fakebin/launchctl"; chmod +x "$fakebin/launchctl"
printf '#!/usr/bin/env bash\necho "%s/program"\n' "$fakebin" >"$fakebin/plutil"; chmod +x "$fakebin/plutil"
: >"$fakebin/program"
export AGENT_KIT_LAUNCH_AGENTS_DIR="$tmp/agents"; mkdir -p "$AGENT_KIT_LAUNCH_AGENTS_DIR"
applies() { out="$(cd "$P" && PATH="$fakebin:$PATH" "$AL" --applies 2>&1)"; rc=$?; }
mkproj app '.auto_merge = {}'
rm -f "$AGENT_KIT_AUTO_LAND_PROJECTS"   # mkproj lists the project
applies; check "--applies, nothing set up: exit" "$EXIT_NOT_SET_UP" "$rc"
eq "--applies, nothing set up" "not set up: the project is not on the auto-land list; the timer is not running (into $DEV after $AFTER_MINUTES quiet minutes)" "$out"
printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
applies; contains "--applies, listed, no timer" "not set up: the timer is not running" "$out"
: >"$AGENT_KIT_LAUNCH_AGENTS_DIR/local.agent-kit.auto-land.plist"; : >"$fakebin/loaded"
applies; check "--applies: exit" 0 "$rc"; eq "--applies" "applies: into $DEV after $AFTER_MINUTES quiet minutes" "$out"
out="$("$AL" --applies --project "$W" 2>&1)"; contains "--applies from a linked worktree, --project" "into $DEV" "$out"
mkproj appoff '.auto_merge = false'; applies; check "--applies turned off: exit" "$EXIT_NO_PART" "$rc"; eq "--applies turned off" "does not apply: auto_merge is false" "$out"
mkproj appnokey 'del(.auto_merge)'; applies; check "--applies no key: exit" "$EXIT_NO_PART" "$rc"; eq "--applies no key" "does not apply: $NO_KEY" "$out"
mkproj appnodev 'del(.environments.dev)'; applies; check "--applies no dev branch: exit" "$EXIT_NO_PART" "$rc"; contains "--applies no dev branch" "does not apply: no environments.dev.branch" "$out"
mkproj appprod '.environments.prod.branch = .environments.dev.branch'; applies; contains "--applies dev is production" "is the production branch" "$out"
mkproj appnocr
echo '{"driver":"git","change_requests":false,"viewer":null,"default_branch":"develop","merge_methods":[],"closes":null}' >"$FIX/info.json"
applies; check "--applies no change requests: exit" "$EXIT_NO_PART" "$rc"; contains "--applies no change requests" "does not apply: the code host has no change requests" "$out"
rm "$FIX/info.json"; applies; check "--applies, the host does not answer: exit" "$EXIT_UNKNOWN" "$rc"; contains "--applies, the host does not answer" "unknown: the code host" "$out"
# A driver that refuses the command (usage, or no such thing) takes no part: no retry would change it. A failure that may pass
# (network, sign-in: `failed`) stays unknown.
mkproj apprefuses '.code_host.driver = "bash refuse.sh"'
readonly DRIVER_USAGE=2
readonly DRIVER_NONE=3
for code in "$DRIVER_USAGE" "$DRIVER_NONE"; do
  printf 'echo "code-host: refused" >&2\nexit %s\n' "$code" >"$P/refuse.sh"
  applies; check "--applies, the driver exits $code on info: exit" "$EXIT_NO_PART" "$rc"
  contains "--applies, the driver exits $code on info" "does not apply: the code host refuses info: code-host: refused" "$out"
  dry; contains "the run skips a driver that exits $code on info" "skipped: the code host refuses info" "$out"
done
printf 'echo "gh failed: dial tcp" >&2\nexit 1\n' >"$P/refuse.sh"
applies; check "--applies, the driver fails on info: exit" "$EXIT_UNKNOWN" "$rc"; contains "--applies, the driver fails on info" "unknown: the code host does not answer info" "$out"
rm -f "$AGENT_KIT_AUTO_LAND_PROJECTS"

# --- the list file --------------------------------------------------------------------------------------------------------------
list="$AGENT_KIT_AUTO_LAND_PROJECTS"
rm -f "$list"
out="$("$AL" --list 2>&1)"; rc=$?; check "--list with no file" 0 "$rc"; eq "--list with no file prints nothing" "" "$out"
mkproj one; P1="$P"
mkproj two; P2="$P"; rm -f "$list"
out="$("$AL" --add "$P1" 2>&1)"; rc=$?; check "--add" 0 "$rc"
out="$("$AL" --add "$P2" 2>&1)"; rc=$?; check "--add a second" 0 "$rc"
out="$("$AL" --add "$P1" 2>&1)"; rc=$?; check "--add twice" 0 "$rc"
eq "--list" "$P1
$P2" "$("$AL" --list)"
printf '# a comment\n\n' >>"$list"
eq "--list ignores comments and blank lines" "$P1
$P2" "$("$AL" --list)"
out="$("$AL" --add "$P1/.." 2>&1)"; rc=$?; check "--add a folder that is no main worktree" "$EXIT_USAGE" "$rc"
out="$("$AL" --add "$W" 2>&1)"; rc=$?; check "--add a linked worktree" "$EXIT_USAGE" "$rc"
mkdir "$tmp/plain"; out="$("$AL" --add "$tmp/plain" 2>&1)"; rc=$?; check "--add a plain folder" "$EXIT_USAGE" "$rc"
mkproj warn '.auto_merge = false'; printf '%s\n%s\n# a comment\n' "$P1" "$P2" >"$list"; out="$("$AL" --add "$P" 2>&1)"; rc=$?; check "--add a project turned off" 0 "$rc"; contains "--add warns that it is skipped" "auto_merge is false" "$out"
out="$("$AL" --remove "$P" 2>&1)"; rc=$?; check "--remove" 0 "$rc"
mkproj warnnokey 'del(.auto_merge)'; printf '%s\n%s\n# a comment\n' "$P1" "$P2" >"$list"; out="$("$AL" --add "$P" 2>&1)"; rc=$?; check "--add a project with no key" 0 "$rc"
contains "--add warns that it has no key" "warning: $P is skipped: $NO_KEY" "$out"
"$AL" --remove "$P" >/dev/null 2>&1
eq "--list after --remove" "$P1
$P2" "$("$AL" --list)"
/usr/bin/grep -q '^# a comment' "$list" || { echo "  --remove dropped a comment"; fails=$((fails+1)); }
out="$("$AL" --remove "$tmp/nowhere" 2>&1)"; rc=$?; check "--remove an unlisted folder" 0 "$rc"
out="$("$AL" --bogus 2>&1)"; rc=$?; check "unknown option" "$EXIT_USAGE" "$rc"
out="$("$AL" --add 2>&1)"; rc=$?; check "--add with no folder" "$EXIT_USAGE" "$rc"
# the whole list: both projects are read, each its own line
out="$("$AL" --dry-run 2>&1)"; rc=$?; check "two projects" 0 "$rc"
contains "two projects: the first" "one $CR1: would merge" "$out"
nb="$tmp/nojq"; nojq_bin "$nb"
out="$(PATH="$nb" /bin/bash "$AL" --list 2>&1)"; rc=$?; check "no jq" "$EXIT_USAGE" "$rc"

[ "$fails" = 0 ] && echo "auto-land: all tests pass"
exit "$fails"
