#!/usr/bin/env bash
# Tests for run.sh: fake profiles, kit checkouts with a local origin, and projects; check what the hook says.
# Run directly or through kit/bin/doctor. Exit code = number of failures.
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_UPDATE_CHECK_STATE="$tmp/state.json"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"; export GIT_CONFIG_NOSYSTEM=1
git config --global user.email t@example.com; git config --global user.name t; git config --global init.defaultBranch main
unset AGENT_KIT_UPDATE_CHECK AGENT_KIT_SETTINGS
export AGENT_KIT_MODEL_REFRESH=off
fails=0
prof="$tmp/profile"; mkdir -p "$prof/.agent-kit"; export CLAUDE_CONFIG_DIR="$prof"
proj="$tmp/project"; mkdir -p "$proj"

# run [CWD]: prints the hook's output; checks exit 0 and valid JSON.
run() {
  local out rc
  out="$(jq -nc --arg c "${1:-$proj}" '{hook_event_name: "SessionStart", source: "startup", cwd: $c}' | { bash "$here/run.sh"; rc=$?; cat >/dev/null; exit "$rc"; })"; rc=$?   # the hook may end before it reads
  [ "$rc" = 0 ] || { echo "  exit $rc"; fails=$((fails + 1)); }
  [ -z "$out" ] || jq -e . >/dev/null 2>&1 <<<"$out" || { echo "  not JSON: $out"; fails=$((fails + 1)); }
  printf '%s' "$out"
}
says()   { local o; o="$(run "${3:-$proj}")"; case "$o" in *"$2"*) ;; *) echo "  $1: want '$2', got: ${o:-nothing}"; fails=$((fails + 1)) ;; esac; }
silent() { local o; o="$(run "${2:-$proj}")"; [ -z "$o" ] || { echo "  $1: want nothing, got: $o"; fails=$((fails + 1)); }; }

# No manifest, no project files: nothing.
silent "no manifest"

# A profile installed from a checkout with an origin.
git init -q --bare "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/starter" 2>/dev/null
mkdir -p "$tmp/starter/kit"; echo one >"$tmp/starter/kit/a"
git -C "$tmp/starter" add -A; git -C "$tmp/starter" commit -qm one; git -C "$tmp/starter" push -q origin main 2>/dev/null
manifest() { jq -n --arg k "$1" --arg r "$2" --arg rel "${3:-}" --arg s "${4:-}" \
  '{kit: $k, kit_rev: $r} + (if $rel == "" then {} else {release: $rel} end) + (if $s == "" then {} else {source: $s} end)' >"$prof/.agent-kit/manifest.json"; }
manifest "$tmp/starter/kit" "$(git -C "$tmp/starter" rev-parse --short HEAD)"
silent "checkout, installed at HEAD, origin same"

# Pulled (a new local commit) without rerunning install.
echo two >"$tmp/starter/kit/a"; git -C "$tmp/starter" commit -qam two
says "pulled, not installed" "changed since the last install"
says "pulled, not installed: names install" "kit/bin/install --profile $prof"
manifest "$tmp/starter/kit" "$(git -C "$tmp/starter" rev-parse --short HEAD)"
git -C "$tmp/starter" push -q origin main 2>/dev/null

# Origin is ahead: another clone pushes. The answer is asked once a day, so clear the state first.
git clone -q "$tmp/origin.git" "$tmp/other" 2>/dev/null
echo three >"$tmp/other/kit/a"; git -C "$tmp/other" commit -qam three; git -C "$tmp/other" push -q origin main 2>/dev/null
rm -f "$AGENT_KIT_UPDATE_CHECK_STATE"
says "origin ahead" "newer version of the kit is on GitHub"
says "origin ahead: names pull" "git -C $tmp/starter pull --ff-only"
# Within a day the stored answer is used: origin gone still reports it.
mv "$tmp/origin.git" "$tmp/origin.moved"
says "origin ahead, cached" "newer version of the kit is on GitHub"
# After a day it asks again; offline means no remote line, and the hook still ends at once.
jq '.[] |= (.at = 0)' "$AGENT_KIT_UPDATE_CHECK_STATE" >"$tmp/s" && mv "$tmp/s" "$AGENT_KIT_UPDATE_CHECK_STATE"
silent "origin unreachable"
mv "$tmp/origin.moved" "$tmp/origin.git"
# Local ahead of origin (an unpushed commit already installed): not behind.
rm -f "$AGENT_KIT_UPDATE_CHECK_STATE"
git -C "$tmp/starter" pull -q --ff-only 2>/dev/null
echo four >"$tmp/starter/kit/a"; git -C "$tmp/starter" commit -qam four
manifest "$tmp/starter/kit" "$(git -C "$tmp/starter" rev-parse --short HEAD)"
silent "local ahead of origin"

