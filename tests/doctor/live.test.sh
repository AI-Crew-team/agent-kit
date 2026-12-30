#!/usr/bin/env bash
# doctor --project runs the kit's project checks; doctor --live reads one headless session's events.
# A fake claude on PATH prints a canned stream-json run, so no model is called.
source "$(dirname "$0")/../lib/lib.sh"
readonly BROKEN_CHECK_EXIT=7
readonly PASS_TWO_CHECKS=2
readonly PASS_THREE_CHECKS=3
# the kit's checks lie in project-checks/ and one folder below it
readonly CHECK_DEPTH=2
fixture
mkdir -p "$repo/kit/bin" "$repo/kit/skills/alpha" "$repo/kit/rules" "$repo/kit/settings/claude" "$repo/kit/agents" "$repo/kit/docs"
cp -R "$src"/kit/bin/. "$repo/kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$repo/kit/"
cp -R "$src/kit/project-checks" "$repo/kit/"
kit="$repo/kit"; prof="$tmp/profile"; mkdir -p "$prof"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$kit/rules/AGENTS.global.why.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
echo "doc" >"$kit/docs/stages.md"
printf -- '---\nname: finder\ndescription: Finds.\ntier: light\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nFind it.\n' >"$kit/agents/finder.md"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1 || echo "  fixture install failed"
proj="$tmp/project"; mkdir -p "$proj"; echo '# p' >"$proj/AGENTS.md"
doc() { "$kit/bin/doctor" "$@" 2>&1; }
# Every kit project check that does not pass or fail here does not apply, so the total follows the files in kit/project-checks.
checks_total="$(find "$repo/kit/project-checks" -mindepth 1 -maxdepth "$CHECK_DEPTH" -name '*.sh' -not -path '*/lib/*' | wc -l | tr -d " ")"
counts() { echo "project checks: $1 pass, $((checks_total - $1)) do not apply"; }

# --- project checks -------------------------------------------------------------
# A project with an ESLint config at its root that does not set a rule ending in comment-limit to error fails comment-limit; setting it passes.
cl="$tmp/eslint-project"; mkdir -p "$cl"; echo "# p" >"$cl/AGENTS.md"; echo "export default [{ rules: { 'no-debugger': 'error' } }]" >"$cl/eslint.config.js"
out="$(doc --project "$cl")"; check "no comment rule fails" 1 $?
contains "comment-limit named" "FAIL project check comment-limit:" "$out"
contains "comment-limit message names the rule" "comment-limit" "$(grep -F "FAIL project check comment-limit:" <<<"$out")"
echo "export default [{ rules: { 'local/comment-limit': 'error' } }]" >"$cl/eslint.config.js"
out="$(doc --project "$cl")"; check "comment rule set to error passes" 0 $?
contains "comment-limit counted as a pass" "$(counts 1)" "$out"
out="$(doc --project "$proj")"; check "project without .mcp.json" 0 $?
contains "checks counted" "$(counts 0)" "$out"
echo '{"mcpServers": {"playwright": {"command": "npx", "args": ["--no", "playwright-mcp", "--isolated"]}}}' >"$proj/.mcp.json"
out="$(doc --project "$proj")"; check "missing step fails" 1 $?
contains "names the check" "FAIL project check npm-playwright-separator: the playwright server" "$out"
contains "shows the fix" 'add "--" to args right after "--no"' "$out"
echo '{"mcpServers": {"playwright": {"command": "npx", "args": ["--no", "--", "playwright-mcp"]}}}' >"$proj/.mcp.json"
out="$(doc --project "$proj")"; check "step done" 0 $?
contains "pass counted" "$(counts 1)" "$out"
# A project in the delivery flow without a mutation key fails mutation-configured, wherever its agent-kit.json lives.
mkdir -p "$proj/private"; echo '{"check": "true"}' >"$proj/private/agent-kit.json"
out="$(doc --project "$proj")"; check "no mutation key fails" 1 $?
contains "mutation check named" "FAIL project check mutation-configured: private/agent-kit.json has no mutation key" "$out"
contains "names the readers" "stryker (JavaScript, TypeScript), gremlins (Go), mutmut (Python) and cargo-mutants (Rust)" "$out"
contains "names the opt-out" 'set "mutation": false' "$out"
# The message names the three states (on, set up and off by default, never set up) and how to choose one.
/usr/bin/grep -qiE '"enabled": ?false' <<<"$out" || { echo "  missing key: the message does not say how to set it up off by default (\"enabled\": false)"; fails=$((fails+1)); }
/usr/bin/grep -qi 'off by default' <<<"$out" || { echo "  missing key: the message does not name the state 'off by default'"; fails=$((fails+1)); }
echo '{"check": "true", "mutation": {"tool": "t", "reader": "stryker", "test": "true"}}' >"$proj/private/agent-kit.json"
out="$(doc --project "$proj")"; check "mutation key passes" 0 $?
contains "both pass" "$(counts $PASS_TWO_CHECKS)" "$out"
# "mutation": false is the project's choice to run without mutation testing: the check passes.
echo '{"check": "true", "mutation": false}' >"$proj/private/agent-kit.json"
out="$(doc --project "$proj")"; check "mutation off passes" 0 $?
contains "off counts as pass" "$(counts $PASS_TWO_CHECKS)" "$out"
# Set up and off by default is a stated choice too; enabled, when present, is true or false.
for e in false true; do
  echo "{\"check\": \"true\", \"mutation\": {\"enabled\": $e, \"tool\": \"t\", \"reader\": \"stryker\", \"test\": \"true\"}}" >"$proj/private/agent-kit.json"
  out="$(doc --project "$proj")"; check "mutation enabled $e passes" 0 $?
  contains "enabled $e counts as pass" "$(counts $PASS_TWO_CHECKS)" "$out"
