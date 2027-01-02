#!/usr/bin/env bash
# The docs and templates that carry the tracker and code-host contract. Text checks only; each one matches key tokens,
# not whole sentences, so any sensible wording passes. The contract: a `code_host` group (open, merge,
# revert), `tracker.write_spec`, the `agent:` form, ids of letters, digits, `.`, `_` and `-`, `create_slice` and `file_bug`
# printing the new id and taking a severity, `tracker` no longer required for any kind, "change request" for pull and merge
# request, no `tracker.open_pr`, and the app template pointing at the stubs copied to scripts/tracker.sh and scripts/code-host.sh
# (one path for each, so copying both stubs into scripts/ cannot overwrite one with the other). `todo` is gone.
# The stages announce moments (`kit-bin/stages/tracker-moment <moment> <ids>`) and name no status; the tracker block of
# agent-kit.json has `writes`, `new`, `moments`, `sizes`; /release reads its list from `kit-bin/landing/release-items`. The one place a stage
# doc may still name `set_status`, `release_items` or the old status names was the legacy paragraph of stages.md. It is gone:
# there is no legacy mode, no marker lines, and no stage skill or stage doc says the word.
# reads: kit README.md docs CHANGELOG.md
source "$(dirname "$0")/../lib/lib.sh"
# found GREP-ARGS: exit 0 when a line of standard input matches. It reads all of it: with `grep -q` the command before it can die of
# a closed pipe, and pipefail then fails a check that holds.
found() { [ -n "$(grep "$@")" ]; }
readonly GAP_TOKEN_PAIR=10
readonly STUB_HEADER_LINES=8
readonly LABEL_HEADER_LINES=50
readonly HITS_SHOWN=3
readonly TRACKING_MIN_BYTES=40
readonly TRACKING_MAX_BYTES=900
readonly TRACKING_MIN_SLOTS=4
readonly GAP_NEAR=30
readonly GAP_CLOSE=40
readonly GAP_SENTENCE=200
readonly SECOND_ITEM=2

adapter="$src/kit/docs/project-adapter.md"
stages="$src/kit/docs/stages.md"
rel="$src/kit/skills/release/SKILL.md"
app="$src/kit/templates/project/agent-kit.json"
for f in "$adapter" "$stages" "$rel" "$app" "$src/kit/skills/planning/SKILL.md" "$src/kit/skills/build/SKILL.md" "$src/kit/skills/playtest/SKILL.md"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

moments="planning-started spec-approved build-started build-finished landed release-checked released sent-back"
has() {   # has LABEL ERE TEXT: TEXT matches the extended regex (case-insensitive)
  grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }
}
hasf() {   # hasf LABEL TOKEN TEXT: TEXT holds the exact token
  grep -qF -- "$2" <<<"$3" || { echo "  $1: lacks '$2'"; fails=$((fails+1)); }
}
row() { grep -F -- "$1" "$2" | head -n 1; }   # the first line holding TOKEN

# --- project-adapter.md ----------------------------------------------------------------------------------------------
ad="$(cat "$adapter")"
for k in code_host.open code_host.merge code_host.revert tracker.write_spec tracker.check; do hasf "project-adapter.md defines $k" "$k" "$ad"; done
has "project-adapter.md: the agent: form" '`agent:' "$ad"
has "project-adapter.md: the agent: form is for a tracker reached through MCP tools" 'MCP' "$ad"
has "project-adapter.md: the id rule (letters, digits)" 'letters.{0,'"$GAP_NEAR"'}digits' "$ad"
has "project-adapter.md: the id rule allows . _ -" '`[.]`.{0,'"$GAP_TOKEN_PAIR"'}`_`.{0,'"$GAP_TOKEN_PAIR"'}`-`|[.]., _ and -|`[.]`, `_`' "$ad"
has "project-adapter.md: an id like ABC-12 is shown" 'ABC-12' "$ad"
has "project-adapter.md: tracker.create_slice prints the new id" 'new[^|]{0,'"$GAP_CLOSE"'}id' "$(row 'tracker.create_slice' "$adapter")"
fb="$(row 'tracker.file_bug' "$adapter")"
has "project-adapter.md: tracker.file_bug takes a severity" 'severity' "$fb"
has "project-adapter.md: tracker.file_bug names Bug" 'Bug' "$fb"
has "project-adapter.md: tracker.file_bug names Critical" 'Critical' "$fb"
has "project-adapter.md: tracker.file_bug prints the new id" 'new[^|]{0,'"$GAP_CLOSE"'}id|prints[^|]{0,'"$GAP_NEAR"'}id' "$fb"
has "project-adapter.md: code_host.revert takes the commit (<sha>)" '<sha>' "$(row 'code_host.revert' "$adapter")"
has "project-adapter.md: code_host.merge is a merge commit" 'merge commit' "$(row 'code_host.merge' "$adapter")"
has "project-adapter.md: says change request" 'change request' "$ad"
if grep -Eq 'tracker.open_pr' "$adapter"; then echo "  project-adapter.md: still defines tracker.open_pr"; fails=$((fails+1)); fi

