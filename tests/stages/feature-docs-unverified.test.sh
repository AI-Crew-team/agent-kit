#!/usr/bin/env bash
# A finished planning whose publication is not verified on this machine is no unapproved spec, and sends nobody to /planning.
# Runs the gates, the stage tools and the next-step hook from a copy of kit/bin with a fake host: kit/bin/gates/spec-approved,
# kit/bin/gates/next-step, kit/bin/stages/feature-docs gate, kit/bin/stages/loop, kit/bin/slices/parent-command,
# kit/bin/ship/item-size, kit/bin/ship/prerequisites and kit/hooks/next-step/run.sh. Exit 3 means "publication not verified".
# Also kit/bin/reader/read-item --approved-spec, and the text of kit/skills/build/SKILL.md, kit/skills/planning/SKILL.md,
# kit/docs/ship-workflow.md and kit/docs/t3-handoff.md. All ids are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly OK=0 REFUSED=1 UNVERIFIED=3
readonly TWO=2   # the leading arguments a helper takes before the rest
readonly ITEM=ABC-17 NEIGHBOUR=ABC-171 PARENT=ABC-50 SLICE_ONE=ABC-18 SLICE_TWO=ABC-19 PREREQUISITE=ABC-30 PUBLICATION=81
readonly DIR="docs/features/$ITEM-search" LOCAL="private/features/$ITEM-search"
readonly DOCS_BRANCH="docs/$ITEM-first" OTHER_BRANCH="docs/$NEIGHBOUR-other"
readonly LINK=https://example.invalid/project/pull/81
readonly REVOKED_REASON="feature-approval: the approval of request $PUBLICATION was revoked"
readonly OTHER_SHA=0000000000000000000000000000000000000000
readonly NO_PUBLICATION="no verified publication" NO_REQUEST="no open docs request" START="feature-docs start $ITEM"
readonly PLANNING=/planning SPEC_WORDS="not 'Spec: approved'" PARENT_PHRASE="the stage ended without the parent's command"
readonly HOOK_BUDGET_S=600 DAY=2027-01-02
readonly NO_SPEC="no approved spec" NOT_VERIFIED="not verified"
readonly EXCEPTION_RE='checkpoint|resume' NEGATION_RE='(^|[^a-z])(not|never|no)([^a-z]|$)'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=test@example.invalid
unset AGENT_KIT_PROJECT AGENT_KIT_OWNER_HEAD AGENT_KIT_NEXT_STEP AGENT_KIT_SETTINGS CLAUDE_CONFIG_DIR T3CODE_THREAD_ID
export AGENT_KIT_LIVE_NOTE=off AGENT_KIT_LOOP_NOTIFY=true AGENT_KIT_LOOP_CLAUDE=false
mkdir -p "$HOME" "$tmp/kit/hooks"
cp -R "$src/kit/bin" "$tmp/kit/bin"
cp -R "$src/kit/hooks/next-step" "$tmp/kit/hooks/next-step"
bin="$tmp/kit/bin"

# The fake host: one publication, which may be revoked or answer with another commit, and one open request at most.
cat >"$bin/host/feature-approval" <<'HOST'
#!/usr/bin/env bash
[ -z "${REVOKED:-}" ] || { echo "$REVOKED" >&2; exit 1; }
jq -n --arg sha "${SHA_NOW:-$PUBLISHED}" '{sha: $sha, url: "https://example.invalid/spec"}'
HOST
cat >"$bin/host/code-host" <<'HOST'
#!/usr/bin/env bash
[ "$1" = find ] && [ -z "${FIND_FAILS:-}" ] || exit 1
[ "${2#origin/}" != "${OPEN_BRANCH:-}" ] || printf '%s\n' "$OPEN_LINK"
HOST
chmod +x "$bin/host/feature-approval" "$bin/host/code-host"
export OPEN_LINK="$LINK"