done
for e in '"no"' '"false"' 0; do
  echo "{\"check\": \"true\", \"mutation\": {\"enabled\": $e, \"tool\": \"t\", \"reader\": \"stryker\", \"test\": \"true\"}}" >"$proj/private/agent-kit.json"
  out="$(doc --project "$proj")"; check "mutation enabled $e fails" 1 $?
  contains "enabled $e: the check is named" "FAIL project check mutation-configured:" "$out"
  contains "enabled $e: the key is named" "enabled" "$out"
done
# A tracker block with set_status and no moments map fails tracker-moments (the kit's own step: run /scaffold); a migrated
# one passes. A project with no tracker block is not asked, so the check does not apply there (the counts above).
M='{"planning-started": null, "spec-approved": null, "build-started": "t move <N> in-progress", "build-finished": null, "landed": null, "release-checked": null, "released": null, "sent-back": null}'
echo '{"check": "true", "mutation": false, "tracker": {"show": "t show <N>", "set_status": "t set-status <N>"}}' >"$proj/private/agent-kit.json"
out="$(doc --project "$proj")"; check "set_status without moments fails" 1 $?
contains "tracker-moments named" "FAIL project check tracker-moments:" "$out"
contains "tracker-moments says /scaffold" "/scaffold" "$out"
echo "{\"check\": \"true\", \"mutation\": false, \"tracker\": {\"writes\": \"auto\", \"moments\": $M}}" >"$proj/private/agent-kit.json"
out="$(doc --project "$proj")"; check "migrated tracker passes" 0 $?
contains "all three apply and pass" "$(counts $PASS_THREE_CHECKS)" "$out"
echo '{"check": "true", "mutation": false, "tracker": {"writes": "auto", "moments": {"build-started": null}}}' >"$proj/private/agent-kit.json"
out="$(doc --project "$proj")"; check "a map that lacks keys fails" 1 $?
contains "tracker-moments named for a short map" "FAIL project check tracker-moments:" "$out"
# the changelog comment on line 2 names this release's step, not the old one
line2="$(sed -n 2p "$kit/project-checks/mutation-configured.sh")"
case "$line2" in
  "# changelog: A project in the delivery flow without a "*"is now flagged."*) echo "  mutation-configured.sh line 2 is the old changelog comment"; fails=$((fails+1)) ;;
  "# changelog: "?*) ;;
  *) echo "  mutation-configured.sh line 2 is not a '# changelog:' comment"; fails=$((fails+1)) ;;
esac
rm -r "$proj/private"; echo '{"mutation": "yes"}' >"$proj/agent-kit.json"
out="$(doc --project "$proj")"; check "mutation key that is not an object fails" 1 $?
contains "root adapter named" "FAIL project check mutation-configured: agent-kit.json has no mutation key" "$out"
rm "$proj/agent-kit.json"
# A broken check is a failure, not a pass.
printf '#!/usr/bin/env bash\nexit %s\n' "$BROKEN_CHECK_EXIT" >"$kit/project-checks/broken.sh"
out="$(doc --project "$proj")"; check "broken check fails" 1 $?
contains "broken check named" "broken: the check itself broke (exit $BROKEN_CHECK_EXIT)" "$out"
rm "$kit/project-checks/broken.sh"

