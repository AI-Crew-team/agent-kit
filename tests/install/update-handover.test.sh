#!/usr/bin/env bash
# update hands a profile to a release that lacks the guard: the kit's own hook entries that release cannot run come out
# first (Codex would refuse every call), the person's entries stay, going forward and uninstalling leaves nothing, and a
# hand-over that fails puts the entries back or says that the profile has no guard. Fake kit, made-up older releases and
# fake homes under mktemp; never a real tool folder, no model run.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/fake-kit.sh"
source "$(dirname "$0")/../lib/dead-run.sh"
readonly EXIT_CONFLICT=1 T3_NAME_CHARS=64
readonly GUARDLESS_PAIRS=2   # the targets the made-up old release gives no hooks file: codex and grok
# The places of the groups in Codex's hooks.json: the person's, the kit's, the connector's.
readonly OURS_AT=1 CONNECTOR_AT=2
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
export AGENT_KIT_KILL_GUARD_LOG="$tmp/kg.jsonl"
export AGENT_KIT_RELEASES="$tmp/releases"
kit="$tmp/kit"; brain="$tmp/brain"
fake_kit "$kit" "$brain"

# --- the releases --------------------------------------------------------------------------------------------------
# v1.0.0: a release from before command-guard. Codex and Grok get no hooks file from it; Antigravity gets agy-guard.
# v1.1.0: the same, its install fails at once. v1.2.0: its install fails after it moved kit-bin. v2.0.0: the kit of today.
repo="$tmp/repo"; remote="$tmp/remote.git"; mkdir -p "$repo"
commit_release() {   # commit_release TAG
  git -C "$repo" add -A kit; git -C "$repo" commit -qm "$1"; git -C "$repo" tag "$1"
}
git init -q --bare "$remote"; git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" remote add origin "$remote"
cp -R "$kit" "$repo/kit"
old="$repo/kit"
rm -rf "$old/hooks/command-guard" "$old/hooks/lanify-reminder" "$old/hooks/leftovers" "$old/hooks/thread-leave" "$old/settings/codex" "$old/settings/grok"
mkdir -p "$old/hooks/agy-guard"; echo 'echo "{}"' >"$old/hooks/agy-guard/run.sh"
jq -n --arg c "bash '@KIT@/hooks/agy-guard/run.sh'" \
  '{"agent-kit-guard": {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $c}]}]}}' >"$old/settings/antigravity/hooks.json"
perl -pi -e 's/^(\s*"\$TARGET_(?:CODEX|GROK)"\) pairs=).*/$1"" ;;/' "$old/bin/install"
perl -pi -e 's{LIB_GUARD_RUN=hooks/command-guard/run\.sh}{LIB_GUARD_RUN=hooks/agy-guard/run.sh}; s{ \$LIB_ANTIGRAVITY_GUARD_LEGACY_RUN"$}{"}' "$old/bin/lib.sh"
[ "$(grep -c 'pairs="" ;;' "$old/bin/install")" = "$GUARDLESS_PAIRS" ] && grep -q 'LIB_GUARD_RUN=hooks/agy-guard/run.sh' "$old/bin/lib.sh" &&
  ! grep -q 'LIB_RETIRED_HOOK_PATHS=.*LEGACY_RUN' "$old/bin/lib.sh" || { echo "  the made-up old release did not take its changes"; exit 1; }
commit_release v1.0.0
cp "$old/bin/install" "$tmp/old-install"
printf '#!/usr/bin/env bash\necho "install: made to fail" >&2; exit %s\n' "$EXIT_CONFLICT" >"$old/bin/install"
commit_release v1.1.0
cat >"$old/bin/install" <<'S'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do [ "$1" != --profile ] || profile="$2"; shift; done
ln -sfn "$(cd "$(dirname "$0")" && pwd)" "$profile/kit-bin"
echo "install: made to fail halfway" >&2
S
echo "exit $EXIT_CONFLICT" >>"$old/bin/install"
commit_release v1.2.0
rm -rf "$repo/kit"; cp -R "$kit" "$repo/kit"
commit_release v2.0.0
git -C "$repo" push -q origin main v1.0.0 v1.1.0 v1.2.0 v2.0.0

