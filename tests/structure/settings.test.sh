#!/usr/bin/env bash
# Settings the check cannot use end it with exit 2; a root or exclusion that matches nothing is the finding stale-setting.
# reads: kit/templates/project/structure
# shellcheck source=lib/project.sh
source "$(dirname "$0")/lib/project.sh"
readonly OTHER_VERSION_JSON='{"version":"none","exceptions":[],"violations":[]}'
readonly STALE=2

new_repo bad; flat scripts
put tools/run.sh
put web/src/main.ts
stage
# refused LABEL JSON [TEXT]
refused() { settings "$2"; run; broken "$1" "${3:-}"; }
refused "an unknown key in layout" '{"layout":{"profile":"scripts","limit":true}}' limit
refused "a duplicate root" '{"layout":{"profile":"scripts","roots":[{"path":"tools","profile":"scripts"},{"path":"tools","profile":"assets"}]}}' tools
for path in /outside ../outside web/../../outside; do
  refused "root path $path" "{\"layout\":{\"profile\":\"scripts\",\"roots\":[{\"path\":\"$path\",\"profile\":\"scripts\"}]}}" outside
  refused "exclusion path $path" "{\"layout\":{\"profile\":\"scripts\",\"exclude\":[{\"path\":\"$path\",\"kind\":\"generated\",\"reason\":\"built\"}]}}" outside
  refused "part path $path" "{\"parts\":{\"web\":{\"path\":\"$path\",\"profile\":\"vue\"}}}" outside
done
refused "layout is not an object" '{"layout":"scripts"}'
refused "roots is not a list" '{"layout":{"profile":"scripts","roots":{"path":"tools"}}}'
refused "exclude is not a list" '{"layout":{"profile":"scripts","exclude":"tools"}}'
refused "a profile that is not text" '{"layout":{"profile":true}}'
refused "an exclusion without kind" '{"layout":{"profile":"scripts","exclude":[{"path":"tools","reason":"built"}]}}' kind
refused "an exclusion without reason" '{"layout":{"profile":"scripts","exclude":[{"path":"tools","kind":"generated"}]}}' reason
refused "an unknown exclusion kind" '{"layout":{"profile":"scripts","exclude":[{"path":"tools","kind":"legacy","reason":"old"}]}}' legacy
refused "layout.profile with parts" '{"parts":{"web":{"path":"web","profile":"vue"}},"layout":{"profile":"scripts"}}' profile
refused "settings that are no JSON" '{"layout":'
run --list; broken "--list with bad settings"

flat scripts
run --nope; broken "an unknown option" --nope
printf 'not json\n' >"$R/$BASELINE_NAME"
run; broken "an unreadable baseline" "$BASELINE_NAME"
printf '%s\n' "$OTHER_VERSION_JSON" >"$R/$BASELINE_NAME"
run; broken "a baseline of another version"
drop_baseline
run; clean "the same repository with good settings"

R="$tmp/no-git"; mkdir -p "$R"; flat scripts
GIT_CEILING_DIRECTORIES="$tmp" run; broken "a folder without git"

# stale-setting: a root or exclusion that matches no tracked file
new_repo stale
settings '{"layout":{"profile":"scripts","roots":[{"path":"gone","profile":"assets"}],"exclude":[{"path":"old/icons","kind":"generated","reason":"built"}]}}'
put tools/run.sh
stage
put gone/untracked.sql
put old/icons/untracked.css
run
exits "stale settings: exit" "$EXIT_FINDINGS"
rule_says "a root that matches nothing tracked" stale-setting gone
rule_says "an exclusion that matches nothing tracked" stale-setting old/icons
total "one finding per stale setting" "$STALE"
run --update-baseline
run
rule_says "stale-setting cannot be baselined" stale-setting gone
exit "$fails"