# A profile installed from a release copy, with the checkout it came from as source.
git init -q "$tmp/src"; mkdir -p "$tmp/src/kit"; echo x >"$tmp/src/kit/x"
git -C "$tmp/src" add -A; git -C "$tmp/src" commit -qm x
git -C "$tmp/src" tag v1.0.0; git -C "$tmp/src" tag v1.1.0-rc1
rm -f "$AGENT_KIT_UPDATE_CHECK_STATE"
manifest "$tmp/rel/v1.0.0/kit" abc1234 v1.0.0 "$tmp/src"
silent "release: only an rc is newer"
git -C "$tmp/src" tag v1.1.0
says "release behind" "v1.1.0 is out"
says "release behind: names update" "$tmp/src/kit/bin/update --profile $prof --tag v1.1.0"
# An account of the agent-kit command is told to run that command.
mkdir -p "$HOME/.config/agent-kit"
printf 'claude-main\tclaude\t%s\n' "$prof" >"$HOME/.config/agent-kit/accounts.tsv"
says "release behind, an account" "v1.1.0 is out. Run: agent-kit update"
printf 'claude-main\tclaude\t%s-other\n' "$prof" >"$HOME/.config/agent-kit/accounts.tsv"
says "release behind, not an account" "$tmp/src/kit/bin/update --profile $prof --tag v1.1.0"
rm -f "$HOME/.config/agent-kit/accounts.tsv"
manifest "$tmp/rel/v1.1.0-rc1/kit" abc1234 v1.1.0-rc1 "$tmp/src"
says "rc behind the final" "v1.1.0 is out"
git -C "$tmp/src" tag v1.2.0-rc3
manifest "$tmp/rel/v1.2.0-rc2/kit" abc1234 v1.2.0-rc2 "$tmp/src"
says "rc behind an rc" "v1.2.0-rc3 is out"
# rc84 is newer than rc9: the number after rc sorts as a number, not as text.
git -C "$tmp/src" tag v1.2.0-rc9; git -C "$tmp/src" tag v1.2.0-rc84
manifest "$tmp/rel/v1.2.0-rc84/kit" abc1234 v1.2.0-rc84 "$tmp/src"
silent "rc84 is not behind rc9"
manifest "$tmp/rel/v1.2.0-rc9/kit" abc1234 v1.2.0-rc9 "$tmp/src"
says "rc9 is behind rc84" "v1.2.0-rc84 is out"
git -C "$tmp/src" tag -d v1.2.0-rc9 v1.2.0-rc84 >/dev/null
manifest "$tmp/rel/v1.2.0-rc3/kit" abc1234 v1.2.0-rc3 "$tmp/src"
silent "release up to date"
manifest "$tmp/rel/v1.0.0/kit" abc1234 v1.0.0
silent "release without source"

# Project checks run on the session's folder.
cat >"$proj/.mcp.json" <<'EOF'
{"mcpServers": {"playwright": {"command": "npx", "args": ["--no", "playwright-mcp", "--browser", "chromium"]}}}
EOF
says "project misses a step" "npm-playwright-separator"
says "project fix shown" 'add \"--\" to args right after \"--no\"'
says "both channels" '"systemMessage"'
jq '.mcpServers.playwright.args |= (.[0:1] + ["--"] + .[1:])' "$proj/.mcp.json" >"$tmp/m" && mv "$tmp/m" "$proj/.mcp.json"
silent "project fixed"
silent "folder that is gone" "$tmp/nope"

# Probe and off.
AGENT_KIT_UPDATE_CHECK=probe says "probe" "update-check: probe"
o="$(AGENT_KIT_UPDATE_CHECK=probe run)"; case "$o" in *systemMessage*) echo "  probe with nothing wrong shows the user a line"; fails=$((fails + 1)) ;; esac
manifest "$tmp/starter/kit" "$(git -C "$tmp/starter" rev-parse --short HEAD)"
echo two >"$tmp/starter/kit/a"; git -C "$tmp/starter" commit -qam five
AGENT_KIT_UPDATE_CHECK=off silent "off"
AGENT_KIT_UPDATE_CHECK=probe says "probe with a finding" "changed since the last install"