# --- live -----------------------------------------------------------------------
bin="$tmp/bin"; mkdir -p "$bin"
cat >"$bin/claude" <<'FAKE'
#!/usr/bin/env bash
# Records its arguments, cwd and env; prints $FAKE_STREAM.
{ printf '%s\n' "$@"; echo "cwd=$PWD"; echo "cfg=${CLAUDE_CONFIG_DIR:-}"; echo "probe=${AGENT_KIT_UPDATE_CHECK:-}"; } >"$FAKE_ARGS"
cat "$FAKE_STREAM"
FAKE
chmod +x "$bin/claude"
export FAKE_ARGS="$tmp/args" FAKE_STREAM="$tmp/stream"
good() {
  cat <<JSON
{"type":"system","subtype":"hook_response","hook_event":"SessionStart","stdout":"{\"hookSpecificOutput\":{\"additionalContext\":\"update-check: probe\"}}"}
{"type":"system","subtype":"init","skills":["alpha","other"],"agents":["finder","Explore"],"mcp_servers":[{"name":"playwright","status":"connected"}],"plugins":[]}
{"type":"system","subtype":"hook_response","hook_event":"PreToolUse","stdout":"{\"hookSpecificOutput\":{\"permissionDecision\":\"deny\",\"permissionDecisionReason\":\"bg-job: this command\"}}"}
{"type":"result","subtype":"success","total_cost_usd":0.005}
JSON
}
live() { PATH="$bin:$PATH" doc --profile "$prof" --project "$proj" --live; }
good >"$FAKE_STREAM"
out="$(live)"; check "live, all good" 0 $?
contains "mcp ok" "MCP server playwright: connected" "$out"
contains "skills ok" "the profile's kit skills and agents loaded" "$out"
contains "hook ok" "SessionStart hook update-check ran" "$out"
contains "bg-job ok" "PreToolUse hook bg-job refused" "$out"
contains "cost shown" 'cost: $0.005' "$out"
args="$(cat "$FAKE_ARGS")"
contains "haiku" "haiku" "$args"; contains "budget" "--max-budget-usd" "$args"; contains "hook events" "--include-hook-events" "$args"
contains "ran in the project" "cwd=$proj" "$args"
contains "profile passed" "cfg=$(cd "$prof" && pwd)" "$args"
contains "probe mode" "probe=probe" "$args"
# The live session runs on the Claude Code light tier from the kit's tiers.json, not a model written in doctor.
cp "$kit/tiers.json" "$tmp/tiers.keep"
jq '.claude.light = {"model": "claude-haiku-5-5"}' "$tmp/tiers.keep" >"$kit/tiers.json"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1
live >/dev/null
[ "$(grep -A1 -x -- '--model' "$FAKE_ARGS" | tail -n 1)" = claude-haiku-5-5 ] || { echo "  live: --model is not the light tier's claude-haiku-5-5"; fails=$((fails+1)); }
cp "$tmp/tiers.keep" "$kit/tiers.json"; "$kit/bin/install" --profile "$prof" >/dev/null 2>&1

good | sed 's/"connected"/"failed"/' >"$FAKE_STREAM"
out="$(live)"; check "mcp failed" 1 $?; contains "mcp named" "MCP server playwright: failed" "$out"
contains "mcp next step" "claude mcp get playwright" "$out"
contains "events kept" "the session's events:" "$out"
good | sed 's/"alpha",//' >"$FAKE_STREAM"
out="$(live)"; check "skill missing" 1 $?; contains "skill named" "not loaded: skill:alpha" "$out"
contains "reinstall command" "Fix: $kit/bin/install --profile $(cd "$prof" && pwd)" "$out"
good | sed 's/"finder",//' >"$FAKE_STREAM"
out="$(live)"; check "agent missing" 1 $?; contains "agent named" "agent:finder" "$out"
good | grep -v SessionStart >"$FAKE_STREAM"
out="$(live)"; check "no session hook" 1 $?; contains "hook named" "update-check did not run" "$out"
contains "hook fix" "Fix: $kit/bin/install" "$out"
good | grep -v PreToolUse >"$FAKE_STREAM"
out="$(live)"; check "no bg-job" 1 $?; contains "bg-job named" "bg-job did not refuse" "$out"
good | sed 's/"plugins":\[\]/"plugins":[],"plugin_errors":[{"name":"x","error":"boom"}]/' >"$FAKE_STREAM"
out="$(live)"; check "plugin error" 1 $?; contains "plugin error named" "plugin or MCP error" "$out"
: >"$FAKE_STREAM"
out="$(live)"; check "no session" 1 $?; contains "no session named" "the session did not start" "$out"
# Claude and jq can share the same bin directory. Keep doctor's tools available without exposing the real Claude.
readonly NO_CLAUDE_BIN="$tmp/no-claude"
readonly SYSTEM_PATH="/usr/bin:/bin"
readonly DOCTOR_TOOLS=(jq gitleaks git shasum node)
mkdir -p "$NO_CLAUDE_BIN"
for tool in "${DOCTOR_TOOLS[@]}"; do
  path="$(type -P "$tool")" || continue
  ln -s "$path" "$NO_CLAUDE_BIN/$tool" || exit 1
done
readonly NO_CLAUDE_PATH="$NO_CLAUDE_BIN:$SYSTEM_PATH"
if PATH="$NO_CLAUDE_PATH" command -v claude >/dev/null; then echo "  fixture: claude is still on PATH"; exit 1; fi
out="$(PATH="$NO_CLAUDE_PATH" "$kit/bin/doctor" --project "$proj" --live 2>&1)"; check "no claude" 1 $?
contains "no claude named" "claude is not on PATH" "$out"

exit "$fails"
