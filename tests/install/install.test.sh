#!/usr/bin/env bash
# kit/bin/install against a fake kit and a throwaway profile. Never touches a real profile.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/plutil.sh"
readonly EXIT_USAGE=2
readonly MODE_PRIVATE=600
readonly WANT_LINKS=3
readonly WANT_HASH_LENGTH=64
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
# This suite installs and removes timers, so nothing of the person's may be in reach: the home and the unit folder are temp
# folders, and systemctl, crontab and launchctl are stand-ins that do nothing (tests/install/timer-safety.test.sh checks it).
export HOME="$tmp/home" AGENT_KIT_SYSTEMD_USER_DIR="$tmp/units" AGENT_KIT_SYSTEMD_RUNTIME_DIR="$tmp/run-user"
unset XDG_CONFIG_HOME AGENT_KIT_LAUNCH_AGENTS_DIR AGENT_KIT_TIMER_BACKEND
mkdir -p "$HOME" "$tmp/standins"
printf '#!/bin/bash\nexit 1\n' >"$tmp/standins/systemctl"; cp "$tmp/standins/systemctl" "$tmp/standins/launchctl"
printf '#!/bin/bash\n[ "$1" != -l ] || echo "no crontab for tester" >&2\nexit 1\n' >"$tmp/standins/crontab"
chmod +x "$tmp/standins/"*; export PATH="$tmp/standins:$PATH"
plutil_stand_in "$tmp/standins"
kit="$tmp/kit"; prof="$tmp/profile"
mkdir -p "$kit/bin" "$kit/rules" "$kit/skills/alpha" "$kit/skills/beta" "$kit/agents" "$kit/settings/claude" "$kit/hooks/guard" "$prof/skills/mine"
cp -R "$src"/kit/bin/. "$kit/bin/"
echo '# global rules' >"$kit/rules/AGENTS.global.md"
echo a >"$kit/skills/alpha/SKILL.md"; echo b >"$kit/skills/beta/SKILL.md"
printf -- '---\nname: reviewer\ndescription: Reviews.\ntier: light\n---\nReview the diff.\n' >"$kit/agents/reviewer.md"; cp "$src/kit/tiers.json" "$kit/"; echo 'exit 0' >"$kit/hooks/guard/run.sh"
cat >"$kit/settings/claude/base.json" <<'J'
{"permissions": {"deny": ["Existing", "NotebookEdit", "RemoteTrigger"]},
 "env": {"CLAUDE_CODE_DISABLE_CRON": "1"},
 "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "@KIT@/hooks/guard/run.sh"}]}]}}
J
echo 'mine' >"$prof/skills/mine/SKILL.md"
printf '{\n  "model": "sonnet",\n  "permissions": {"deny": ["Existing"], "allow": ["Read"]}\n}\n' >"$prof/settings.json"
chmod "$MODE_PRIVATE" "$prof/settings.json"
original="$(jq -S . "$prof/settings.json")"
snap() { (cd "$prof" && find . -print0 | LC_ALL=C sort -z | xargs -0 ls -ld 2>/dev/null; cat settings.json 2>/dev/null); }
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }

# Dry run writes nothing.
before="$(snap)"; out="$(inst --dry-run)"; rc=$?
check "dry run" 0 "$rc"; [ "$before" = "$(snap)" ] || { echo "  dry run changed the profile"; fails=$((fails+1)); }
contains "dry run lists a link" "+ link skills/alpha" "$out"