# Model refresh: the hook says a changed ID, and fails open when resolve-models breaks. The hook runs the kit it sits in, so a
# copy of its layout (bin/lib.sh, the hook, a stub resolve-models) is used.
readonly STUB_FAIL=7
fake="$tmp/fakekit"; mkdir -p "$fake/bin/models" "$fake/hooks/update-check"
cp "$here/../../bin/lib.sh" "$fake/bin/lib.sh"; cp "$here/run.sh" "$fake/hooks/update-check/run.sh"
here_real="$here"; here="$fake/hooks/update-check"
manifest "$tmp/starter/kit" "$(git -C "$tmp/starter" rev-parse --short HEAD)"
printf '#!/bin/sh\necho "sol: A -> B"\n' >"$fake/bin/models/resolve-models"; chmod +x "$fake/bin/models/resolve-models"
unset AGENT_KIT_MODEL_REFRESH
says "model change reported" "Model update: sol: A -> B"
says "model change: lookups wording" "Tier lookups use it from now on."
AGENT_KIT_MODEL_REFRESH=on says "model refresh on" "Model update: sol: A -> B"
AGENT_KIT_MODEL_REFRESH=off silent "model refresh off"
printf '#!/bin/sh\nexit 1\n' >"$fake/bin/models/resolve-models"
silent "resolve-models fails"
printf '#!/bin/sh\nprintf "\\001\\002 garbage {{{\\n"\nexit '"$STUB_FAIL"'\n' >"$fake/bin/models/resolve-models"
o="$(run)"; case "$o" in "" | "{"*) ;; *) echo "  garbage from resolve-models: unexpected output: $o"; fails=$((fails + 1)) ;; esac
here="$here_real"
export AGENT_KIT_MODEL_REFRESH=off   # the real resolve-models would write into the file AGENT_KIT_RESOLVED names

# --- The owner's update_notice_after_days: the newer-version line is held. Time moves by editing the record. ---
readonly DAY_SECONDS=86400
readonly HOLD_DAYS=3
readonly CAP_DAYS=14
readonly OVER_CAP_DAYS=30
readonly STREAM_STEP_DAYS=2
readonly STREAM_STEPS=6   # STREAM_STEPS * STREAM_STEP_DAYS stays under CAP_DAYS, one more step reaches it
readonly FAR_DAYS=1000
readonly QUOTED_DAYS='"3"' FRACTION_DAYS=1.5 ARRAY_DAYS='[3]' ARRAY_FILE='[3]' NUMBER_RECORD=7
SETTINGS="$HOME/.config/agent-kit/settings.json"; mkdir -p "$(dirname "$SETTINGS")"
hold() { printf '{"update_notice_after_days": %s}\n' "$1" >"$SETTINGS"; }   # hold JSON-VALUE
key="notice:$prof"
fail() { echo "  $*"; fails=$((fails + 1)); }
record() { jq -r --arg k "$key" --arg f "$1" '.[$k][$f] // ""' "$AGENT_KIT_UPDATE_CHECK_STATE" 2>/dev/null; }
edit_state() { jq --arg k "$key" "$@" "$AGENT_KIT_UPDATE_CHECK_STATE" >"$tmp/s" && mv "$tmp/s" "$AGENT_KIT_UPDATE_CHECK_STATE"; }
# pass DAYS: that much time has gone by for this profile's record, and the cached answers are old.
pass() { edit_state --argjson s "$(($1 * DAY_SECONDS))" \
  '(if .[$k] then .[$k].newest_since -= $s | .[$k].behind_since -= $s else . end) | with_entries(if (.value | type) == "object" and (.value | has("at")) then .value.at = 0 else . end)'; }
ages() {   # ages NEWEST-DAYS BEHIND-DAYS: the record's two clocks, in days before now
  local now; now="$(date +%s)"
  edit_state --argjson n "$((now - $1 * DAY_SECONDS))" --argjson b "$((now - $2 * DAY_SECONDS))" '.[$k].newest_since = $n | .[$k].behind_since = $b'
}
held() {   # held LABEL TEXT: the output lacks TEXT
  local o; o="$(run)"; case "$o" in *"$2"*) fail "$1: want '$2' held, got: $o" ;; esac
}
recent() {   # recent LABEL FIELD: the record's FIELD is a time of the last day, not in the future
  local v now; v="$(record "$2")"; now="$(date +%s)"
  case "$v" in '' | *[!0-9.]*) fail "$1: $2 is not a time of now: '$v'"; return ;; esac
  { [ "${v%.*}" -le "$now" ] && [ "${v%.*}" -gt $((now - DAY_SECONDS)) ]; } || fail "$1: $2 is not a time of now: '$v'"
}

