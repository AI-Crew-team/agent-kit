#!/usr/bin/env bash
# test-author, builder and reviewer run in any project, alone or together (feat/standalone-build-agents):
# 1. no PreToolUse hook a fresh install registers for Agent denies them in a folder with no agent-kit.json;
# 2. an install over a profile that holds the old flow-gate registration drops it and keeps everything else;
# 3. the three agent files have a "Standalone use" section and no longer say they start only from the orchestrator;
# 4. nothing under kit/, tests/ or bin/ still names flow-gate or AGENT_KIT_FLOW.
# A throwaway HOME and profile under a temp folder; a real profile is never touched.
# shellcheck disable=SC2034  # out="$(inst)" keeps install output out of the test log, read or not
# reads: kit tests bin
source "$(dirname "$0")/../lib/lib.sh"
readonly AGENTS="test-author builder reviewer"
readonly STANDALONE_HEADING='## Standalone use'
readonly SECTION_MAX_LINES=12 HOOK_BLOCK_EXIT=2 OLD_HOOK_TIMEOUT=5
readonly OLD_GATE_FRAGMENT='{"hooks":{"PreToolUse":[{"matcher":"Agent|Task","hooks":[{"type":"command","command":"bash @KIT@/hooks/flow-gate/run.sh","timeout":5}]}]}}'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR AGENT_KIT_FLOW AGENT_KIT_PROJECT
inst() { "$1/kit/bin/install" --profile "$2" --no-brain --no-projects 2>&1; }
installed_hooks() {   # PROFILE: one "matcher<TAB>command" line per registered PreToolUse hook
  jq -r '(.hooks.PreToolUse // [])[] | .matcher as $m | .hooks[] | [$m, .command] | @tsv' "$1/settings.json"
}

# --- 1. no deny for the three agents in a folder with no agent-kit.json --------------------------------------
prof="$tmp/fresh"; mkdir -p "$prof"
out="$(inst "$src" "$prof")"
cmds="$(installed_hooks "$prof")"
[ -n "$cmds" ] || { echo "  fresh install registered no PreToolUse hook"; fails=$((fails+1)); }
outside="$tmp/outside"; mkdir -p "$outside"
[ ! -e "$outside/agent-kit.json" ] || fails=$((fails+1))
git init -q "$outside"
transcript="$tmp/transcript.jsonl"
jq -nc '{type:"user", origin:{kind:"human"}, message:{role:"user", content:"please check the cart code"}}' >"$transcript"
ran=0
for tool in Agent Task; do
  for agent in test-author builder reviewer agent-kit:test-author agent-kit:builder agent-kit:reviewer; do
    input="$(jq -nc --arg c "$outside" --arg tp "$transcript" --arg a "$agent" --arg t "$tool" \
      '{hook_event_name:"PreToolUse", tool_name:$t, cwd:$c, transcript_path:$tp,
        tool_input:{subagent_type:$a, description:"write the tests", prompt:"p"}}')"
    while IFS="$(printf '\t')" read -r matcher command; do
      [ -n "$command" ] || continue
      jq -e -n --arg m "$matcher" --arg t "$tool" '$t | test("^(" + $m + ")$")' >/dev/null 2>&1 || continue
      ran=$((ran+1))
      hout="$(printf '%s' "$input" | env AGENT_KIT_STATE_DIR="$tmp/state" bash -c "$command" 2>/dev/null)"; hrc=$?
      [ "$hrc" != "$HOOK_BLOCK_EXIT" ] || { echo "  $tool $agent: hook exited 2: $command"; fails=$((fails+1)); }
      if grep -q '"permissionDecision" *: *"deny"' <<<"$hout"; then
        echo "  $tool $agent: denied by: $command"; fails=$((fails+1))
      fi
    done <<<"$cmds"
  done
done
[ "$ran" -gt 0 ] || { echo "  no hook matched the Agent tool: the check proved nothing"; fails=$((fails+1)); }

# round-limit is still registered, so the check above covers it
grep -q 'hooks/round-limit/run.sh' <<<"$cmds" || { echo "  round-limit is not registered"; fails=$((fails+1)); }
# flow-gate is gone from the kit and from a fresh profile
[ ! -e "$src/kit/hooks/flow-gate" ] || { echo "  kit/hooks/flow-gate still exists"; fails=$((fails+1)); }
[ ! -e "$src/kit/settings/claude/flow-gate.json" ] || { echo "  kit/settings/claude/flow-gate.json still exists"; fails=$((fails+1)); }
! grep -q flow-gate "$prof/settings.json" || { echo "  fresh settings.json names flow-gate"; fails=$((fails+1)); }