# Install.
out="$(inst)"; rc=$?; check "install" 0 "$rc"
[ "$(cat "$prof/CLAUDE.md")" = "@AGENTS.md" ] && grep -qx '# global rules' "$prof/AGENTS.md" || { echo "  CLAUDE.md / AGENTS.md not rendered"; fails=$((fails+1)); }
[ -L "$prof/skills/alpha" ] || { echo "  skill not linked"; fails=$((fails+1)); }
[ -f "$prof/agents/reviewer.md" ] && [ ! -L "$prof/agents/reviewer.md" ] || { echo "  agent not rendered as a file"; fails=$((fails+1)); }
grep -qx 'model: haiku' "$prof/agents/reviewer.md" && ! grep -q '^tier:' "$prof/agents/reviewer.md" || { echo "  tier not rendered to model"; fails=$((fails+1)); }
grep -qx 'Review the diff.' "$prof/agents/reviewer.md" || { echo "  agent body lost"; fails=$((fails+1)); }
jq -e '.rendered[0].tier == "light" and .rendered[0].model == "haiku"' "$prof/.agent-kit/manifest.json" >/dev/null || { echo "  rendered not in manifest"; fails=$((fails+1)); }
[ -d "$prof/skills/mine" ] && [ ! -L "$prof/skills/mine" ] || { echo "  own skill touched"; fails=$((fails+1)); }
s="$prof/settings.json"
[ "$(jq -c '.permissions.deny' "$s")" = '["Existing","NotebookEdit","RemoteTrigger"]' ] || { echo "  deny merge wrong: $(jq -c .permissions.deny "$s")"; fails=$((fails+1)); }
[ "$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$s")" = "$kit/hooks/guard/run.sh" ] || { echo "  @KIT@ not replaced"; fails=$((fails+1)); }
[ "$(jq -r '.model' "$s")" = sonnet ] && [ "$(jq -r '.env.CLAUDE_CODE_DISABLE_CRON' "$s")" = 1 ] || { echo "  scalars wrong"; fails=$((fails+1)); }
[ "$(stat -c %a "$s" 2>/dev/null || stat -f %Lp "$s")" = "$MODE_PRIVATE" ] || { echo "  settings.json mode changed"; fails=$((fails+1)); }
ls "$prof/.agent-kit/backups/"settings.json.* >/dev/null 2>&1 || { echo "  no backup"; fails=$((fails+1)); }
[ "$(jq '.links | length' "$prof/.agent-kit/manifest.json")" = "$WANT_LINKS" ] || { echo "  manifest links"; fails=$((fails+1)); }
jq -e --argjson n "$WANT_HASH_LENGTH" '.hooks[0].hash | length == $n' "$prof/.agent-kit/manifest.json" >/dev/null || { echo "  hook hash missing"; fails=$((fails+1)); }
jq -e '[.settings[] | select(.item == "Existing")] | length == 0' "$prof/.agent-kit/manifest.json" >/dev/null || { echo "  claims a pre-existing entry"; fails=$((fails+1)); }

# Rerun changes nothing.
before="$(snap)"; out="$(inst)"; rc=$?
check "rerun" 0 "$rc"; contains "rerun is a no-op" "nothing to change" "$out"
[ "$(ls "$prof/.agent-kit/backups" | wc -l | tr -d ' ')" = 1 ] || { echo "  rerun made another backup"; fails=$((fails+1)); }

# Items dropped from the kit are removed; the rest stays.
rm -r "$kit/skills/beta"
jq '.permissions.deny -= ["RemoteTrigger"]' "$kit/settings/claude/base.json" >"$tmp/f" && mv "$tmp/f" "$kit/settings/claude/base.json"
out="$(inst)"; rc=$?; check "shrink" 0 "$rc"
[ ! -e "$prof/skills/beta" ] || { echo "  dropped skill still linked"; fails=$((fails+1)); }
[ "$(jq -c '.permissions.deny' "$s")" = '["Existing","NotebookEdit"]' ] || { echo "  dropped deny kept: $(jq -c .permissions.deny "$s")"; fails=$((fails+1)); }

# Conflicts stop the run with nothing written.
rm "$prof/agents/reviewer.md"; echo 'my own' >"$prof/agents/reviewer.md"
echo s >"$kit/skills/gamma.md" 2>/dev/null; mkdir -p "$kit/skills/gamma"; echo g >"$kit/skills/gamma/SKILL.md"
before="$(snap)"; out="$(inst)"; rc=$?
check "real file conflict" 1 "$rc"; contains "conflict named" "agents/reviewer.md is a file the kit didn't write" "$out"
[ "$before" = "$(snap)" ] || { echo "  conflict run changed the profile"; fails=$((fails+1)); }
rm "$prof/agents/reviewer.md"; ln -s /elsewhere "$prof/agents/reviewer.md"
out="$(inst)"; rc=$?; check "foreign link conflict" 1 "$rc"
rm "$prof/agents/reviewer.md"
jq '.env.CLAUDE_CODE_DISABLE_CRON = "0"' "$s" >"$tmp/f" && cp "$tmp/f" "$s"
before="$(snap)"; out="$(inst)"; rc=$?
check "settings value conflict" 1 "$rc"; contains "value conflict named" "env.CLAUDE_CODE_DISABLE_CRON is already set" "$out"
[ "$before" = "$(snap)" ] || { echo "  value conflict changed the profile"; fails=$((fails+1)); }
jq '.env.CLAUDE_CODE_DISABLE_CRON = "1"' "$s" >"$tmp/f" && cp "$tmp/f" "$s"

