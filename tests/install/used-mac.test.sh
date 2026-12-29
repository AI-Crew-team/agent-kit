#!/usr/bin/env bash
# Installing on a machine already in use: a person's own cleanupPeriodDays is kept and never stops the install, and
# everything else that does stop it is found before anything is written and says in plain words what to do next.
# Fake kit and throwaway profiles under mktemp; never a real profile.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/fake-kit.sh"
readonly EXIT_CONFLICT=1 EXIT_USAGE=2
readonly KIT_DAYS=90 OWN_DAYS=30 MORE_DAYS=365
readonly READ_ONLY=400 UNREADABLE=000 READ_ONLY_FOLDER=500
readonly ROOT_UID=0 ODD_COMMAND=42
readonly AGAIN="run install again"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/user"; mkdir -p "$HOME"
kit="$tmp/kit"; brain="$tmp/brain"
fake_kit "$kit" "$brain"
fake_skill "$kit/skills" alpha claude
cp "$src/kit/settings/claude/retention.json" "$kit/settings/claude/"
jq -n '{hooks: {Stop: [{hooks: [{type: "command", command: "true"}]}]}}' >"$kit/settings/claude/hooks.json"

p=""
new_profile() { p="$tmp/profiles/$1"; mkdir -p "$p"; }   # new_profile NAME
inst() { "$kit/bin/install" --profile "$p" "$@" 2>&1; }
days() { jq -c 'if has("cleanupPeriodDays") then .cleanupPeriodDays else "absent" end' "$p/settings.json"; }
is() { [ "$2" = "$3" ] || { echo "  $1: want $2, got $3"; fails=$((fails+1)); }; }   # is LABEL WANT GOT
owned_days() { jq '[.settings[] | select(.path == ["cleanupPeriodDays"])] | length' "$p/.agent-kit/manifest.json"; }

# --- cleanupPeriodDays ---------------------------------------------------------------------------------------------
# The person's value stays, whatever it is, also one of the wrong type; one line says so.
n=0
for value in "$OWN_DAYS" "$MORE_DAYS" '"a month"' null false; do
  n=$((n + 1)); new_profile "days$n"
  jq -n --argjson v "$value" '{model: "sonnet", cleanupPeriodDays: $v}' >"$p/settings.json"; original="$(jq -S . "$p/settings.json")"
  out="$(inst)"; check "install over cleanupPeriodDays $value" 0 $?
  is "cleanupPeriodDays $value after install" "$value" "$(days)"
  contains "one line says it was kept" "cleanupPeriodDays: kept $value; the kit suggests $KIT_DAYS, because Claude Code deletes transcripts after that many days" "$out"
  is "lines about it" 1 "$(grep -c cleanupPeriodDays <<<"$out")"
  is "the kit does not own it" 0 "$(owned_days)"
  out="$(inst)"; check "second install over $value" 0 $?; contains "nothing changes" "nothing to change" "$out"
  out="$(inst --uninstall)"; check "uninstall over $value" 0 $?
  is "settings.json after uninstall" "$original" "$(jq -S . "$p/settings.json")"
done

# Without one the kit sets its own and takes it out again; the same value set by the person is not the kit's.
new_profile unset; echo '{"model": "sonnet"}' >"$p/settings.json"
out="$(inst)"; check "install without the key" 0 $?; is "the kit's value" "$KIT_DAYS" "$(days)"
lacks "nothing was kept" "kept" "$out"
lacks "no retired hooks on a plain install" "retired hooks" "$out"
out="$(inst --uninstall)"; is "taken out again" '"absent"' "$(days)"
new_profile equal; jq -n --argjson d "$KIT_DAYS" '{cleanupPeriodDays: $d}' >"$p/settings.json"
out="$(inst)"; lacks "the same value needs no line" "kept" "$out"; inst --uninstall >/dev/null; is "the person's equal value stays" "$KIT_DAYS" "$(days)"

# The person changes it after the kit set it: install goes on, keeps it and forgets it was the kit's. So does uninstall.
change_days() { jq --argjson d "$OWN_DAYS" '.cleanupPeriodDays = $d' "$p/settings.json" >"$tmp/s" && cp "$tmp/s" "$p/settings.json"; }
new_profile later; inst >/dev/null; is "owned at first" 1 "$(owned_days)"; change_days
out="$(inst)"; check "install after the person changed it" 0 $?; is "their value" "$OWN_DAYS" "$(days)"
contains "says it was kept" "kept $OWN_DAYS" "$out"; is "no longer the kit's" 0 "$(owned_days)"
inst --uninstall >/dev/null; is "their value after uninstall" "$OWN_DAYS" "$(days)"
new_profile later2; inst >/dev/null; change_days
out="$(inst --uninstall)"; check "uninstall after the person changed it" 0 $?; is "their value stays" "$OWN_DAYS" "$(days)"