up() { "$repo/kit/bin/update" --profile "$@" 2>&1; }   # up PROFILE ARGS...
drop() { "$repo/kit/bin/install" --profile "$1" --target "$2" --uninstall 2>&1; }   # drop PROFILE TARGET
runs() {   # runs FILE HOOK: how many commands run that hook
  [ -f "$1" ] || { echo 0; return; }
  jq --arg h "/hooks/$2/run.sh" '[.. | objects | .command? // empty | select(contains($h))] | length' "$1"
}
expect_runs() {   # expect_runs LABEL FILE HOOK COUNT
  local got; got="$(runs "$2" "$3")"
  [ "$got" = "$4" ] || { echo "  $1: $got commands run $3, not $4"; sed 's/^/    /' "$2" 2>/dev/null; fails=$((fails+1)); }
}
same_bytes() {   # same_bytes LABEL WANT GOT
  cmp -s "$2" "$3" || { echo "  $1:"; diff "$2" "$3" | sed 's/^/    /'; fails=$((fails+1)); }
}
no_kit_in() {   # no_kit_in LABEL HOME: no link and no file of the home leads to a release or names a kit hook
  local left
  left="$(cd "$2" && { find . -path ./.agent-kit -prune -o -type l -print; grep -rlE 'hooks/(command|agy)-guard' --exclude-dir=.agent-kit . ; })"
  [ -z "$left" ] || { echo "  $1: left of the kit: $left"; fails=$((fails+1)); }
}
settings_name() {   # settings_name PROFILE HOOK: does the manifest still record an entry that runs it
  jq --arg h "/hooks/$2/run.sh" '[.settings[].item | .. | objects | .command? // empty | select(contains($h))] | length' "$1/.agent-kit/manifest.json"
}

# --- Codex ---------------------------------------------------------------------------------------------------------
home="$tmp/codex"; mkdir -p "$home"; hooks="$home/hooks.json"
jq -n '{hooks: {PreToolUse: [{matcher: "^Bash$", hooks: [{type: "command", command: "true"}]}], UserPromptSubmit: []}}' >"$hooks"
cp "$hooks" "$tmp/codex.person.json"
out="$(up "$home" --tag v1.0.0 --target codex)"; check "codex on the old release" 0 $?
out="$(up "$home" --tag v2.0.0)"; check "codex on this release" 0 $?
expect_runs "codex guard after the update" "$hooks" command-guard 1
cp "$hooks" "$tmp/codex.guarded.json"

out="$(up "$home" --rollback --dry-run)"; check "codex rollback, dry" 0 $?
contains "the dry run names the hook it would take out" "would take" "$out"
same_bytes "the dry run changed hooks.json" "$tmp/codex.guarded.json" "$hooks"

out="$(up "$home" --rollback)"; check "codex rollback" 0 $?
expect_runs "codex guard after the rollback" "$hooks" command-guard 0
same_bytes "the person's hooks.json after the rollback" "$tmp/codex.person.json" "$hooks"
contains "says it took the hook out" "took the kit's hook out of $hooks" "$out"
contains "says there is no guard now" "without the kit's guard" "$out"
[ "$(settings_name "$home" command-guard)" = 0 ] || { echo "  the manifest still records the removed hook"; fails=$((fails+1)); }

out="$(up "$home" --tag v2.0.0)"; check "codex forward again" 0 $?
expect_runs "codex guard forward again" "$hooks" command-guard 1
out="$(drop "$home" codex)"; check "codex uninstall" 0 $?
same_bytes "the person's hooks.json after uninstall" "$tmp/codex.person.json" "$hooks"
no_kit_in "codex after uninstall" "$home"