# settings.json changing mid-run aborts the write.
mkdir -p "$kit/skills/delta"; echo d >"$kit/skills/delta/SKILL.md"
echo '{"permissions": {"deny": ["DesignSync"]}}' >"$kit/settings/claude/extra.json"
out="$(AGENT_KIT_TEST_BEFORE_WRITE="echo ' ' >>'$s'" inst)"; rc=$?
check "mid-run change" 1 "$rc"; contains "mid-run named" "changed during the run" "$out"
jq -e '.permissions.deny | index("DesignSync") == null' "$s" >/dev/null || { echo "  wrote despite mid-run change"; fails=$((fails+1)); }
out="$(inst)"; rc=$?; check "install after mid-run abort" 0 "$rc"

# Uninstall puts settings back as they were and removes only kit links.
out="$(inst --uninstall)"; rc=$?; check "uninstall" 0 "$rc"
[ "$(jq -S . "$s")" = "$original" ] || { echo "  settings not restored:"; diff <(echo "$original") <(jq -S . "$s") | sed 's/^/    /'; fails=$((fails+1)); }
[ -z "$(find "$prof" -type l)" ] || { echo "  links left: $(find "$prof" -type l)"; fails=$((fails+1)); }
[ -f "$prof/skills/mine/SKILL.md" ] || { echo "  own skill removed"; fails=$((fails+1)); }
[ ! -f "$prof/.agent-kit/manifest.json" ] || { echo "  manifest left"; fails=$((fails+1)); }
out="$(inst --uninstall)"; rc=$?; check "second uninstall" 0 "$rc"


# --- Cursor is not a target (tiers step 2) ------------------------------------
cur="$tmp/cursor"; mkdir -p "$cur"
"$kit/bin/install" --target cursor --profile "$cur" >/dev/null 2>&1; check "cursor target refused" "$EXIT_USAGE" $?
[ -z "$(ls -A "$cur")" ] || { echo "  cursor refusal wrote files"; fails=$((fails+1)); }
"$kit/bin/install" --target vim --profile "$cur" >/dev/null 2>&1; check "bad target" "$EXIT_USAGE" $?


# --- tiers -------------------------------------------------------------
tp="$tmp/tierprof"; mkdir -p "$tp"
"$kit/bin/install" --profile "$tp" >/dev/null 2>&1; check "tier profile install" 0 $?
jq '.claude.light = {"model": "sonnet"}' "$kit/tiers.json" >"$tmp/t" && mv "$tmp/t" "$kit/tiers.json"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "tier change reinstall" 0 $?
contains "re-render shown" "~ agent agents/reviewer.md (light → sonnet)" "$out"
grep -qx 'model: sonnet' "$tp/agents/reviewer.md" || { echo "  tier change not applied"; fails=$((fails+1)); }
echo '# my edit' >>"$tp/agents/reviewer.md"
jq '.claude.light = {"model": "haiku"}' "$kit/tiers.json" >"$tmp/t" && mv "$tmp/t" "$kit/tiers.json"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "hand-edited agent is a conflict" 1 $?
grep -q '# my edit' "$tp/agents/reviewer.md" || { echo "  hand edit overwritten"; fails=$((fails+1)); }
perl -ni -e 'print unless /# my edit/' "$tp/agents/reviewer.md"
printf -- '---\nname: odd\ntier: huge\n---\n' >"$kit/agents/odd.md"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "unknown tier refused" 1 $?; contains "unknown tier named" "tier 'huge' has no model for claude" "$out"
rm "$kit/agents/odd.md"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "back to haiku" 0 $?
# The Claude Code column renders as before: the tier line becomes one model line, nothing else changes.
sed 's/^tier: light$/model: haiku/' "$kit/agents/reviewer.md" | cmp -s - "$tp/agents/reviewer.md" || { echo "  claude render changed"; fails=$((fails+1)); }
grep -q '^effort:' "$tp/agents/reviewer.md" && { echo "  effort line without an effort cell"; fails=$((fails+1)); }
# A cell with an effort adds an effort line right after the model line.
jq '.claude.light = {"model": "sonnet", "effort": "high"}' "$kit/tiers.json" >"$tmp/t" && mv "$tmp/t" "$kit/tiers.json"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "tier with effort" 0 $?
[ "$(grep -A1 -x 'model: sonnet' "$tp/agents/reviewer.md" | tail -n 1)" = "effort: high" ] || { echo "  effort not rendered after model"; fails=$((fails+1)); }
grep -q '^tier:' "$tp/agents/reviewer.md" && { echo "  tier line left in the render"; fails=$((fails+1)); }
# A cell with an effort and no model is a conflict for Claude Code, which needs a model.
jq '.claude.light = {"effort": "high"}' "$kit/tiers.json" >"$tmp/t" && mv "$tmp/t" "$kit/tiers.json"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "effort without model refused" 1 $?; contains "no model named" "tier 'light' has no model for claude" "$out"
jq '.claude.light = {"model": "haiku"}' "$kit/tiers.json" >"$tmp/t" && mv "$tmp/t" "$kit/tiers.json"
# tier: inherit renders model: inherit.
printf -- '---\nname: heir\ntier: inherit\n---\nBody.\n' >"$kit/agents/heir.md"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "inherit agent" 0 $?
grep -qx 'model: inherit' "$tp/agents/heir.md" || { echo "  inherit agent not rendered with model: inherit"; fails=$((fails+1)); }
rm "$kit/agents/heir.md"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "back to plain" 0 $?
rm "$kit/agents/reviewer.md"
out="$("$kit/bin/install" --profile "$tp" 2>&1)"; check "agent dropped from kit" 0 $?
[ ! -e "$tp/agents/reviewer.md" ] || { echo "  dropped agent left behind"; fails=$((fails+1)); }