# at DIR TOOL ARGS...: runs a tool of the copy in DIR; sets out (stdout and stderr) and rc.
at() {
  local where="$1" tool="$2"; shift "$TWO"
  out="$(cd "$where" && "$bin/$tool" "$@" 2>&1 </dev/null)"; rc=$?
}
has() { contains "$1" "$2" "$out"; }
hasnt() { lacks "$1" "$2" "$out"; }
no_merge() {
  ! grep -qiw merge <<<"$out" || { echo "  $1: output speaks of a merge: $out"; fails=$((fails + 1)); }
  hasnt "$1: no request link" "$LINK"
}
handoff() {   # handoff REPO SPEC-STATE [BUILD-ORDER-SLICE...]: the item's local planning handoff
  local folder="$1/$LOCAL" slice state="$2"; shift "$TWO"
  local file="$folder/planning-handoff.md"
  mkdir -p "$folder"
  printf 'Spec: %s\n' "$state" >"$file"
  [ $# -eq 0 ] || printf '\n## Build order\n\n' >>"$file"
  for slice in "$@"; do printf -- '- %s Part of it\n' "$slice" >>"$file"; done
}
# planned_elsewhere LABEL REPO: a shared M item with no planning handoff on this machine is refused with the gate's reason.
planned_elsewhere() {
  mkdir -p "$2/$LOCAL"
  printf 'Size: M (owner, %s)\n' "$DAY" >"$2/$LOCAL/item.md"
  refused_unverified "$1" "$2"
  hasnt "$1: not called unapproved" "$NO_SPEC"
  rm "$2/$LOCAL/item.md"
}
# verdict LABEL REPO WANT-EXIT: spec-approved's exit code.
verdict() {
  at "$2" gates/spec-approved "$ITEM"; check "$1: spec-approved" "$3" "$rc"
}
# refused_unverified LABEL REPO: spec-approved exits 3; next-step refuses, its line ends with the gate's own reason and names
# no /planning. Leaves next-step's line in out.
refused_unverified() {
  local reason
  verdict "$1" "$2" "$UNVERIFIED"
  at "$2" stages/feature-docs gate "$ITEM"; reason="${out//$2\//}"
  [ -n "$reason" ] || { echo "  $1: the gate gave no reason"; fails=$((fails + 1)); }
  at "$2" gates/next-step build "$ITEM"
  check "$1: next-step build" "$REFUSED" "$rc"
  case "$out" in "next-step: /build $ITEM would stop: "*"$reason") ;; *) echo "  $1: want the line to end with '$reason', got '$out'"; fails=$((fails + 1)) ;; esac
  hasnt "$1: no /planning" "$PLANNING"
}

# --- the repository ------------------------------------------------------------------------------------------------------------
planner="$tmp/planner"
git init -q --bare -b main "$tmp/remote"
git clone -q "$tmp/remote" "$planner" 2>/dev/null
g() { git -C "$planner" "$@"; }
echo '{"feature_docs":"shared","environments":{"dev":{"branch":"main"}}}' >"$planner/agent-kit.json"
echo private/ >"$planner/.gitignore"
g add agent-kit.json .gitignore; g commit -qm setup; g push -q origin main
export PUBLISHED="$OTHER_SHA"

# --- nothing published ---------------------------------------------------------------------------------------------------------
at "$planner" gates/spec-approved "$ITEM"; check "no handoff, nothing published, no request" "$REFUSED" "$rc"
handoff "$planner" "in progress"
verdict "draft spec, nothing published" "$planner" "$REFUSED"
has "draft spec: the reason is the spec line" "$SPEC_WORDS"
at "$planner" gates/next-step build "$ITEM"; check "draft spec: next-step build" "$REFUSED" "$rc"
has "draft spec: names /planning" "$PLANNING $ITEM"
has "draft spec: says the spec is not approved" "$SPEC_WORDS"
hasnt "draft spec: decided before the publication check" "$NO_PUBLICATION"
handoff "$planner" approved
refused_unverified "approved, nothing published" "$planner"
has "nothing published: no verified publication" "$NO_PUBLICATION"
has "nothing published: no open request" "$NO_REQUEST"
has "nothing published: how to publish" "feature-docs.md"
has "nothing published: or start" "feature-docs start"
no_merge "nothing published"
g branch "$OTHER_BRANCH"
export OPEN_BRANCH="$OTHER_BRANCH"
refused_unverified "another item's request is open" "$planner"
has "another item's request: none for this one" "$NO_REQUEST"
no_merge "another item's request"
g branch -q -D "$OTHER_BRANCH"