# --- the required key list of an app or service no longer holds tracker ------------------------------------------------------
# The list is the line with the required keys: it has runtime_paths and smoke. "`environments`, `tracker`" or "`tracker`, `preview`"
# in that line is the old list.
for f in "$adapter" "$stages" "$src/kit/skills/planning/SKILL.md" "$src/kit/skills/build/SKILL.md" \
         "$src/kit/skills/playtest/SKILL.md" "$rel"; do
  [ -f "$f" ] || continue
  hits="$(grep -nE '`runtime_paths`' "$f" | grep -E '`smoke`' | grep -E '`environments`, `tracker`|`tracker`, `preview`|`tracker`, `land`|`tracker` and' || true)"
  [ -z "$hits" ] || { echo "  ${f#"$src"/}: the required key list still holds tracker: $(cut -c1-120 <<<"$hits" | head -n 1)"; fails=$((fails+1)); }
  grep -qE '`runtime_paths`' "$f" || continue
  grep -qE '`preview`' "$f" || { echo "  ${f#"$src"/}: lost the required key list"; fails=$((fails+1)); }
done

# --- stages.md and the release skill ------------------------------------------------------------------------------------------
st="$(cat "$stages")"
hasf "stages.md: /release opens through code_host.open" "code_host.open" "$st"
has "stages.md: says change request" 'change request' "$st"
has "stages.md: a lone item, not a lone issue" 'lone item' "$st"
r="$(cat "$rel")"
for k in code_host.open code_host.merge code_host.revert; do hasf "release/SKILL.md uses $k" "$k" "$r"; done
has "release/SKILL.md: says change request" 'change request' "$r"
if grep -Eq 'tracker.open_pr' "$rel" "$stages"; then echo "  release/SKILL.md or stages.md still uses tracker.open_pr"; fails=$((fails+1)); fi
has "release/SKILL.md: the session never pushes to the production branch" 'never pushes to the production branch' "$r"
has "release/SKILL.md: names the default code host" 'code-hosts/git[.]sh' "$r"