# Another brain is a real choice: it still stops the install, and says what to do.
new_profile brain; echo '{"env": {"BRAIN_DIR": "/another/brain"}}' >"$p/settings.json"
out="$(inst --brain "$brain")"; check "another BRAIN_DIR" "$EXIT_CONFLICT" $?
contains "names both" "env.BRAIN_DIR is already set to \"/another/brain\"; the kit wants \"$brain\"" "$out"; contains "BRAIN_DIR: next step" "$AGAIN" "$out"

# null at a key the kit must set is a value too, not a missing key.
new_profile brain-null; echo '{"env": {"BRAIN_DIR": null}}' >"$p/settings.json"
out="$(inst --brain "$brain")"; check "BRAIN_DIR null" "$EXIT_CONFLICT" $?
contains "names it" "env.BRAIN_DIR is already set to null" "$out"; is "null stays" '{"env":{"BRAIN_DIR":null}}' "$(jq -c . "$p/settings.json")"

# A cleanupPeriodDays in the brain's settings is the person's choice: it replaces the kit's suggestion, before and after
# an install without it, and stands against another value in settings.json like every other setting.
mkdir -p "$brain/settings/claude"; days_file="$brain/settings/claude/days.json"
new_profile brain-days; inst --brain "$brain" >/dev/null; is "the kit's value first" "$KIT_DAYS" "$(days)"
jq -n --argjson d "$MORE_DAYS" '{cleanupPeriodDays: $d}' >"$days_file"
out="$(inst --brain "$brain")"; check "days from the brain" 0 $?; is "the brain's value" "$MORE_DAYS" "$(days)"; lacks "nothing is called a suggestion" "suggests" "$out"
new_profile brain-days-own; jq -n --argjson d "$OWN_DAYS" '{cleanupPeriodDays: $d}' >"$p/settings.json"
out="$(inst --brain "$brain")"; check "days in both" "$EXIT_CONFLICT" $?
contains "names both" "cleanupPeriodDays is already set to $OWN_DAYS; the kit wants $MORE_DAYS" "$out"
rm -f "$days_file"

# A hook whose command is no text is the person's: it stays and stops nothing.
new_profile odd-hook; jq -n --argjson c "$ODD_COMMAND" '{hooks: {Stop: [{hooks: [{type: "command", command: $c}]}]}}' >"$p/settings.json"
out="$(inst)"; check "a hook command that is a number" 0 $?; contains "it stays" "\"command\":$ODD_COMMAND" "$(jq -c . "$p/settings.json")"

# The next step names the command the person typed.
new_profile via-update; mkdir -p "$p/skills/alpha"
out="$(AGENT_KIT_SOURCE="$kit" inst)"; contains "through update" "run update again" "$out"; lacks "through update: not install" "$AGAIN" "$out"