# --- the docs request is open ---------------------------------------------------------------------------------------------------
g switch -qc "$DOCS_BRANCH"
mkdir -p "$planner/$DIR"
cp "$src/tests/fixtures/shared-spec.md" "$planner/$DIR/spec.md"
cp "$src/tests/fixtures/shared-plan.md" "$planner/$DIR/plan.md"
g add "$DIR"; g commit -qm publication; g push -q origin "$DOCS_BRANCH"
g switch -q main
export OPEN_BRANCH="$DOCS_BRANCH"
open_request() {   # open_request LABEL REPO
  refused_unverified "$1" "$2"
  has "$1: names the request" "$LINK"
  has "$1: says to merge it" "erge"
  has "$1: then start" "$START"
}
open_request "open request, local branch" "$planner"
git clone -q "$tmp/remote" "$tmp/second" 2>/dev/null
handoff "$tmp/second" approved
open_request "open request, origin branch only" "$tmp/second"
rm -rf "$tmp/second/private"
at "$tmp/second" gates/spec-approved "$ITEM"; check "open request, no handoff here" "$UNVERIFIED" "$rc"
planned_elsewhere "open request, planned on another computer" "$tmp/second"
FIND_FAILS=1 refused_unverified "the host cannot be asked" "$planner"
no_merge "the host cannot be asked"
OPEN_BRANCH="" refused_unverified "the host shows no request" "$planner"
no_merge "the host shows no request"

# --- the docs request is merged, before feature-docs start ----------------------------------------------------------------------
export OPEN_BRANCH=""
g merge -q --squash "$DOCS_BRANCH" >/dev/null; g commit -qm "docs: publish search" -m "Part-of: $ITEM"; g push -q origin main
g push -q origin --delete "$DOCS_BRANCH"; g branch -q -D "$DOCS_BRANCH"
PUBLISHED="$(g rev-parse HEAD)"
here="$tmp/builder"
git clone -q "$tmp/remote" "$here" 2>/dev/null
at "$here" gates/spec-approved "$ITEM"; check "published, no handoff here" "$UNVERIFIED" "$rc"
planned_elsewhere "published, planned on another computer" "$here"
handoff "$here" approved
refused_unverified "published, not started" "$here"
has "published, not started: names start" "$START"
no_merge "published, not started"

at "$here" reader/read-item "$ITEM" --approved-spec
[ "$rc" -ne 0 ] || { echo "  read-item: it went on with an unverified publication"; fails=$((fails + 1)); }
has "read-item: says it is not verified" "$NOT_VERIFIED"
hasnt "read-item: does not say there is no approved spec" "$NO_SPEC"
hasnt "read-item: no /planning" "$PLANNING"

# --- the autoloop and the ship tools on the approved, unverified item -----------------------------------------------------------
not_an_unapproved_spec() {   # not_an_unapproved_spec LABEL
  hasnt "$1: does not call the spec unapproved" "not approved"
  hasnt "$1: no /planning" "$PLANNING"
}
printf 'Size: M (owner, %s)\nAutoloop: on (owner, /planning, %s)\n' "$DAY" "$DAY" >"$here/$LOCAL/item.md"
at "$here" stages/loop "$ITEM"
[ "$rc" -ne 0 ] || { echo "  loop: it went on with an unverified publication"; fails=$((fails + 1)); }
has "loop: says it is not verified" "$NOT_VERIFIED"
has "loop: gives the reason" "$START"
not_an_unapproved_spec "loop"