# A hand-over that fails: the entries come back.
out="$(up "$home" --tag v2.0.0 --target codex)"; check "codex reinstall" 0 $?
cp "$hooks" "$tmp/codex.guarded.json"
out="$(up "$home" --tag v1.1.0)"; check "codex hand-over that fails" "$EXIT_CONFLICT" $?
same_bytes "hooks.json after the failed hand-over" "$tmp/codex.guarded.json" "$hooks"
contains "says it put the hook back" "put the kit's hook back" "$out"
[ "$(settings_name "$home" command-guard)" = 1 ] || { echo "  the manifest forgot the hook it put back"; fails=$((fails+1)); }
# The same when update cannot write its messages: they never keep the guard out.
lost_messages_tools "$tmp/lost"
out="$(losing every "$tmp/lost" "update: " up "$home" --tag v1.1.0)"; check "codex hand-over that fails, with no message written" "$EXIT_CONFLICT" $?
same_bytes "hooks.json after the failed hand-over with no message written" "$tmp/codex.guarded.json" "$hooks"
[ "$(settings_name "$home" command-guard)" = 1 ] || { echo "  with no message written, the manifest forgot the hook it put back"; fails=$((fails+1)); }
out="$(losing first "$tmp/lost" "update: " up "$home" --tag v1.1.0)"; check "codex hand-over that fails, each message written at the second try" "$EXIT_CONFLICT" $?
contains "the second try says it put the hook back" "put the kit's hook back" "$out"
# One that fails after the release moved kit-bin: the hook would name a missing file, so it stays out, and that is said.
out="$(up "$home" --tag v1.2.0)"; check "codex hand-over that fails halfway" "$EXIT_CONFLICT" $?
expect_runs "a hook that cannot run came back" "$hooks" command-guard 0
contains "says the guard is not back" "could not put the kit's hook back" "$out"
contains "says Codex has no guard" "without the kit's guard" "$out"
# A release that stops that far records what it linked (manifest.pending); this stand-in records nothing, so put the link back.
ln -sfn "$AGENT_KIT_RELEASES/v2.0.0/kit/bin" "$home/kit-bin"
out="$(up "$home" --tag v2.0.0)"; check "codex recovers" 0 $?
expect_runs "codex guard after recovery" "$hooks" command-guard 1

# A group after the kit's keeps its place; a hook the person put into the kit's group stays.
connector='{"hooks": [{"type": "command", "command": "lanify hook"}]}'
mine='{"type": "command", "command": "mine-too"}'
jq --argjson c "$connector" '.hooks.PreToolUse += [$c]' "$hooks" >"$tmp/h" && cp "$tmp/h" "$hooks"
out="$(up "$home" --tag v1.0.0)"; check "codex to the old release by tag" 0 $?
jq -e --argjson c "$connector" --argjson o "$OURS_AT" --argjson k "$CONNECTOR_AT" \
  '.hooks.PreToolUse[$o] == {hooks: []} and .hooks.PreToolUse[$k] == $c' "$hooks" >/dev/null ||
  { echo "  the connector's group moved:"; sed 's/^/    /' "$hooks"; fails=$((fails+1)); }
out="$(up "$home" --tag v2.0.0)"; check "codex forward beside the connector" 0 $?
jq -e --argjson o "$OURS_AT" '.hooks.PreToolUse[$o].hooks[0].command | contains("command-guard")' "$hooks" >/dev/null ||
  { echo "  the guard did not return to its place:"; sed 's/^/    /' "$hooks"; fails=$((fails+1)); }
jq --argjson m "$mine" --argjson o "$OURS_AT" '.hooks.PreToolUse[$o].hooks += [$m]' "$hooks" >"$tmp/h" && cp "$tmp/h" "$hooks"
out="$(up "$home" --tag v1.0.0)"; check "codex rollback with a hook inside the kit's group" 0 $?
expect_runs "the guard stays beside the person's hook" "$hooks" command-guard 0
jq -e --argjson m "$mine" --argjson o "$OURS_AT" '.hooks.PreToolUse[$o] == {hooks: [$m]}' "$hooks" >/dev/null ||
  { echo "  the person's hook inside the kit's group is gone:"; sed 's/^/    /' "$hooks"; fails=$((fails+1)); }