# A release copy. The commit and tag dates are old: only the first session that finds the version counts.
rel="$tmp/relsrc"; git init -q "$rel"; mkdir -p "$rel/kit"; echo x >"$rel/kit/x"; git -C "$rel" add -A
GIT_COMMITTER_DATE="2020-01-01T00:00:00Z" GIT_AUTHOR_DATE="2020-01-01T00:00:00Z" git -C "$rel" commit -qm x
git -C "$rel" tag v1.0.0; git -C "$rel" tag v1.1.0
release_at() { manifest "$tmp/rel/$1/kit" abc1234 "$1" "$rel"; }
fresh() { rm -f "$AGENT_KIT_UPDATE_CHECK_STATE"; release_at v1.0.0; }

fresh; rm -f "$SETTINGS"; says "no settings file: shown at once" "v1.1.0 is out"
[ -z "$(record newest_since)" ] || fail "no settings file: a notice record was written"
for v in 0 "$QUOTED_DAYS" -1 "$FRACTION_DAYS" true false null "$ARRAY_DAYS" '{}'; do
  fresh; hold "$v"; says "bad or zero value $v: shown at once" "v1.1.0 is out"
  [ -z "$(record newest_since)" ] || fail "value $v: a notice record was written"
done
for body in 'not json' "$ARRAY_FILE" '{"other": 1}'; do
  fresh; printf '%s\n' "$body" >"$SETTINGS"; says "file '$body': shown at once" "v1.1.0 is out"
done
hold "$HOLD_DAYS"; mv "$SETTINGS" "$tmp/alt.json"; fresh
AGENT_KIT_SETTINGS="$tmp/alt.json" silent "AGENT_KIT_SETTINGS names the file"
fresh; says "AGENT_KIT_SETTINGS unset, no default file" "v1.1.0 is out"

hold "$HOLD_DAYS"; fresh
silent "first sight of a release"
[ "$(record installed)" = v1.0.0 ] || fail "record installed: '$(record installed)'"
[ "$(record newest)" = v1.1.0 ] || fail "record newest: '$(record newest)'"
recent "first sight" newest_since; recent "first sight" behind_since
pass $((HOLD_DAYS - 1)); silent "one day short"
pass 1; says "known for the days set" "v1.1.0 is out"
says "keeps showing until updated" "v1.1.0 is out"
git -C "$rel" tag v1.2.0
silent "a newer tag restarts the clock"
[ "$(record newest)" = v1.2.0 ] || fail "newer tag: record newest '$(record newest)'"
pass "$HOLD_DAYS"; says "the newer tag, aged" "v1.2.0 is out"

# A release candidate does not count for a final release, so it restarts nothing.
git -C "$rel" tag -d v1.2.0 >/dev/null; fresh; silent "rc case: first sight"
pass $((HOLD_DAYS - 1)); git -C "$rel" tag v1.3.0-rc1
silent "rc case: still held"; pass 1; says "rc case: aged" "v1.1.0 is out"
git -C "$rel" tag -d v1.3.0-rc1 >/dev/null

# An offline day, where the newest local tag is older than the recorded one, restarts nothing.
git -C "$rel" tag v1.2.0; fresh; silent "offline day: first sight"
pass $((HOLD_DAYS - 1)); since="$(record newest_since)"; behind="$(record behind_since)"
git -C "$rel" tag -d v1.2.0 >/dev/null; run >/dev/null
{ [ -n "$since" ] && [ "$(record newest_since)" = "$since" ] && [ "$(record behind_since)" = "$behind" ] && [ "$(record newest)" = v1.2.0 ]; } ||
  fail "offline day changed the record: newest '$(record newest)' since $(record newest_since), was $since"
git -C "$rel" tag v1.2.0; pass 1; says "offline day: then aged" "v1.2.0 is out"
git -C "$rel" tag -d v1.2.0 >/dev/null

# A steady stream of releases: held, but never longer than the cap after the first missed one.
fresh; silent "stream: first"
i=1
while [ "$i" -le "$STREAM_STEPS" ]; do
  pass "$STREAM_STEP_DAYS"; git -C "$rel" tag "v2.$i.0"; silent "stream: held at step $i"; i=$((i + 1))