handoff "$here" approved "$SLICE_ONE" "$SLICE_TWO"
at "$here" ship/item-size "$ITEM" --route; check "item-size route: exit" "$REFUSED" "$rc"
case "$out" in "wait:"*) ;; *) echo "  item-size route: want a 'wait:' line, got '$out'"; fails=$((fails + 1)) ;; esac
has "item-size route: gives the reason" "$START"
not_an_unapproved_spec "item-size route"
hasnt "item-size route: the slices are there" "no slices"

parent="$here/private/features/$PARENT-parent"
mkdir -p "$parent"
printf 'Size: XL (owner, %s)\n' "$DAY" >"$parent/item.md"
printf 'Spec: approved\n\n## Build order\n\n- %s Search\n' "$ITEM" >"$parent/planning-handoff.md"
at "$here" slices/parent-command "$PARENT"; check "parent-command: exit" "$OK" "$rc"
has "parent-command: names the child" "$ITEM"
has "parent-command: the child waits" "wait"
has "parent-command: gives the reason" "$START"
not_an_unapproved_spec "parent-command"
hasnt "parent-command: no build command" "/build"
hasnt "parent-command: no ship command" "approve-ship"
rm -rf "$parent"

handoff "$here" approved
printf '\n## Prerequisites in other repositories\n\n- %s in api (adds the endpoint)\n' "$PREREQUISITE" >>"$here/$LOCAL/planning-handoff.md"
at "$here" ship/prerequisites "$ITEM"; check "prerequisites: exit" "$REFUSED" "$rc"
has "prerequisites: says the plan is not verified" "$NOT_VERIFIED"
not_an_unapproved_spec "prerequisites"

# --- the next-step hook on a planning stop block that waits for the docs request ------------------------------------------------
export AGENT_KIT_NEXT_STEP_LOG="$tmp/state/next-step.jsonl" AGENT_KIT_NEXT_STEP_START_BUDGET_S="$HOOK_BUDGET_S"
rm -f "$here/$LOCAL/item.md"   # its `Autoloop: on` would silence the hook whatever the publication says
printf '{"thread_handoff": true}\n' >"$tmp/handoff-on.json"
export AGENT_KIT_SETTINGS="$tmp/handoff-on.json" T3CODE_THREAD_ID=thread-under-test
jq -nc --arg c "<command-name>/planning</command-name>"$'\n'"<command-args>$ITEM</command-args>" \
  '{type: "user", message: {role: "user", content: $c}}' >"$tmp/transcript.jsonl"
waiting="$(printf '## planning done: #%s Search\nSize and route: M, full\nWhat I did\n- planned\nWaiting for\n- the docs request %s to be merged, then %s with its number\n' "$ITEM" "$LINK" "$START")"
hook() {   # hook: feeds the waiting block of the builder clone to the hook; sets out and rc
  out="$(jq -nc --arg m "$waiting" --arg c "$here" --arg t "$tmp/transcript.jsonl" \
    '{hook_event_name: "Stop", cwd: $c, stop_hook_active: false, last_assistant_message: $m, transcript_path: $t}' |
    bash "$tmp/kit/hooks/next-step/run.sh")"; rc=$?
}
silent() { hook; [ -z "$out" ] || { echo "  $1: want no output, got '$out'"; fails=$((fails + 1)); }; }
handoff "$here" approved "$SLICE_ONE"
silent "hook: a waiting block, one slice"
handoff "$here" approved "$SLICE_ONE" "$SLICE_TWO"
silent "hook: a waiting block, several slices"

# --- after feature-docs start ----------------------------------------------------------------------------------------------------
rm -rf "$here/private"
handoff "$here" approved
at "$here" stages/feature-docs start "$ITEM" "$PUBLICATION"; check "start" "$OK" "$rc"
at "$here" gates/spec-approved "$ITEM"; check "started: spec-approved" "$OK" "$rc"
at "$here" gates/next-step build "$ITEM"; check "started: next-step build" "$OK" "$rc"