# --- everything else that stops it ---------------------------------------------------------------------------------
# stops NAME SETUP WANT-TEXT EXIT [INSTALL-ARG...]: SETUP runs in a new profile; install must stop with EXIT, say
# WANT-TEXT and the next step once, print no raw error of a tool, and leave the profile as it was.
stops() {
  local name="$1" setup="$2" want="$3" code="$4" before; shift; shift; shift; shift
  new_profile "stop-$name"
  ( cd "$p" && eval "$setup" )
  before="$(ls -lAR "$p" 2>&1)"
  out="$(inst "$@")"; check "$name" "$code" $?
  contains "$name: says what is wrong" "$want" "$out"
  contains "$name: says what to do" "$AGAIN" "$out"
  is "$name: said once" 1 "$(grep -cF -- "$want" <<<"$out")"
  ! grep -E '^(jq|cat|ln|mkdir|mv|cp|shasum):|Permission denied|line [0-9]+:' <<<"$out" || { echo "  $name: a raw error above"; fails=$((fails+1)); }
  is "$name: the profile is as it was" "$before" "$(ls -lAR "$p" 2>&1)"
}
stops skill 'mkdir -p skills/alpha' "skills/alpha is a folder of your own" "$EXIT_CONFLICT"
stops skill-link 'mkdir -p skills o; ln -s ../o skills/alpha' "skills/alpha is a link to ../o" "$EXIT_CONFLICT"
stops agent 'mkdir agents; echo x >agents/reviewer.md' "agents/reviewer.md is a file the kit didn't write" "$EXIT_CONFLICT"
stops agent-link 'mkdir agents; echo x >r; ln -s ../r agents/reviewer.md' "agents/reviewer.md is a link to ../r" "$EXIT_CONFLICT"
stops kit-bin 'mkdir kit-bin' "kit-bin is a folder of your own" "$EXIT_CONFLICT"
stops skills-file 'echo x >skills' "skills is a file, and the kit needs a folder there" "$EXIT_CONFLICT"
stops rules 'echo mine >CLAUDE.md' "run install again with --keep-own-rules" "$EXIT_CONFLICT"
stops rules-link 'echo mine >r; ln -s r CLAUDE.md' "CLAUDE.md is a link to r" "$EXIT_CONFLICT"
contains "rules-link: how to keep the text" "--keep-own-rules" "$out"
stops settings-comment 'printf "{ // mine\n}\n" >settings.json' "settings.json is not a JSON object" "$EXIT_USAGE"
stops settings-list 'echo "[]" >settings.json' "settings.json is not a JSON object" "$EXIT_USAGE"
stops settings-empty ': >settings.json' "settings.json is not a JSON object" "$EXIT_USAGE"
stops settings-folder 'mkdir settings.json' "settings.json is not a file" "$EXIT_CONFLICT"
stops settings-dangling 'ln -s gone.json settings.json' "settings.json is a link to gone.json, which is missing" "$EXIT_CONFLICT"
stops backups-file 'mkdir .agent-kit; echo x >.agent-kit/backups' ".agent-kit/backups is a file, and the kit needs a folder there" "$EXIT_CONFLICT"
stops deny-text 'echo "{\"permissions\": {\"deny\": \"x\"}}" >settings.json' "permissions.deny is not a list" "$EXIT_CONFLICT"
stops permissions-text 'echo "{\"permissions\": \"x\"}" >settings.json' "permissions is not an object" "$EXIT_CONFLICT"
stops hooks-list 'echo "{\"hooks\": []}" >settings.json' "hooks is not an object" "$EXIT_CONFLICT"
stops hooks-event-text 'echo "{\"hooks\": {\"Stop\": \"x\"}}" >settings.json' "hooks.Stop is not a list" "$EXIT_CONFLICT"
if [ "$(id -u)" != "$ROOT_UID" ]; then
  stops settings-read-only "echo '{}' >settings.json; chmod $READ_ONLY settings.json" "settings.json is read-only" "$EXIT_CONFLICT"
  stops settings-unreadable "echo '{}' >settings.json; chmod $UNREADABLE settings.json" "settings.json cannot be read" "$EXIT_CONFLICT"
  stops rules-unreadable "echo mine >CLAUDE.md; chmod $UNREADABLE CLAUDE.md" "CLAUDE.md is not a file the kit can read and write" "$EXIT_CONFLICT" --keep-own-rules
  stops skills-read-only "mkdir skills; chmod $READ_ONLY_FOLDER skills" "the folder $tmp/profiles/stop-skills-read-only/skills is not writable" "$EXIT_CONFLICT"
  stops backups-read-only "mkdir -p .agent-kit/backups; chmod $READ_ONLY_FOLDER .agent-kit/backups" "the folder $tmp/profiles/stop-backups-read-only/.agent-kit/backups is not writable" "$EXIT_CONFLICT"
  new_profile backups-later; inst >/dev/null; chmod "$READ_ONLY_FOLDER" "$p/.agent-kit/backups"
  out="$(inst --uninstall)"; check "uninstall with a locked backups folder" "$EXIT_CONFLICT" $?
  contains "uninstall: the next step" "run install --uninstall again" "$out"
  [ ! -e "$p/.agent-kit/manifest.pending" ] || { echo "  a refused uninstall left manifest.pending"; fails=$((fails+1)); }
  stops profile-read-only "chmod $READ_ONLY_FOLDER ." "the folder $tmp/profiles/stop-profile-read-only is not writable" "$EXIT_CONFLICT"
fi

# The person broke the shape of settings.json after the install: uninstall goes on and leaves their value.
new_profile broke; inst >/dev/null
jq '.permissions = "x"' "$p/settings.json" >"$tmp/s" && cp "$tmp/s" "$p/settings.json"
out="$(inst --uninstall)"; check "uninstall over permissions of another type" 0 $?
is "their permissions" '"x"' "$(jq -c .permissions "$p/settings.json")"

# Uninstall leaves something odd at settings.json alone and goes on.
new_profile odd-later; inst >/dev/null; rm "$p/settings.json"; ln -s gone.json "$p/settings.json"
out="$(inst --uninstall)"; check "uninstall over a dangling settings.json" 0 $?; contains "says so" "which is missing; left alone" "$out"
is "the link stays" gone.json "$(readlink "$p/settings.json")"

# settings.json kept in a dotfiles folder: the link stays, and the file behind it gets the entries.
new_profile linked; echo '{"model": "sonnet"}' >"$tmp/dot.json"; ln -s "$tmp/dot.json" "$p/settings.json"
out="$(inst)"; check "a linked settings.json" 0 $?
[ -L "$p/settings.json" ] || { echo "  the linked settings.json became a file"; fails=$((fails+1)); }
is "the file behind the link" "$KIT_DAYS" "$(jq .cleanupPeriodDays "$tmp/dot.json")"
inst --uninstall >/dev/null; is "the file behind it after uninstall" '{"model":"sonnet"}' "$(jq -c . "$tmp/dot.json")"
exit "$((fails > 0))"