# Must not break: every other fragment's hooks are registered
for f in "$src"/kit/settings/claude/*.json; do
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    c="${c//@KIT@/$src/kit}"
    grep -qF -- "$c" <<<"$(cut -f2 <<<"$cmds"; jq -r '[.. | .command? // empty] | .[]' "$prof/settings.json")" \
      || { echo "  $(basename "$f"): hook not registered: $c"; fails=$((fails+1)); }
  done < <(jq -r '[.. | .command? // empty] | .[]' "$f")
done

# --- 2. an old flow-gate registration is dropped, the rest stays --------------------------------------------
seed_settings() {   # PROFILE: the owner's own settings plus an unrelated own hook
  jq -n '{model:"sonnet", permissions:{deny:["OwnerDeny"]},
    hooks:{PreToolUse:[{matcher:"Bash", hooks:[{type:"command", command:"echo owner-hook"}]}]}}' >"$1/settings.json"
}
assert_retired() {   # LABEL PROFILE
  local label="$1" p="$2"
  ! grep -q flow-gate "$p/settings.json" || { echo "  $label: settings.json still names flow-gate"; fails=$((fails+1)); }
  jq -e '.model == "sonnet" and (.permissions.deny | index("OwnerDeny")) and
    ([.hooks.PreToolUse[].hooks[].command] | index("echo owner-hook"))' "$p/settings.json" >/dev/null \
    || { echo "  $label: the owner's own settings were lost"; fails=$((fails+1)); }
  grep -q 'hooks/round-limit/run.sh' "$p/settings.json" || { echo "  $label: round-limit missing"; fails=$((fails+1)); }
  grep -q 'hooks/kill-guard/run.sh' "$p/settings.json" || { echo "  $label: kill-guard missing"; fails=$((fails+1)); }
}

# 2a. an older release installed it: the manifest owns the entry (an old kit copy that still has the fragment)
oldkit="$tmp/oldkit"; mkdir -p "$oldkit"; cp -R "$src/kit/." "$oldkit/"
printf '%s\n' "${OLD_GATE_FRAGMENT//@KIT@/@KIT@}" >"$oldkit/settings/claude/flow-gate.json"
mkdir -p "$oldkit/hooks/flow-gate"; echo 'exit 0' >"$oldkit/hooks/flow-gate/run.sh"
p2a="$tmp/p2a"; mkdir -p "$p2a"; seed_settings "$p2a"
out="$("$oldkit/bin/install" --profile "$p2a" --no-brain --no-projects 2>&1)"
grep -q flow-gate "$p2a/settings.json" || { echo "  2a: setup did not register the old flow-gate"; fails=$((fails+1)); }
out="$(inst "$src" "$p2a")"; rc=$?; check "2a: install over an old release" 0 "$rc"
assert_retired "2a (owned by the manifest)" "$p2a"

# 2b. the entry is in settings.json but no manifest owns it (older profile, or a lost manifest)
p2b="$tmp/p2b"; mkdir -p "$p2b"; seed_settings "$p2b"
jq --arg c "bash $tmp/old-kit/hooks/flow-gate/run.sh" --argjson to "$OLD_HOOK_TIMEOUT" \
  '.hooks.PreToolUse += [{matcher:"Agent|Task", hooks:[{type:"command", command:$c, timeout:$to}]}]' "$p2b/settings.json" >"$p2b/s.tmp" \
  && mv "$p2b/s.tmp" "$p2b/settings.json"
out="$(inst "$src" "$p2b")"; rc=$?; check "2b: install over an unowned flow-gate entry" 0 "$rc"
assert_retired "2b (not in the manifest)" "$p2b"
out="$(inst "$src" "$p2b")"; rc=$?; check "2b: rerun" 0 "$rc"
assert_retired "2b rerun" "$p2b"

# 2c. the removal is reported: a dry run and a real run each print a line naming settings.json and flow-gate
assert_reported() {   # LABEL OUTPUT
  grep -qE 'settings\.json.*flow-gate|flow-gate.*settings\.json' <<<"$2" \
    || { echo "  $1: no output line names settings.json and flow-gate as removed"; fails=$((fails+1)); }
}
tree_sum() { (cd "$1" && find . -type f -exec shasum {} + | LC_ALL=C sort | shasum); }
report_case() {   # LABEL PROFILE: PROFILE already holds a flow-gate entry
  local label="$1" p="$2" before after
  before="$(tree_sum "$p")"
  out="$("$src/kit/bin/install" --profile "$p" --no-brain --no-projects --dry-run 2>&1)"; rc=$?
  check "$label: dry run" 0 "$rc"
  assert_reported "$label dry run" "$out"
  after="$(tree_sum "$p")"
  [ "$before" = "$after" ] || { echo "  $label: the dry run wrote to the profile"; fails=$((fails+1)); }
  grep -q flow-gate "$p/settings.json" || { echo "  $label: the dry run removed the entry"; fails=$((fails+1)); }
  out="$(inst "$src" "$p")"; rc=$?
  check "$label: real run" 0 "$rc"
  assert_reported "$label real run" "$out"
  ! grep -q flow-gate "$p/settings.json" || { echo "  $label: real run left flow-gate in settings.json"; fails=$((fails+1)); }
}
p2c="$tmp/p2c"; mkdir -p "$p2c"; seed_settings "$p2c"
jq --arg c "bash $tmp/old-kit/hooks/flow-gate/run.sh" --argjson to "$OLD_HOOK_TIMEOUT" \
  '.hooks.PreToolUse += [{matcher:"Agent|Task", hooks:[{type:"command", command:$c, timeout:$to}]}]' "$p2c/settings.json" >"$p2c/s.tmp" \
  && mv "$p2c/s.tmp" "$p2c/settings.json"
report_case "2c (not in the manifest)" "$p2c"
p2d="$tmp/p2d"; mkdir -p "$p2d"; seed_settings "$p2d"
out="$("$oldkit/bin/install" --profile "$p2d" --no-brain --no-projects 2>&1)"
report_case "2d (owned by the manifest)" "$p2d"

# --- 3. the agent files ------------------------------------------------------------------------------------
for a in $AGENTS; do
  f="$src/kit/agents/$a.md"
  grep -qxF "$STANDALONE_HEADING" "$f" || { echo "  $a.md: no '$STANDALONE_HEADING' section"; fails=$((fails+1)); continue; }
  section="$(awk -v h="$STANDALONE_HEADING" '$0 == h {on=1; next} on && /^## / {exit} on' "$f")"
  n="$(grep -c . <<<"$section")"
  [ "$n" -le "$SECTION_MAX_LINES" ] || { echo "  $a.md: standalone section has $n lines (max $SECTION_MAX_LINES)"; fails=$((fails+1)); }
  for needle in agent-kit.json AGENTS.md CLAUDE.md; do
    grep -qF "$needle" <<<"$section" || { echo "  $a.md: standalone section lacks '$needle'"; fails=$((fails+1)); }
  done
  grep -qi 'prompt' <<<"$section" || { echo "  $a.md: standalone section does not take the goal from the prompt"; fails=$((fails+1)); }
  grep -qi 'reply' <<<"$section" || { echo "  $a.md: standalone section does not report in the reply"; fails=$((fails+1)); }
  grep -qF 'Stage: test' <<<"$section" || [ "$a" != test-author ] || { echo "  $a.md: standalone section does not drop the Stage: test requirement"; fails=$((fails+1)); }
  desc="$(sed -n 's/^description: //p' "$f" | head -1)"
  grep -qi 'standalone' <<<"$desc" || { echo "  $a.md: description does not say it also runs standalone"; fails=$((fails+1)); }
  ! grep -qi 'Started by the orchestrating session' <<<"$desc" || { echo "  $a.md: description still says it starts only from the orchestrator"; fails=$((fails+1)); }
done
grep -qi 'never write.* production code\|never writes.* production code' <<<"$(awk -v h="$STANDALONE_HEADING" '$0 == h {on=1; next} on && /^## / {exit} on' "$src/kit/agents/test-author.md")" \
  || { echo "  test-author.md: standalone section keeps no 'never production code' rule"; fails=$((fails+1)); }
grep -qi 'test' <<<"$(awk -v h="$STANDALONE_HEADING" '$0 == h {on=1; next} on && /^## / {exit} on' "$src/kit/agents/builder.md")" \
  || { echo "  builder.md: standalone section keeps no 'never edits tests' rule"; fails=$((fails+1)); }
grep -qi 'edit' <<<"$(awk -v h="$STANDALONE_HEADING" '$0 == h {on=1; next} on && /^## / {exit} on' "$src/kit/agents/reviewer.md")" \
  || { echo "  reviewer.md: standalone section keeps no 'never edits' rule"; fails=$((fails+1)); }
stages="$(sed -n 5p "$src/kit/docs/stages.md")"
grep -qi 'standalone' <<<"$stages" || { echo "  docs/stages.md line 5 does not allow standalone use"; fails=$((fails+1)); }

# --- 4. nothing names the retired hook ---------------------------------------------------------------------
left="$(git -C "$src" grep -n -e flow-gate -e AGENT_KIT_FLOW -- kit tests bin ':!tests/install/standalone-agents.test.sh' ':!tests/install/private-gone.test.sh' 2>/dev/null)"
# a retirement list in kit/bin/install or lib.sh may name flow-gate: that is the only allowed place
left="$(grep -v -E '^kit/bin/(install|lib.sh):' <<<"$left")"
[ -z "$left" ] || { echo "  flow-gate still named:"; cut -c1-140 <<<"$left"; fails=$((fails+1)); }

exit "$fails"