# Nothing is handed over when the hook cannot be taken out first: a hooks file that is not JSON, or one that another
# program writes to in the meantime. The profile stays on its release, with its record of the hook.
stays() {   # stays LABEL: the profile still runs v2.0.0 and knows its hook
  [ "$(cd -P "$home/kit-bin/.." && pwd)" = "$AGENT_KIT_RELEASES/v2.0.0/kit" ] || { echo "  $1: the release was installed all the same"; fails=$((fails+1)); }
  [ "$(settings_name "$home" command-guard)" = 1 ] || { echo "  $1: the manifest forgot the hook"; fails=$((fails+1)); }
}
home="$tmp/codex-broken"; mkdir -p "$home"; hooks="$home/hooks.json"
up "$home" --tag v2.0.0 --target codex >/dev/null
{ echo '// mine'; cat "$hooks"; } >"$tmp/h" && cp "$tmp/h" "$hooks"
out="$(up "$home" --tag v1.0.0)" && { echo "  a hooks.json that is not JSON: handed over"; fails=$((fails+1)); }
contains "not JSON: says so" "nothing was installed" "$out"; same_bytes "not JSON: hooks.json" "$tmp/h" "$hooks"; stays "not JSON"

home="$tmp/codex-race"; mkdir -p "$home" "$tmp/racer"; hooks="$home/hooks.json"
up "$home" --tag v2.0.0 --target codex >/dev/null
cat >"$tmp/racer/cp" <<'S'
#!/usr/bin/env bash
/bin/cp "$@" || exit
case "${@: -1}" in *.orig) jq --argjson c "$RACE_GROUP" '.hooks.PreToolUse += [$c]' "$RACE_FILE" >"$RACE_FILE.x" && cat "$RACE_FILE.x" >"$RACE_FILE"; rm "$RACE_FILE.x" ;; esac
S
chmod +x "$tmp/racer/cp"
out="$(export RACE_FILE="$hooks" RACE_GROUP="$connector" PATH="$tmp/racer:$PATH"; up "$home" --tag v1.0.0)" && { echo "  an edit in the meantime: handed over"; fails=$((fails+1)); }
contains "an edit in the meantime: says so" "changed during the run" "$out"; stays "an edit in the meantime"
jq -e --argjson c "$connector" '.hooks.PreToolUse | index([$c]) != null' "$hooks" >/dev/null || { echo "  the connector's new group is gone"; fails=$((fails+1)); }
expect_runs "an edit in the meantime: the guard" "$hooks" command-guard 1

# A linked hooks.json stays a link.
home="$tmp/codex-linked"; mkdir -p "$home"; hooks="$home/hooks.json"
cp "$tmp/codex.person.json" "$tmp/linked.json"; ln -s "$tmp/linked.json" "$hooks"
out="$(up "$home" --tag v2.0.0 --target codex)"; check "linked codex install" 0 $?
rm "$hooks"; cp "$tmp/linked.json" "$tmp/real.json"; ln -sf "$tmp/real.json" "$hooks"
out="$(up "$home" --tag v1.0.0)"; check "linked codex to the old release" 0 $?
[ -L "$hooks" ] || { echo "  the linked hooks.json became a file"; fails=$((fails+1)); }
same_bytes "the file behind the link" "$tmp/codex.person.json" "$tmp/real.json"