# A kit with only a rules file (no skills, agents, hooks or settings) still writes its manifest.
bare="$tmp/bare"; bp="$tmp/bareprof"; mkdir -p "$bare/bin" "$bare/rules" "$bp"
cp -R "$src"/kit/bin/. "$bare/bin/"; cp "$src/kit/tiers.json" "$bare/"; echo '# r' >"$bare/rules/AGENTS.global.md"
out="$("$bare/bin/install" --profile "$bp" 2>&1)"; check "bare kit install" 0 $?
contains "bare kit finishes" "install: done" "$out"
[ -f "$bp/.agent-kit/manifest.json" ] || { echo "  bare kit wrote no manifest"; fails=$((fails+1)); }
out="$("$bare/bin/install" --profile "$bp" 2>&1)"; check "bare kit rerun" 0 $?; contains "bare rerun no-op" "nothing to change" "$out"
out="$("$bare/bin/doctor" --profile "$bp" 2>&1)"; contains "bare kit doctor runs to the end" "doctor: " "$out"

# A missing tool is named before anything is written.
mkdir -p "$tmp/tools-all" "$tmp/tools-none" "$tmp/np"
for t in jq shasum awk sed find xargs sort tr cut mktemp; do ln -sf "$(command -v "$t")" "$tmp/tools-all/$t"; done
rm "$tmp/tools-all/shasum"; ln -sf "$(command -v jq)" "$tmp/tools-none/jq"
np_before="$(cd "$tmp/np" && find . | LC_ALL=C sort)"
out="$(PATH="$tmp/tools-all" /bin/bash "$kit/bin/install" --profile "$tmp/np" 2>&1)"; rc=$?; check "no shasum" "$EXIT_USAGE" "$rc"
contains "no shasum: named" "shasum" "$out"; lacks "no shasum: nothing else named" "jq" "$out"
[ "$np_before" = "$(cd "$tmp/np" && find . | LC_ALL=C sort)" ] || { echo "  no shasum: the profile changed"; fails=$((fails+1)); }
out="$(PATH="$tmp/tools-none" /bin/bash "$kit/bin/install" --profile "$tmp/np" --dry-run 2>&1)"; rc=$?; check "several tools missing" "$EXIT_USAGE" "$rc"
contains "several missing: shasum" "shasum" "$out"; contains "several missing: awk" "awk" "$out"; contains "several missing: mktemp" "mktemp" "$out"

