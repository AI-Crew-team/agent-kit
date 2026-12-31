#!/usr/bin/env bash
# kit/bin/doctor --profile says what the machine settings keys push_guard_off_in and update_notice_after_days do, and, on a
# machine with T3 Code, that thread_handoff is still undecided. Never
# reads this machine's settings file: HOME is a temp folder.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'chmod -R u+rw "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME/.config/agent-kit"
unset AGENT_KIT_SETTINGS T3CODE_HOME T3CODE_THREAD_ID AGENT_KIT_LOOP
readonly SETTINGS="$HOME/.config/agent-kit/settings.json"
readonly BLOCK="doctor: machine settings"
readonly DAYS=9
readonly OVER_CAP_DAYS=30
readonly NOT_A_STRING=4242
readonly FRACTION_DAYS=1.5

kit="$tmp/kit"; prof="$tmp/profile"; prof2="$tmp/profile2"; mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/settings/claude" "$prof" "$prof2"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
for p in "$prof" "$prof2"; do "$kit/bin/install" --profile "$p" >/dev/null 2>&1 || { echo "  fixture: install failed"; exit 1; }; done
good="$tmp/goodrepo"; homerepo="$HOME/homerepo"; plain="$tmp/plainfolder"; git init -q "$good"; git init -q "$homerepo"; mkdir -p "$plain" "$good/sub"

doc() { out="$("$kit/bin/doctor" --profile "$prof" "$@" 2>&1 </dev/null)"; rc=$?; }
block() { awk -v b="$BLOCK" '$0 == b {on = 1; next} /^doctor: / {on = 0} on' <<<"$out"; }
oks() { block | grep '^  ok ' || true; }
warns() { block | grep '^  warn ' || true; }
settings() { printf '%s\n' "$1" >"$SETTINGS"; }
fail() { echo "  $*"; fails=$((fails + 1)); }
silent() {   # silent LABEL: no block at all
  doc; check "$1: exit" 0 "$rc"; lacks "$1: no block" "$BLOCK" "$out"
}

rm -f "$SETTINGS"; silent "no settings file"
settings '{}'; silent "empty object"
settings '{"remove_finished_worktrees": "all"}'; silent "neither key"

# Entries: the ones that open a repository on an ok line, each other one with its own warning.
# shellcheck disable=SC2088  # the tilde stays as written
settings "$(jq -nc --arg g "$good" --arg m "$tmp/gone" --arg p "$plain" --arg s "$good/sub" --argjson n "$NOT_A_STRING" \
  '{push_guard_off_in: [$g, "~/homerepo", $m, $p, $s, "relative/entry", "/", $n]}')"
doc; check "entries: exit (never a failure)" 0 "$rc"
contains "block" "$BLOCK" "$out"
contains "ok line names the key" "push_guard_off_in" "$(oks)"
contains "ok line names the absolute entry" "$good" "$(oks)"
contains "ok line names the ~/ entry" "homerepo" "$(oks)"
for e in "$tmp/gone" "$plain" "$good/sub" "relative/entry" "$NOT_A_STRING"; do contains "warns for $e" "$e" "$(warns)"; done
grep -qE '(^|[ "'\''])/([ "'\'':,;)]|$)' <<<"$(warns)" || fail "no warning for the entry /"
lacks "git's own errors stay out" "fatal:" "$out"
lacks "a missing entry is not on an ok line" "$tmp/gone" "$(oks)"
lacks "a subfolder is not on an ok line" "$good/sub" "$(oks)"

# An empty entry is reported as "", with the reason after it.
settings '{"push_guard_off_in": [""]}'; doc
check "empty entry: exit" 0 "$rc"
grep -qE '"" opens nothing: .*absolute' <<<"$(warns)" || fail "empty entry: want '\"\" opens nothing: ...absolute...', got: $(warns)"

settings "$(jq -nc --arg g "$good" '{push_guard_off_in: $g}')"; doc
check "not a list: exit" 0 "$rc"; [ -n "$(warns)" ] || fail "not a list: no warning"

settings "{\"update_notice_after_days\": $DAYS}"; doc; check "days: exit" 0 "$rc"
grep -qw "$DAYS" <<<"$(oks)" || fail "days: no ok line with $DAYS"
[ -z "$(warns)" ] || fail "days: warns: $(warns)"
for v in '"x"' -1 "$FRACTION_DAYS" true null "$OVER_CAP_DAYS"; do
  settings "{\"update_notice_after_days\": $v}"; doc; check "value $v: exit" 0 "$rc"
  [ -n "$(warns)" ] || fail "value $v: no warning"
done

# A file that cannot be read: one warning.
for body in 'not json' '{"push_guard_off_in": ['; do
  settings "$body"; doc; check "unreadable '$body': exit" 0 "$rc"
  check "unreadable '$body': one warning" 1 "$(warns | grep -c .)"
done

# Once per run, only with --profile; AGENT_KIT_SETTINGS names another file.
settings "{\"update_notice_after_days\": $DAYS}"
doc --profile "$prof2"; check "two profiles: the block once" 1 "$(grep -c "^$BLOCK\$" <<<"$out")"
out="$("$kit/bin/doctor" 2>&1 </dev/null)"; lacks "without --profile: no block" "$BLOCK" "$out"
mv "$SETTINGS" "$tmp/alt.json"
export AGENT_KIT_SETTINGS="$tmp/alt.json"; doc
contains "AGENT_KIT_SETTINGS names the file" "$BLOCK" "$out"

unset AGENT_KIT_SETTINGS

# thread_handoff: on a machine with T3 Code a warning until it is decided, wherever doctor itself runs.
readonly NOT_SET="thread_handoff is not set"
mkdir "$HOME/.t3"
rm -f "$SETTINGS"; doc; check "undecided, no file: exit" 0 "$rc"
contains "undecided, no file: a warning" "$NOT_SET" "$(warns)"; contains "undecided: the command" "--set true" "$(warns)"
settings '{"remove_finished_worktrees": "all"}'; doc; contains "undecided, other keys only" "$NOT_SET" "$(warns)"
settings '{"thread_handoff": "on"}'; AGENT_KIT_LOOP=1 doc; contains "undecided, a wrong value, in a loop" 'thread_handoff is "on"' "$(warns)"
settings 'not json'; doc; check "a broken file: one warning" 1 "$(warns | grep -c .)"
for v in true false; do settings "{\"thread_handoff\": $v}"; silent "decided: $v"; done
rmdir "$HOME/.t3"; mkdir "$tmp/t3"; rm -f "$SETTINGS"
export T3CODE_HOME="$tmp/t3"; doc; contains "T3CODE_HOME names the folder" "$NOT_SET" "$(warns)"; unset T3CODE_HOME

[ "$fails" = 0 ] && echo "doctor machine settings: all tests pass"
exit "$fails"