# --- words that must be gone from the kit -------------------------------------------------------------------------------------
hits="$(cd "$src" && grep -rnI -- 'open_pr' kit | cut -c1-120 || true)"
[ -z "$hits" ] || { echo "  open_pr is still in kit/:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }
hits="$(cd "$src" && grep -rnI -- 'open-pr' kit/docs kit/skills kit/agents kit/templates 2>/dev/null | grep -v 'kit/docs/vetting-log.md' | cut -c1-120 || true)"
[ -z "$hits" ] || { echo "  open-pr is still in the docs, skills, agents or templates:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }
for w in 'lone issue' 'issue branch'; do
  hits="$(cd "$src" && grep -rniI -- "$w" kit/docs kit/skills kit/agents kit/templates 2>/dev/null | cut -c1-120 || true)"
  [ -z "$hits" ] || { echo "  '$w' is still in the kit (say 'lone item' and 'item branch'):"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }
done

# --- the app template points at the stubs, copied to scripts/tracker.sh and scripts/code-host.sh -------------------------------------
if [ -f "$app" ] && jq -e . "$app" >/dev/null 2>&1; then
  for k in show new size create_slice file_bug; do
    v="$(jq -r --arg k "$k" '.tracker[$k] // empty' "$app")"
    [ -n "$v" ] || { echo "  agent-kit.json template: no tracker.$k"; fails=$((fails+1)); continue; }
    has "agent-kit.json template: tracker.$k calls scripts/tracker.sh" '(^|[^A-Za-z0-9_/.-])scripts/tracker[.]sh( |$)' "$v"
    if grep -Eq 'template[.]sh|trackers/' <<<"$v"; then echo "  agent-kit.json template: tracker.$k still names the stub's own path: $v"; fails=$((fails+1)); fi
  done
  # the 2a tracker block: writes auto, the eight moments, sizes; no set_status, no release_items
  [ "$(jq -r '.tracker.writes // empty' "$app")" = auto ] || { echo "  agent-kit.json template: tracker.writes is not \"auto\""; fails=$((fails+1)); }
  [ "$(jq '.tracker.moments | type' "$app" 2>/dev/null)" = '"object"' ] || { echo "  agent-kit.json template: tracker.moments is not an object"; fails=$((fails+1)); }
  for m in $moments; do
    [ "$(jq --arg m "$m" '(.tracker.moments // {}) | has($m)' "$app")" = true ] || { echo "  agent-kit.json template: tracker.moments has no $m key (null is a value, a missing key is not)"; fails=$((fails+1)); continue; }
    v="$(jq -r --arg m "$m" '.tracker.moments[$m] // empty' "$app")"
    [ -z "$v" ] || has "agent-kit.json template: moment $m calls scripts/tracker.sh" '(^|[^A-Za-z0-9_/.-])scripts/tracker[.]sh( |$)' "$v"
  done
  # The only keys besides the eight moments are the two optional autoloop moments, each null in the template
  extra="$(jq -c --arg m "$moments" '[.tracker.moments | keys[] | select(IN(($m | split(" "))[]) | not)] | sort' "$app" 2>/dev/null)"
  [ "$extra" = '["autoloop-resumed","autoloop-stopped"]' ] || { echo "  agent-kit.json template: tracker.moments has other keys than the eight moments and autoloop-stopped, autoloop-resumed: $extra"; fails=$((fails+1)); }
  for m in autoloop-stopped autoloop-resumed; do
    [ "$(jq -c --arg m "$m" '.tracker.moments[$m]' "$app" 2>/dev/null)" = null ] || { echo "  agent-kit.json template: tracker.moments.$m is not null"; fails=$((fails+1)); }
  done
  for sz in XS S M L XL; do
    [ "$(jq --arg z "$sz" '(.tracker.sizes // {}) | has($z)' "$app")" = true ] || { echo "  agent-kit.json template: tracker.sizes lacks $sz"; fails=$((fails+1)); }
  done
  for k in set_status release_items; do
    [ "$(jq --arg k "$k" '.tracker | has($k)' "$app")" = false ] || { echo "  agent-kit.json template: tracker.$k is still there (it left the contract)"; fails=$((fails+1)); }
  done
  grep -Eq 'set_status|release_items|set-status|release-items' "$app" && { echo "  agent-kit.json template still names set-status or release-items"; fails=$((fails+1)); }
  for k in open merge revert; do
    v="$(jq -r --arg k "$k" '.code_host[$k] // empty' "$app")"
    [ -n "$v" ] || { echo "  agent-kit.json template: no code_host.$k"; fails=$((fails+1)); continue; }
    has "agent-kit.json template: code_host.$k calls scripts/code-host.sh" '(^|[^A-Za-z0-9_/.-])scripts/code-host[.]sh( |$)' "$v"
    if grep -Eq 'template[.]sh|code-hosts/' <<<"$v"; then echo "  agent-kit.json template: code_host.$k still names the stub's own path: $v"; fails=$((fails+1)); fi
  done
  [ "$(jq 'has("tracker") and (.tracker | has("open_pr"))' "$app")" = false ] || { echo "  agent-kit.json template: tracker.open_pr is still there"; fails=$((fails+1)); }
  if grep -Eiq 'github|tracker-gh|[^a-z]gh ' "$app"; then echo "  agent-kit.json template: names GitHub or its script; it points at the stubs"; fails=$((fails+1)); fi
else
  echo "  agent-kit.json template is missing or not JSON"; fails=$((fails+1))
fi

# --- one path for each stub: scripts/tracker.sh and scripts/code-host.sh ---------------------------------------------------
tstub="$src/kit/templates/project/trackers/template.sh"; cstub="$src/kit/templates/project/code-hosts/template.sh"
has "trackers/template.sh: the header names scripts/tracker.sh" 'scripts/tracker[.]sh' "$(head -n "$STUB_HEADER_LINES" "$tstub" 2>/dev/null)"
has "code-hosts/template.sh: the header names scripts/code-host.sh" 'scripts/code-host[.]sh' "$(head -n "$STUB_HEADER_LINES" "$cstub" 2>/dev/null)"
hasf "project-adapter.md names scripts/tracker.sh" "scripts/tracker.sh" "$ad"
hasf "project-adapter.md names scripts/code-host.sh" "scripts/code-host.sh" "$ad"
if grep -Eq 'scripts/(trackers|code-hosts)/template[.]sh' "$app"; then echo "  agent-kit.json template still names scripts/trackers/template.sh or scripts/code-hosts/template.sh"; fails=$((fails+1)); fi

# --- the example file_bug command has no fixed severity: the severity is appended as the last argument ----------------------
fbl="$(grep -F '"file_bug"' "$adapter" || true)"
[ -n "$fbl" ] || { echo "  project-adapter.md: no example \"file_bug\" line"; fails=$((fails+1)); }
if grep -Eq -- '--type|--severity|--label|--priority|Bug|Critical' <<<"$fbl"; then echo "  project-adapter.md: the example file_bug fixes a severity: $fbl"; fails=$((fails+1)); fi

# --- "item number" is gone (an item has an id, not a number) ---------------------------------------------------------------
hits="$(cd "$src" && grep -rniI -- 'item number' kit/docs kit/skills kit/agents kit/templates 2>/dev/null | cut -c1-120 || true)"
[ -z "$hits" ] || { echo "  'item number' is still in the kit (an item has an id):"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }

# --- the tracker and code host are required; the kit ships a default for each -----------------------------------------------------
has "project-adapter.md: both are required" 'Both are required' "$ad"
hasf "project-adapter.md names the default tracker" "trackers/file.sh" "$ad"
hasf "project-adapter.md names the default code host" "code-hosts/git.sh" "$ad"
[ -f "$src/kit/templates/project/trackers/file.sh" ] || { echo "  templates/project/trackers/file.sh is missing"; fails=$((fails+1)); }
[ -f "$src/kit/templates/project/code-hosts/git.sh" ] || { echo "  templates/project/code-hosts/git.sh is missing"; fails=$((fails+1)); }

# --- the template agent-kit.json run through tracker-moment with the file tracker (Done when 1) -------------------------------
tdir="$(mktemp -d)"; trap 'rm -rf "$tdir"' EXIT
mkdir -p "$tdir/repo/scripts" "$tdir/home"
git init -q -b main "$tdir/repo"
git -C "$tdir/repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m first
cp "$app" "$tdir/repo/agent-kit.json"
cp "$src/kit/templates/project/trackers/file.sh" "$tdir/repo/scripts/tracker.sh"
chmod +x "$tdir/repo/scripts/tracker.sh"
( cd "$tdir/repo" && printf 'First item\n' | bash scripts/tracker.sh new >/dev/null && printf 'Second item\n' | bash scripts/tracker.sh new >/dev/null )
tpl_status() { awk -v id="$1" '$1 == id { s = $2 } END { print s }' "$tdir/repo/private/tracker/status.md" 2>/dev/null; }
tpl_moment() {
  ( cd "$tdir/repo" && unset AGENT_KIT_PROJECT && HOME="$tdir/home" AGENT_KIT_LIVE_NOTE=off AGENT_KIT_CHECK_LOG="$tdir/checks.jsonl" \
    bash "$src/kit/bin/stages/tracker-moment" "$1" "$2" 2>&1 )
}
tm_out="$(tpl_moment planning-started 1)"; tm_rc=$?
check "template moments: planning-started exits 0" 0 "$tm_rc"
[ "$(tpl_status 1)" = in-progress ] || { echo "  template moments: planning-started left status '$(tpl_status 1)', want in-progress (out: $tm_out)"; fails=$((fails+1)); }
tm_out="$(tpl_moment spec-approved 1)"; tm_rc=$?
check "template moments: spec-approved exits 0" 0 "$tm_rc"
[ "$tm_out" = nothing ] || { echo "  template moments: spec-approved printed '$tm_out', want nothing"; fails=$((fails+1)); }
[ "$(tpl_status 1)" = in-progress ] || { echo "  template moments: spec-approved changed status to '$(tpl_status 1)'"; fails=$((fails+1)); }
tm_out="$(tpl_moment build-started "$SECOND_ITEM")"; tm_rc=$?
check "template moments: build-started exits 0" 0 "$tm_rc"
[ "$(tpl_status "$SECOND_ITEM")" = in-progress ] || { echo "  template moments: build-started left status '$(tpl_status "$SECOND_ITEM")', want in-progress (out: $tm_out)"; fails=$((fails+1)); }
tm_out="$(tpl_moment build-finished 1)"; tm_rc=$?
check "template moments: build-finished exits 0" 0 "$tm_rc"
[ "$(tpl_status 1)" = review ] || { echo "  template moments: build-finished left status '$(tpl_status 1)', want review (out: $tm_out)"; fails=$((fails+1)); }
tm_out="$(tpl_moment landed 1)"; tm_rc=$?
check "template moments: landed exits 0" 0 "$tm_rc"
[ "$(tpl_status 1)" = merged ] || { echo "  template moments: landed left status '$(tpl_status 1)', want merged (out: $tm_out)"; fails=$((fails+1)); }
tm_out="$(tpl_moment release-checked 1)"; tm_rc=$?
check "template moments: release-checked exits 0" 0 "$tm_rc"
[ "$tm_out" = nothing ] || { echo "  template moments: release-checked printed '$tm_out', want nothing"; fails=$((fails+1)); }
[ "$(tpl_status 1)" = merged ] || { echo "  template moments: release-checked changed status to '$(tpl_status 1)'"; fails=$((fails+1)); }
tm_out="$(tpl_moment released 1)"; tm_rc=$?
check "template moments: released exits 0" 0 "$tm_rc"
hasf "template moments: released passes --close" "--close" "$tm_out"
[ "$(tpl_status 1)" = "done" ] || { echo "  template moments: released left status '$(tpl_status 1)', want done (out: $tm_out)"; fails=$((fails+1)); }
tm_out="$(tpl_moment sent-back 1)"; tm_rc=$?
check "template moments: sent-back exits 0" 0 "$tm_rc"
[ "$(tpl_status 1)" = in-progress ] || { echo "  template moments: sent-back left status '$(tpl_status 1)', want in-progress (out: $tm_out)"; fails=$((fails+1)); }

# --- the moments and the six default statuses ------------------------------------------------------------------------------------------
# Words checked only as backticked tokens in stage docs: the other status words (backlog, review, merged, done) are ordinary English.
t="$src/kit/templates/project/trackers/github.sh"
hd="$(head -n "$LABEL_HEADER_LINES" "$t")"   # the GitHub adapter keeps the default labels of setup-labels in its header
for x in status:backlog status:to-do status:in-progress status:review status:merged status:done; do
  hasf "${t#"$src"/}: the header names the default label $x" "$x" "$hd"
done
for old in status:planning status:dev-testing status:ready-for-release 'default eight' 'sixteen labels'; do
  lacks "${t#"$src"/}: the header omits old wording '$old'" "$old" "$hd"
done
fhd="$(awk '/^#/ { print; next } { exit }' "$src/kit/templates/project/trackers/file.sh")"
has "trackers/file.sh: header says six defaults" 'six defaults' "$fhd"
lacks "trackers/file.sh: header omits eight defaults" "eight defaults" "$fhd"
lan="$(cat "$src/kit/templates/project/lanify-tracker.sh")"
hasf "lanify-tracker.sh: example names 'Merged'" "'Merged'" "$lan"
lacks "lanify-tracker.sh: example omits 'Dev Testing'" "'Dev Testing'" "$lan"
hasf "project-adapter.md: Lanify write example names 'Merged'" "'Merged'" "$(grep -F 'AGENT_KIT_LANIFY_WRITE=1' "$adapter" | grep -F '"landed"' || true)"
has "project-adapter.md: web app example planning-started moves to In progress" 'In progress' "$(grep -E '^[[:space:]]+"planning-started":' "$adapter" | head -n 1 || true)"
has "project-adapter.md: web app example landed moves to Merged" 'Merged' "$(grep -E '^[[:space:]]+"landed":' "$adapter" | head -n 1 || true)"
has "project-adapter.md: web app example release-checked is null" 'null' "$(grep -E '^[[:space:]]+"release-checked":' "$adapter" | head -n 1 || true)"
hasf "scaffold/SKILL.md: hand-over names merged" '`merged`' "$(cat "$src/kit/skills/scaffold/SKILL.md")"
has "stages.md: a Moments section" '^## Moments$' "$st"
if grep -qE '^## Statuses' "$stages"; then echo "  stages.md: the Statuses section is still there (it becomes Moments)"; fails=$((fails+1)); fi
msec="$(awk '/^## Moments$/ { f = 1; next } f && /^## / { exit } f { print }' "$stages")"
for m in $moments; do hasf "stages.md: the Moments section names $m" "\`$m\`" "$msec"; done
for d in Backlog 'To do' 'In progress' Review Merged Done; do
  has "stages.md: the Moments section names default status $d" "$d" "$msec"
done
# The entry may sit under any version heading. It is a default-status line that names all six as whole words, so an older entry that
# only mentions default statuses neither satisfies this nor stands in for it.
cl_lines="$(grep -iE 'default[^.\n]*status|status[^.\n]*default' "$src/CHANGELOG.md" || true)"
for d in backlog 'to[- ]do' 'in[- ]progress' review merged 'done'; do
  cl_lines="$(grep -iwE -- "$d" <<<"$cl_lines" || true)"
  [ -n "$cl_lines" ] || { echo "  CHANGELOG.md: no entry naming the default statuses names all six (none left at $d)"; fails=$((fails+1)); break; }
done
hits="$(cd "$src" && /usr/bin/grep -rni -e dev.testing -e ready.for.release kit README.md docs | cut -c1-120 || true)"
[ -z "$hits" ] || { echo "  dev-testing or ready-for-release is still in kit, README.md or docs:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }
hasf "stages.md: only /release announces released" 'Only `/release` announces `released`' "$st"
if grep -qF 'No other stage sets `done`' "$stages"; then echo "  stages.md: still says 'No other stage sets done'"; fails=$((fails+1)); fi
hasf "stages.md names kit-bin/stages/tracker-moment" 'tracker-moment' "$st"
hasf "stages.md names kit-bin/landing/release-items" 'release-items' "$st"
has "stages.md: the kit's own record (what the flow reads, whatever the tracker says)" 'landed-refs' "$st"
has "stages.md: a write mode is described" '`never`' "$st"

# there is no legacy block any more: no marker lines, no paragraph
lo="$(grep -c '^<!-- legacy -->$' "$stages" || true)"; lc="$(grep -c '^<!-- /legacy -->$' "$stages" || true)"
[ "$lo" = 0 ] && [ "$lc" = 0 ] || { echo "  stages.md: the '<!-- legacy -->' block is still there (found $lo and $lc marker lines); part 5 removes it"; fails=$((fails+1)); }
outside() { cat "$1"; }   # outside FILE: the whole file; nothing is exempt now

# no stage skill and no line of stages.md names set_status, release_items or one of the four old status tokens
for f in "$src/kit/skills/planning/SKILL.md" "$src/kit/skills/build/SKILL.md" "$src/kit/skills/playtest/SKILL.md" "$rel" "$stages"; do
  [ -f "$f" ] || continue
  body="$(outside "$f")"
  for w in 'set_status' 'release_items'; do
    hits="$(grep -nF -- "$w" <<<"$body" | cut -c1-120 || true)"
    [ -z "$hits" ] || { echo "  ${f#"$src"/}: still names $w (no stage text does):"; sed 's/^/    /' <<<"$hits" | head -n "$HITS_SHOWN"; fails=$((fails+1)); }
  done
  for w in to-do in-progress dev-testing ready-for-release; do
    hits="$(grep -nF -- "\`$w\`" <<<"$body" | cut -c1-120 || true)"
    [ -z "$hits" ] || { echo "  ${f#"$src"/}: still names the status \`$w\` (the stages announce moments):"; sed 's/^/    /' <<<"$hits" | head -n "$HITS_SHOWN"; fails=$((fails+1)); }
  done
  hits="$(grep -nEi -- 'legacy' <<<"$body" | cut -c1-120 || true)"
  [ -z "$hits" ] || { echo "  ${f#"$src"/}: still describes a legacy mode:"; sed 's/^/    /' <<<"$hits" | head -n "$HITS_SHOWN"; fails=$((fails+1)); }
done
# project-adapter.md: no Legacy mode paragraph, no set-status alias (the old key may be named once as no longer read)
hits="$(grep -nEi -- 'legacy' "$adapter" | cut -c1-120 || true)"
[ -z "$hits" ] || { echo "  project-adapter.md: still describes a legacy mode:"; sed 's/^/    /' <<<"$hits" | head -n "$HITS_SHOWN"; fails=$((fails+1)); }
hits="$(grep -nF -- 'set-status' "$adapter" | cut -c1-120 || true)"
[ -z "$hits" ] || { echo "  project-adapter.md: still names the set-status alias:"; sed 's/^/    /' <<<"$hits" | head -n "$HITS_SHOWN"; fails=$((fails+1)); }

# --- the stage skills announce each moment with kit-bin/stages/tracker-moment, where the brief's table puts it -----------------------------------
announces() {   # announces SKILL MOMENT...: the skill has a `kit-bin/stages/tracker-moment [--run] MOMENT` call for each
  local sk="$1" m t; shift; t="$(cat "$src/kit/skills/$sk/SKILL.md")"
  for m in "$@"; do has "$sk/SKILL.md announces $m" "kit-bin/stages/tracker-moment( --(run|slices))* $m([^A-Za-z-]|\$)" "$t"; done
}
announces planning planning-started spec-approved build-started
announces build build-started build-finished sent-back
announces playtest landed
announces release release-checked released sent-back
# a stage announces only its own moments: only /release announces released, only /playtest landed
for sk in planning build playtest; do
  if grep -Eq 'kit-bin/stages/tracker-moment( --(run|slices))* released' "$src/kit/skills/$sk/SKILL.md"; then echo "  $sk/SKILL.md announces released: only /release does"; fails=$((fails+1)); fi
done
for sk in planning build release; do
  if grep -Eq 'kit-bin/stages/tracker-moment( --(run|slices))* landed' "$src/kit/skills/$sk/SKILL.md"; then echo "  $sk/SKILL.md announces landed: only /playtest does"; fails=$((fails+1)); fi
done
if grep -Eq 'kit-bin/stages/tracker-moment( --(run|slices))* (planning-started|spec-approved)' "$src/kit/skills/build/SKILL.md"; then echo "  build/SKILL.md announces a /planning moment"; fails=$((fails+1)); fi
hasf "release/SKILL.md step 1 takes the list from kit-bin/landing/release-items" 'kit-bin/landing/release-items' "$r"
hasf "stages.md names kit-bin/landing/release-items for /release" 'kit-bin/landing/release-items' "$st"
for sk in planning build; do
  hasf "$sk/SKILL.md: the owner files an item through tracker.new" 'tracker.new' "$(cat "$src/kit/skills/$sk/SKILL.md")"
done
has "release/SKILL.md: the guard checks dev did not move" 'still points at the commit recorded' "$r"

# --- project-adapter.md documents the new keys and the two new commands --------------------------------------------------------------------
has "project-adapter.md documents moments" '(tracker[.]|`)moments' "$ad"
has "project-adapter.md documents writes" '(tracker[.]|`)writes' "$ad"
has "project-adapter.md documents sizes" '(tracker[.]|`)sizes' "$ad"
has "project-adapter.md documents search" '(tracker[.]|`)search' "$ad"
hasf "project-adapter.md documents tracker-moment" 'tracker-moment' "$ad"
hasf "project-adapter.md documents release-items" 'release-items' "$ad"
has "project-adapter.md names the three write modes" '`auto`.{0,'"$GAP_SENTENCE"'}`ask`.{0,'"$GAP_SENTENCE"'}`never`|`ask`.{0,'"$GAP_SENTENCE"'}`never`.{0,'"$GAP_SENTENCE"'}`auto`' "$ad"
has "project-adapter.md names owner: values" '`owner:' "$ad"
hasf "project-adapter.md documents move" '`move' "$ad"
hasf "project-adapter.md documents statuses" '`statuses`' "$ad"

# --- the template AGENTS.md has a "Task tracking" section, and the default project stays within the byte budget ----------------------------
tagents="$src/kit/templates/project/AGENTS.md"
if [ -f "$tagents" ]; then
  has "template AGENTS.md: a Task tracking section" '^## Task tracking$' "$(cat "$tagents")"
  tt="$(awk '/^## Task tracking$/ { f = 1; print; next } f && /^## / { exit } f { print }' "$tagents")"
  tb="$(printf '%s\n' "$tt" | wc -c | tr -d ' ')"
  [ "$tb" -gt "$TRACKING_MIN_BYTES" ] || { echo "  template AGENTS.md: the Task tracking section is empty ($tb bytes)"; fails=$((fails+1)); }
  [ "$tb" -lt "$TRACKING_MAX_BYTES" ] || { echo "  template AGENTS.md: the Task tracking section is $tb bytes: keep it under $TRACKING_MAX_BYTES"; fails=$((fails+1)); }
  slots="$(grep -o '<[^<>]*>' <<<"$tt" | wc -l | tr -d ' ')"
  [ "$slots" -ge "$TRACKING_MIN_SLOTS" ] || { echo "  template AGENTS.md: the Task tracking section has $slots slots for /scaffold to fill: want at least $TRACKING_MIN_SLOTS (name, how an item is filed, write mode, slice, size map, moments)"; fails=$((fails+1)); }
  budget="$(jq -r '.project_agents_bytes' "$src/kit/budgets.json")"   # doctor --project measures wc -c of a project's AGENTS.md against it
  total="$(wc -c <"$tagents" | tr -d ' ')"
  [ "$total" -le "$budget" ] || { echo "  template AGENTS.md is $total bytes: the default project must stay within project_agents_bytes ($budget)"; fails=$((fails+1)); }
else
  echo "  template AGENTS.md is missing"; fails=$((fails+1))
fi

# --- the old status name `todo` is gone from the flow: `todo`, status:todo, S is todo --------------------------------------------
hits="$(cd "$src" && grep -rnIE -- '`todo`|status:todo|S is todo' kit/docs kit/skills kit/agents kit/templates 2>/dev/null | grep -v 'kit/docs/vetting-log.md' | cut -c1-120 || true)"
[ -z "$hits" ] || { echo "  the old status name todo is still in the kit:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }

# --- `new` and `create` -----------------------------------------------------------------------------------------------------
# project-adapter.md describes both commands, and each adapter's header lists them. A command is named in backticks: `new [SIZE]`,
# `create NAME ACCOUNT VISIBILITY`. (`create-slice` and `create_slice` are other commands: the pattern needs a space, a bracket or a
# closing backtick after the word.)
newl="$(grep -E '`new( |`|\[)' "$adapter" || true)"
[ -n "$newl" ] || { echo "  project-adapter.md: no line names the \`new\` command"; fails=$((fails+1)); }
has "project-adapter.md: new takes an optional SIZE" 'SIZE|XS' "$(grep -E 'SIZE|XS' <<<"$newl" || true)"
has "project-adapter.md: new files the item as backlog" 'backlog' "$newl"
has "project-adapter.md: new reads the title from stdin" 'title' "$newl"
has "project-adapter.md: new reads stdin" 'stdin' "$newl"
has "project-adapter.md: new prints the new id on the last line" 'last line' "$newl"
createl="$(grep -E '`create( |`|\[)' "$adapter" || true)"
[ -n "$createl" ] || { echo "  project-adapter.md: no line names the \`create\` command"; fails=$((fails+1)); }
for w in NAME ACCOUNT VISIBILITY; do hasf "project-adapter.md: create names $w" "$w" "$createl"; done
has "project-adapter.md: create adds origin" 'origin' "$createl"
has "project-adapter.md: create never pushes" 'never push|does not push|do not push|not push|no push|without push|nothing is pushed' "$createl"
has "project-adapter.md: create names the word me" '`me`' "$createl"
has "project-adapter.md: create names private and public" 'private' "$createl"
has "project-adapter.md: create names public" 'public' "$createl"
has "project-adapter.md: a code host without a remote prints a none line for create" 'none' "$createl"
cmd_listed() {   # cmd_listed FILE WORD: the header comment of FILE lists WORD as a command (an indented line starting with it)
  awk '/^#/ { print; next } { exit }' "$1" | found -E "^#[[:space:]]+$2([[:space:]]|\$)"
}
for f in trackers/github.sh trackers/template.sh trackers/file.sh; do
  cmd_listed "$src/kit/templates/project/$f" new || { echo "  $f: the header does not list the new command"; fails=$((fails+1)); }
done
for f in code-hosts/github.sh code-hosts/git.sh code-hosts/template.sh; do
  cmd_listed "$src/kit/templates/project/$f" create || { echo "  $f: the header does not list the create command"; fails=$((fails+1)); }
done
# the "Never" list at the top of code-hosts/github.sh: create adds origin to the repository's own git config and nothing else
never="$(awk '/^# Never/ { f = 1 } f && /^set -/ { exit } f { print }' "$src/kit/templates/project/code-hosts/github.sh")"
[ -n "$never" ] || { echo "  code-hosts/github.sh: no Never list in the header"; fails=$((fails+1)); }
has "code-hosts/github.sh Never list: names create" 'create' "$never"
has "code-hosts/github.sh Never list: create adds origin" 'origin' "$never"
has "code-hosts/github.sh Never list: in the repository's own git config" 'config' "$never"

# --- slices that live only in the handoff folder ---------------------------------------------
# In mode `never`, or after the owner's no in `ask`, a slice is not filed: it gets the local id <N>.<k>, lives only in the handoff
# folder, and no moment is announced for it. The `Slices:` line of the handoff for the last check lists only the slices filed in the
# tracker, so release-items sees the filed slice ids it must leave out and nothing else.
for f in "$src/kit/skills/build/SKILL.md" "$stages"; do
  t="$(cat "$f")"; n="${f#"$src"/}"
  hasf "$n: the Slices: line lists only the filed slices" 'only the slices filed in the tracker' "$t"
  grep -F -- '(local)' <<<"$t" | found -F 'get no moment' || { echo "  $n: no line says that a slice marked (local) 'gets no moment' ('(local)' and 'get no moment' on one line)"; fails=$((fails+1)); }
  grep -F -- 'only the slices filed in the tracker' <<<"$t" | found -F 'Slices:' || { echo "  $n: 'only the slices filed in the tracker' is not on a line that names the Slices: line"; fails=$((fails+1)); }
done
nsl="$(row 'next-step STAGE N' "$adapter")"
hasf "project-adapter.md next-step bullet: tracker.size is read only without a Size line" 'without a `Size:` line' "$nsl"
hasf "project-adapter.md next-step bullet: names tracker.size" 'tracker.size' "$nsl"

# --- what is local is marked, never guessed from an id ------------------------------------------------------------------
# The file tracker files slices as <N>.<k> too, so the shape of an id says nothing. A slice is local only when the planning handoff's
# build order marks it `(local)`; such a slice gets no moment.
for f in "$src/kit/skills/build/SKILL.md" "$src/kit/skills/planning/SKILL.md" "$src/kit/skills/playtest/SKILL.md" "$src/kit/skills/release/SKILL.md" "$stages"; do
  n="${f#"$src"/}"
  if grep -F -- '<N>.<k>' "$f" | found -F 'get no moment'; then echo "  $n: a line says that <N>.<k> slices get no moment (the file tracker files <N>.<k> slices)"; fails=$((fails+1)); fi
  if grep -i 'local' "$f" | found -Ei 'id shape|shape of (the|an|its|a) id|shaped like|id looks like|looks like `?<N>|id of the form|an id like'; then
    echo "  $n: a line says that the shape of an id decides what is local"; fails=$((fails+1)); fi
done

# --- a local XL child ---------------------------------------------------------------------------------------------------
# With tracker writes off (mode `never`, or a no in `ask`) the children of an XL get local ids <N>.<k>. A local child skips
# `tracker.show` (it has no tracker item), takes its title and brief from the parent's planning handoff, and gets no moment.
for f in "$src/kit/skills/planning/SKILL.md" "$src/kit/skills/build/SKILL.md" "$stages"; do
  t="$(cat "$f")"; n="${f#"$src"/}"
  hasf "$n: a local child skips tracker.show" 'skips `tracker.show`' "$t"
  hasf "$n: a local child takes its title and brief from the parent's planning handoff" "from the parent's planning handoff" "$t"
  grep -F -- 'local child' <<<"$t" | found -F 'no moment' || { echo "  $n: no line says that a local child gets 'no moment' ('local child' and 'no moment' on one line)"; fails=$((fails+1)); }
done

# --- `done` is not a status the kit names any more -------------------------------------------------------------------------
# After the item's `released` moment is the wording; "is `done`" and "after `done`" are the old status.
for f in "$adapter" "$src/kit/templates/project/AGENTS.md" "$src/kit/skills/playtest/references/overview.md"; do
  n="${f#"$src"/}"
  for pat in 'is `done`' 'after `done`'; do
    if grep -Fq -- "$pat" "$f"; then echo "  $n: still says '$pat'"; fails=$((fails+1)); fi
  done
done

# --- round 3 ------------------------------------------------------------------------------------------------------------------------------
# A local child (an item marked `(local)` in its parent's build order) gets no moment, in every stage that announces one.
for f in "$src/kit/skills/playtest/SKILL.md" "$src/kit/skills/release/SKILL.md"; do
  n="${f#"$src"/}"
  grep -F -- 'local child' "$f" | found -F 'no moment' || { echo "  $n: no line says that a local child gets 'no moment' ('local child' and 'no moment' on one line)"; fails=$((fails+1)); }
done
# Only the `(local)` mark decides what is local: tracker writes being off is not a test the stage makes.
for f in "$src/kit/skills/planning/SKILL.md" "$src/kit/skills/build/SKILL.md" "$stages"; do
  n="${f#"$src"/}"
  if grep -F -- 'local' "$f" | found -F 'writes are off'; then echo "  $n: a line decides what is local by 'writes are off' (only the (local) mark decides)"; fails=$((fails+1)); fi
done
# In `ask`, one inline question covers all of an item's slices; after a no, every later slice of the item is local too. Otherwise a no
# on slice 1 (local id 12.1) and a later yes on slice 2 would give the file tracker's 12.1 a second time.
for f in "$src/kit/skills/planning/SKILL.md" "$stages"; do
  t="$(cat "$f")"; n="${f#"$src"/}"
  hasf "$n: in ask one question covers the item's slices" "one question covers all of the item's slices" "$t"
  grep -F -- 'every later slice' <<<"$t" | found -F 'local' || { echo "  $n: no line says that after a no every later slice is local ('every later slice' and 'local' on one line)"; fails=$((fails+1)); }
done
grep -F -- 'local child' "$src/kit/skills/planning/SKILL.md" | found -F 'no `tracker.create_slice` call' ||
  { echo "  kit/skills/planning/SKILL.md: no line says that a local child makes no \`tracker.create_slice\` call"; fails=$((fails+1)); }

[ "$fails" -eq 0 ] || exit 1
exit 0