# Uninstall takes the auto-land timer out when it runs this profile's kit-bin, and leaves another profile's.
timer_label=local.agent-kit.auto-land
mkdir -p "$tmp/agents" "$tmp/fakebin"
printf '#!/bin/bash\necho "$*" >>"%s"\ncase "$1" in print) [ -e "%s" ] ;; bootout) rm -f "%s" ;; esac\n' "$tmp/launchctl.log" "$tmp/loaded" "$tmp/loaded" >"$tmp/fakebin/launchctl"
chmod +x "$tmp/fakebin/launchctl"
timer_plist() { printf '<?xml version="1.0"?>\n<plist version="1.0"><dict><key>ProgramArguments</key><array>\n<string>%s/kit-bin/landing/auto-land</string>\n</array></dict></plist>\n' "$1" >"$tmp/agents/$timer_label.plist"; : >"$tmp/loaded"; : >"$tmp/launchctl.log"; }
uninst() { AGENT_KIT_LAUNCH_AGENTS_DIR="$tmp/agents" PATH="$tmp/fakebin:$PATH" "$kit/bin/install" --profile "$1" --uninstall 2>&1; }
mkdir -p "$tmp/tp1" "$tmp/tp2"; "$kit/bin/install" --profile "$tmp/tp1" >/dev/null 2>&1; "$kit/bin/install" --profile "$tmp/tp2" >/dev/null 2>&1
tp1="$(cd "$tmp/tp1" && pwd)"
timer_plist "$tp1"; out="$(uninst "$tmp/tp2")"; rc=$?; check "uninstall of another profile" 0 "$rc"
[ -f "$tmp/agents/$timer_label.plist" ] || { echo "  uninstall of another profile removed the timer"; fails=$((fails+1)); }
[ -e "$tmp/loaded" ] || { echo "  uninstall of another profile stopped the timer"; fails=$((fails+1)); }
contains "another profile's timer: said so" "auto-land timer left in place" "$out"; lacks "another profile's timer: no bootout" "bootout" "$(cat "$tmp/launchctl.log")"
timer_plist "$tp1"; out="$(uninst "$tmp/tp1")"; rc=$?; check "uninstall of the timer's profile" 0 "$rc"
[ ! -e "$tmp/agents/$timer_label.plist" ] || { echo "  uninstall left the timer's plist"; fails=$((fails+1)); }
[ ! -e "$tmp/loaded" ] || { echo "  uninstall left the timer loaded"; fails=$((fails+1)); }
contains "own timer: said so" "auto-land timer" "$out"; contains "own timer: stopped" "bootout gui/" "$(cat "$tmp/launchctl.log")"
# The profile is found through a link, with XML signs in its name, and in Antigravity's own folder.
amp="$tmp/R&D <x>"; mkdir -p "$amp" "$tmp/real-profile" "$tmp/agy"; ln -s "$tmp/real-profile" "$tmp/linked-profile"
"$kit/bin/install" --profile "$amp" >/dev/null 2>&1; "$kit/bin/install" --profile "$tmp/real-profile" >/dev/null 2>&1
"$kit/bin/install" --target antigravity --profile "$tmp/agy" >/dev/null 2>&1
timer_plist "$tmp/R&amp;D &lt;x&gt;"; uninst "$amp" >/dev/null; [ ! -e "$tmp/agents/$timer_label.plist" ] || { echo "  own timer kept: XML signs in the path"; fails=$((fails+1)); }
timer_plist "$tmp/real-profile"; uninst "$tmp/linked-profile" >/dev/null; [ ! -e "$tmp/agents/$timer_label.plist" ] || { echo "  own timer kept: profile reached through a link"; fails=$((fails+1)); }
timer_plist "$tmp/agy/config"; AGENT_KIT_LAUNCH_AGENTS_DIR="$tmp/agents" PATH="$tmp/fakebin:$PATH" "$kit/bin/install" --target antigravity --profile "$tmp/agy" --uninstall >/dev/null 2>&1
[ ! -e "$tmp/agents/$timer_label.plist" ] || { echo "  own timer kept: Antigravity"; fails=$((fails+1)); }
# A timer file that cannot be removed is reported, and the uninstall goes on to its end.
mkdir -p "$tmp/stuck" "$tmp/stuck-brain"; "$kit/bin/install" --profile "$tmp/stuck" --brain "$tmp/stuck-brain" >/dev/null 2>&1
timer_plist "$tmp/stuck"; chmod a-w "$tmp/agents"; out="$(uninst "$tmp/stuck")"; rc=$?; chmod u+w "$tmp/agents"
check "a timer that cannot be removed" 0 "$rc"; contains "a timer that cannot be removed: said so" "could not remove the auto-land timer" "$out"
contains "a timer that cannot be removed: the rest is done" "remembered for the next install" "$out"
rm -f "$tmp/agents/$timer_label.plist"; out="$(uninst "$tmp/tp2")"; rc=$?; check "uninstall with no timer" 0 "$rc"; lacks "no timer: no timer line" "auto-land" "$out"
readonly LINUX_TIMER_SECONDS=300
# Linux: no launchctl on PATH, the timer is a crontab entry (a fake crontab), found by the program it runs.
mkdir -p "$tmp/linbin" "$tmp/lincron"
for f in ${PATH//:/ }; do
  for g in "$f"/*; do b="${g##*/}"; [ -x "$g" ] && [ ! -d "$g" ] && [ "$b" != launchctl ] && [ ! -e "$tmp/linbin/$b" ] && ln -s "$g" "$tmp/linbin/$b"; done