# The host now answers with another commit that holds the same files.
g commit -q --allow-empty -m "chore: a later commit"; g push -q origin main
git -C "$here" fetch -q origin
SHA_NOW="$(g rev-parse HEAD)" refused_unverified "the publication changed" "$here"
has "the publication changed: its own reason" "the publication changed"
REVOKED="$REVOKED_REASON" refused_unverified "the approval was revoked" "$here"
has "the approval was revoked: its own reason" "$REVOKED_REASON"
cp "$here/$LOCAL/item.md" "$tmp/item.md"
echo 'extra scope' >>"$here/$LOCAL/item.md"
refused_unverified "the local files differ from the plan" "$here"
hasnt "the local files differ: not called unpublished" "$NO_PUBLICATION"
cp "$tmp/item.md" "$here/$LOCAL/item.md"

# The control for the silent hook cases: once verified, several slices without the ship command are sent back. `start`
# wrote the handoff, with the two slices of the published plan.
at "$here" gates/next-step build "$ITEM"; check "control: verified with several slices" "$OK" "$rc"
hook; has "control: the parent's command is asked for" "$PARENT_PHRASE"

# --- the texts ------------------------------------------------------------------------------------------------------------------
# advice TEXT: what TEXT says to do on exit 3, from there to the next exit code.
advice() {
  awk -v code="$UNVERIFIED" '{
    at = match(tolower($0), "exits? " code); if (!at) next
    rest = substr($0, at); own = substr(rest, 1, RLENGTH); rest = substr(rest, RLENGTH + 1)
    if (match(rest, /Exit [0-9]|Any other/)) rest = substr(rest, 1, RSTART - 1)
    print own rest; exit
  }' <<<"$1"
}
# no_planning_advice LABEL: each clause of out that names /planning says not to.
no_planning_advice() {
  local told
  told="$(tr '.;:,' '\n\n\n\n' <<<"$out" | grep -F -- "$PLANNING" | grep -Eiv "$NEGATION_RE")"
  [ -z "$told" ] || { echo "  $1: exit $UNVERIFIED sends to /planning: $told"; fails=$((fails + 1)); }
}
matches() {   # matches LABEL REGEX: out holds the extended regex, in any case
  grep -Eqi -- "$2" <<<"$out" || { echo "  $1: want /$2/ in: $out"; fails=$((fails + 1)); }
}
line="$(grep -F -- '- **M or larger:**' "$src/kit/skills/build/SKILL.md")"
out="$line"
has "build skill: exit 1 leads to /planning" "xit 1"
hasnt "build skill: not every refusal is a planning one" "Non-zero: stop"
out="$(advice "$line")"
has "build skill: exit 3 shows the gate's line" "line"
no_planning_advice "build skill"
line="$(grep -F -- '- **Planned** (`planning-handoff.md` exists)' "$src/kit/docs/ship-workflow.md")"
out="$line"
hasnt "ship workflow: not every refusal is unfinished planning" "A non-zero exit stops the run: planning is unfinished"
out="$(advice "$line")"
has "ship workflow: exit 3 shows the gate's line" "line"
no_planning_advice "ship workflow"

out="$(grep -i -- '^waiting variant' "$src/kit/skills/planning/SKILL.md")"
matches "planning skill: a waiting variant for exit 3" "exits? $UNVERIFIED"
has "planning skill: says what it waits for" "Waiting for"
matches "planning skill: no stage command" "no (stage )?command"
matches "planning skill: a resume stop at the checkpoint is the exception" "$EXCEPTION_RE"
out="$(awk '/^## Steps/ {steps = 1} steps && /^1\. / {print; exit}' "$src/kit/docs/t3-handoff.md")"
matches "t3 handoff step 1: exit 3 has its own answer" "exits? $UNVERIFIED"
has "t3 handoff step 1: the waiting block has no Run next" "no Run next"
matches "t3 handoff step 1: a resume stop at the checkpoint is the exception" "$EXCEPTION_RE"

[ "$fails" -eq 0 ] && echo "feature-docs-unverified: all tests pass"
exit "$fails"