done
pass "$STREAM_STEP_DAYS"; git -C "$rel" tag v2.99.0; says "stream: shown at the cap" "v2.99.0 is out"
git -C "$rel" tag v2.100.0; says "stream: shown from then on" "v2.100.0 is out"
# Another release installed that is still behind restarts the cap.
release_at v1.1.0; held "installed a release still behind" "v2.100.0 is out"
recent "installed a release still behind" behind_since
for t in $(git -C "$rel" tag --list 'v2.*'); do git -C "$rel" tag -d "$t" >/dev/null; done

# Days above the cap act as the cap.
hold "$OVER_CAP_DAYS"; fresh; silent "above the cap: first sight"
ages $((CAP_DAYS - 1)) $((CAP_DAYS - 1)); silent "above the cap: a day short"
ages "$CAP_DAYS" "$CAP_DAYS"; says "above the cap: shown at 14 days" "v1.1.0 is out"

# The record is per profile.
hold "$HOLD_DAYS"; fresh; silent "first profile"; pass "$HOLD_DAYS"; says "first profile aged" "v1.1.0 is out"
prof2="$tmp/profile2"; mkdir -p "$prof2/.agent-kit"; cp "$prof/.agent-kit/manifest.json" "$prof2/.agent-kit/"
CLAUDE_CONFIG_DIR="$prof2" silent "second profile has its own clock"
jq -e --arg a "$key" --arg b "notice:$prof2" 'has($a) and has($b)' "$AGENT_KIT_UPDATE_CHECK_STATE" >/dev/null 2>&1 || fail "want one notice record per profile"

# A broken record or a time in the future starts again from now.
for broken in '"rubbish"' '{"installed": "v1.0.0", "newest": "v1.1.0", "newest_since": "x", "behind_since": []}' "$NUMBER_RECORD" '{}'; do
  fresh; silent "broken record: setup"; edit_state --argjson b "$broken" '.[$k] = $b'
  silent "broken record $broken"; recent "broken record $broken" newest_since; recent "broken record $broken" behind_since
done
fresh; silent "future: setup"; ages "-$FAR_DAYS" "-$FAR_DAYS"
silent "times in the future"; recent "future" newest_since; recent "future" behind_since

# When the record cannot be written, the line shows as today.
fresh; : >"$tmp/plainfile"
AGENT_KIT_UPDATE_CHECK_STATE="$tmp/plainfile/x/state.json" says "state cannot be written" "v1.1.0 is out"

# A state path that names a folder cannot be written: mv would move the file into it and the record never be read back.
fresh; mkdir -p "$tmp/statedir"; ln -sfn "$tmp/statedir" "$tmp/statelink"
for s in "$tmp/statedir" "$tmp/statelink"; do
  AGENT_KIT_UPDATE_CHECK_STATE="$s" says "state names a folder ($s)" "v1.1.0 is out"
done

# From a release candidate to a stable install: the candidate is no longer the newest version.
hold "$HOLD_DAYS"; fresh; git -C "$rel" tag v9.0.0-rc1; release_at v1.0.0-rc1
silent "rc to stable: first sight"
pass "$STREAM_STEP_DAYS"; git -C "$rel" tag -d v9.0.0-rc1 >/dev/null; git -C "$rel" tag v1.5.0; release_at v1.4.0
silent "rc to stable: the stable version is first seen"
[ "$(record newest)" = v1.5.0 ] || fail "rc to stable: record newest '$(record newest)'"
pass $((HOLD_DAYS - 1)); silent "rc to stable: one day short"
pass 1; says "rc to stable: aged" "v1.5.0 is out"
git -C "$rel" tag -d v1.5.0 >/dev/null

# Only the newer-version line is held.
fresh
cat >"$proj/.mcp.json" <<'JSON'
{"mcpServers": {"playwright": {"command": "npx", "args": ["--no", "playwright-mcp", "--browser", "chromium"]}}}
JSON
o="$(AGENT_KIT_UPDATE_CHECK=probe run)"
case "$o" in *"v1.1.0 is out"*) fail "held line shown next to others: $o" ;; esac
case "$o" in *npm-playwright-separator*) ;; *) fail "project check line lost while held: $o" ;; esac
case "$o" in *"update-check: probe"*) ;; *) fail "probe line lost while held: $o" ;; esac
rm -f "$proj/.mcp.json"
full="$tmp/fullkit"; mkdir -p "$full/hooks"; cp -R "$here/../../bin" "$full/bin"; cp -R "$here" "$full/hooks/update-check"
printf '#!/bin/sh\necho "sol: A -> B"\n' >"$full/bin/models/resolve-models"
fresh; here="$full/hooks/update-check"
o="$(AGENT_KIT_MODEL_REFRESH=on run)"; here="$here_real"
case "$o" in *"v1.1.0 is out"*) fail "held line shown next to a model update: $o" ;; esac
case "$o" in *"Model update: sol: A -> B"*) ;; *) fail "model update lost while held: $o" ;; esac