# --- Antigravity: from a release with agy-guard to this one, back, and forward again --------------------------------
home="$tmp/gemini"; mkdir -p "$home/config"; hooks="$home/config/hooks.json"
jq -n '{mine: {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: "true"}]}]}}' >"$hooks"
cp "$hooks" "$tmp/agy.person.json"
out="$(up "$home" --tag v1.0.0 --target antigravity)"; check "antigravity on the old release" 0 $?
expect_runs "agy-guard on the old release" "$hooks" agy-guard 1
out="$(up "$home" --tag v2.0.0)"; check "antigravity on this release" 0 $?
expect_runs "agy-guard is gone" "$hooks" agy-guard 0
expect_runs "command-guard is in" "$hooks" command-guard 1
cp "$hooks" "$tmp/agy.guarded.json"
out="$(up "$home" --tag v1.1.0)"; check "antigravity hand-over that fails" "$EXIT_CONFLICT" $?
same_bytes "antigravity hooks.json after the failed hand-over" "$tmp/agy.guarded.json" "$hooks"
out="$(up "$home" --tag v1.0.0)"; check "antigravity back" 0 $?
expect_runs "agy-guard is back" "$hooks" agy-guard 1
expect_runs "command-guard is out" "$hooks" command-guard 0
lacks "no line about an entry it took out itself" "changed since install" "$out"
out="$(up "$home" --tag v2.0.0)"; check "antigravity forward again" 0 $?
expect_runs "agy-guard is gone again" "$hooks" agy-guard 0
expect_runs "command-guard is in again" "$hooks" command-guard 1
out="$(drop "$home" antigravity)"; check "antigravity uninstall" 0 $?
same_bytes "the person's antigravity hooks.json" "$tmp/agy.person.json" "$hooks"
no_kit_in "antigravity after uninstall" "$home"

# A T3 Code folder the old release does not find (another T3CODE_HOME) loses the guard, and that is said.
home="$HOME/.gemini"; t3="$tmp/t3/userdata/providers/antigravity/$(printf 'a%.0s' $(seq "$T3_NAME_CHARS"))"; mkdir -p "$home" "$t3/config"
out="$(export T3CODE_HOME="$tmp/t3"; up "$home" --tag v1.0.0 --target antigravity; up "$home" --tag v2.0.0)"
expect_runs "the T3 folder has the guard" "$t3/config/hooks.json" command-guard 1
out="$(up "$home" --tag v1.0.0)"; check "antigravity back, T3 folder not found" 0 $?
expect_runs "no guard that cannot run in the T3 folder" "$t3/config/hooks.json" command-guard 0
contains "names the file with no guard" "$t3/config/hooks.json has no guard now" "$out"
lacks "the home's own file has one" "$home/config/hooks.json has no guard" "$out"

# --- Grok ----------------------------------------------------------------------------------------------------------
home="$tmp/grok"; mkdir -p "$home/hooks"; hooks="$home/hooks/agent-kit.json"
echo '{"hooks": {}}' >"$home/hooks/theirs.json"; cp "$home/hooks/theirs.json" "$tmp/theirs.json"
out="$(up "$home" --tag v2.0.0 --target grok)"; check "grok install" 0 $?
expect_runs "grok guard" "$hooks" command-guard 1
cp "$hooks" "$tmp/grok.guarded.json"
out="$(up "$home" --tag v1.1.0)"; check "grok hand-over that fails" "$EXIT_CONFLICT" $?
same_bytes "grok hooks file after the failed hand-over" "$tmp/grok.guarded.json" "$hooks"
out="$(up "$home" --tag v1.0.0)"; check "grok to the old release" 0 $?
[ ! -e "$hooks" ] || { echo "  the kit's hooks file stays: $(cat "$hooks")"; fails=$((fails+1)); }
contains "says grok has no guard now" "without the kit's guard" "$out"
out="$(up "$home" --tag v2.0.0)"; check "grok forward" 0 $?
expect_runs "grok guard forward" "$hooks" command-guard 1
out="$(drop "$home" grok)"; check "grok uninstall" 0 $?
[ ! -e "$hooks" ] || { echo "  uninstall left the hooks file"; fails=$((fails+1)); }
same_bytes "the person's grok hooks" "$tmp/theirs.json" "$home/hooks/theirs.json"
no_kit_in "grok after uninstall" "$home"
exit "$((fails > 0))"