done
printf '#!/bin/bash\ncase "$1" in -l) [ -e "%s" ] || { echo "no crontab for tester" >&2; exit 1; }; cat "%s" ;; *) cp "$1" "%s" ;; esac\n' "$tmp/lincron/tab" "$tmp/lincron/tab" "$tmp/lincron/tab" >"$tmp/lincron/crontab"
chmod +x "$tmp/lincron/crontab"
linux_uninst() { PATH="$tmp/lincron:$tmp/linbin" AGENT_KIT_TIMER_BACKEND=cron "$kit/bin/install" --profile "$1" --uninstall 2>&1; }
lin_timer() { rm -f "$tmp/lincron/tab"; ( . "$kit/bin/landing/timer-linux.sh"; PATH="$tmp/lincron:$tmp/linbin" AGENT_KIT_TIMER_BACKEND=cron tl_install "$1/kit-bin/landing/auto-land" "$LINUX_TIMER_SECONDS" "$tmp/lincron/job.log" /usr/bin >/dev/null ); }
lin_timer "$tp1"; out="$(linux_uninst "$tmp/tp2")"; rc=$?; check "linux, another profile's timer" 0 "$rc"
contains "linux, another profile's timer: left in place" "auto-land timer left in place" "$out"
/usr/bin/grep -q "$timer_label" "$tmp/lincron/tab" || { echo "  linux, another profile's timer: removed"; fails=$((fails+1)); }
out="$(linux_uninst "$tmp/tp1")"; rc=$?; check "linux, own timer" 0 "$rc"; contains "linux, own timer: said so" "auto-land timer" "$out"
! /usr/bin/grep -q "$timer_label" "$tmp/lincron/tab" || { echo "  linux, own timer: still in the crontab"; fails=$((fails+1)); }
# A systemd timer, uninstalled from a shell with no user bus while the user manager runs: the command to run is printed.
mkdir -p "$tmp/linsd" "$tmp/tp3" "$kit/templates"; cp -R "$src/kit/templates/systemd" "$kit/templates/"; "$kit/bin/install" --profile "$tmp/tp3" >/dev/null 2>&1
printf '#!/bin/bash\n[ ! -e "%s" ]\n' "$tmp/sd-down" >"$tmp/linsd/systemctl"; chmod +x "$tmp/linsd/systemctl"
( . "$kit/bin/landing/timer-linux.sh"; PATH="$tmp/linsd:$tmp/linbin" tl_install "$(cd "$tmp/tp3" && pwd)/kit-bin/landing/auto-land" "$LINUX_TIMER_SECONDS" "$tmp/lincron/job.log" /usr/bin >/dev/null )
[ -f "$AGENT_KIT_SYSTEMD_USER_DIR/$timer_label.timer" ] || { echo "  linux, no user bus: fixture wrote no timer"; fails=$((fails+1)); }
: >"$tmp/sd-down"; mkdir -p "$AGENT_KIT_SYSTEMD_RUNTIME_DIR/systemd"
out="$(PATH="$tmp/linsd:$tmp/linbin" "$kit/bin/install" --profile "$tmp/tp3" --uninstall 2>&1)"; rc=$?; check "linux, no user bus: uninstall" 0 "$rc"
contains "linux, no user bus: the command to run" "systemctl --user stop $timer_label.timer" "$out"
[ ! -e "$AGENT_KIT_SYSTEMD_USER_DIR/$timer_label.timer" ] || { echo "  linux, no user bus: the timer file is left"; fails=$((fails+1)); }

# Bad input.
"$kit/bin/install" >/dev/null 2>&1; check "no profile" "$EXIT_USAGE" $?
"$kit/bin/install" --profile "$tmp/nope" >/dev/null 2>&1; check "missing profile" "$EXIT_USAGE" $?
exit "$fails"