# A checkout: the version is origin's HEAD commit.
git init -q --bare "$tmp/o2.git"; git clone -q "$tmp/o2.git" "$tmp/co" 2>/dev/null
mkdir -p "$tmp/co/kit"; echo one >"$tmp/co/kit/a"; git -C "$tmp/co" add -A; git -C "$tmp/co" commit -qm one; git -C "$tmp/co" push -q origin main 2>/dev/null
git clone -q "$tmp/o2.git" "$tmp/pusher" 2>/dev/null
installed_head() { manifest "$tmp/co/kit" "$(git -C "$tmp/co" rev-parse --short HEAD)"; }
n=0
upstream() { n=$((n + 1)); echo "u$n" >"$tmp/pusher/kit/a"; git -C "$tmp/pusher" commit -qam "u$n"; git -C "$tmp/pusher" push -q origin main 2>/dev/null; }
newer="newer version of the kit is on GitHub"
hold "$HOLD_DAYS"; rm -f "$AGENT_KIT_UPDATE_CHECK_STATE"; installed_head; upstream
silent "checkout: first sight"
[ "$(record newest)" = "$(git -C "$tmp/pusher" rev-parse HEAD)" ] || fail "checkout: record newest '$(record newest)'"
silent "checkout: cached answer, same version"
pass $((HOLD_DAYS - 1)); silent "checkout: one day short"
pass 1; says "checkout: aged" "$newer"
says "checkout: keeps showing" "$newer"
upstream; pass 0; silent "checkout: another commit restarts the clock"
pass "$HOLD_DAYS"; says "checkout: that commit, aged" "$newer"
# Offline: the record stays and nothing is printed.
upstream; pass 0; silent "checkout: new commit"; newest="$(record newest)"; since="$(record newest_since)"
mv "$tmp/o2.git" "$tmp/o2.moved"; pass 0; silent "checkout offline"
{ [ -n "$newest" ] && [ "$(record newest)" = "$newest" ] && [ "$(record newest_since)" = "$since" ]; } || fail "checkout offline changed the record"
mv "$tmp/o2.moved" "$tmp/o2.git"
# The steady stream and the cap.
rm -f "$AGENT_KIT_UPDATE_CHECK_STATE"; silent "checkout stream: first"
i=1
while [ "$i" -le "$STREAM_STEPS" ]; do
  pass "$STREAM_STEP_DAYS"; upstream; silent "checkout stream: held at step $i"; i=$((i + 1))
done
pass "$STREAM_STEP_DAYS"; upstream; says "checkout stream: shown at the cap" "$newer"
# A local commit that leaves it behind does not restart the cap; the changed-install line still shows.
ages $((HOLD_DAYS - 1)) "$((CAP_DAYS + STREAM_STEP_DAYS))"
echo local >"$tmp/co/kit/local"; git -C "$tmp/co" add -A; git -C "$tmp/co" commit -qm local
says "checkout: local commit keeps the cap" "$newer"
says "checkout: local commit reports the install" "changed since the last install"
installed_head
# Held newer-version line next to the changed-install line.
rm -f "$AGENT_KIT_UPDATE_CHECK_STATE"
echo local2 >"$tmp/co/kit/local"; git -C "$tmp/co" commit -qam local2
says "checkout held: the install line shows" "changed since the last install"
held "checkout held: newer line" "$newer"
# Up to date with a known origin clears the record.
git -C "$tmp/co" fetch -q origin; git -C "$tmp/co" reset -q --hard origin/main; installed_head; pass 0
silent "checkout up to date"
jq -e --arg k "$key" 'has($k) | not' "$AGENT_KIT_UPDATE_CHECK_STATE" >/dev/null 2>&1 || fail "up to date: the record stays"
rm -f "$SETTINGS"

exit "$fails"
