#!/usr/bin/env bash
# changelog: Mutation testing is now a choice per project and per item.
# A project with an agent-kit.json is in the delivery flow, and its `mutation` key says what the mutation gate does there:
# an object (on), the same with "enabled": false (set up, off by default) or false (never set up). Without the key,
# kit-bin/gates/mutation-gate prints nothing and exits 0, every review passes it, and nothing says that nobody decided.
# An `enabled` that is not true or false stops the gate with exit 2, so it fails here too.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly ADAPTER=agent-kit.json
readonly PRIVATE_ADAPTER=private/agent-kit.json
readonly STATE_OK=ok
readonly STATE_MISSING=missing
readonly STATE_BAD_ENABLED=enabled
if [ -f "$1/$ADAPTER" ]; then f="$1/$ADAPTER"
elif [ -f "$1/$PRIVATE_ADAPTER" ]; then f="$1/$PRIVATE_ADAPTER"
else exit "$EXIT_NOT_APPLICABLE"
fi
command -v jq >/dev/null 2>&1 || exit "$EXIT_CANNOT_CHECK"
state="$(jq -r --arg ok "$STATE_OK" --arg missing "$STATE_MISSING" --arg bad_enabled "$STATE_BAD_ENABLED" '
  if type != "object" then $missing
  elif .mutation == false then $ok
  elif (.mutation | type) != "object" then $missing
  elif (.mutation | has("enabled")) and ((.mutation.enabled | type) != "boolean") then $bad_enabled
  else $ok end' "$f" 2>/dev/null)" || exit "$EXIT_CANNOT_CHECK"
case "$state" in
  "$STATE_OK") exit 0 ;;
  "$STATE_BAD_ENABLED") echo "${f#"$1"/} has a mutation.enabled that is not true or false, so the mutation gate stops with exit 2" ;;
  *) echo "${f#"$1"/} has no mutation key, so the mutation gate tests nothing on this project's changes" ;;
esac
echo "Choose one of three states for \"mutation\" in ${f#"$1"/} (kit docs/project-adapter.md has an example):"
echo "On: \"mutation\": {\"tool\", \"reader\", \"test\"}. Every change is mutation-tested."
echo "Set up, off by default: the same object with \"enabled\": false. You turn it on for one item with mutation:on."
echo "Never set up: set \"mutation\": false."
echo "The readers are stryker (JavaScript, TypeScript), gremlins (Go), mutmut (Python) and cargo-mutants (Rust); vet the tool first (docs/vetting.md)."
exit 1
