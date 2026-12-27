#!/usr/bin/env bash
# changelog: The stages announce moments and the project decides what each does in its tracker.
# A project whose agent-kit.json has a `tracker` block needs tracker.writes (auto, ask or never) and a tracker.moments map
# with the eight moments. Without them kit-bin/stages/tracker-moment refuses to run.
# A project with no `tracker` block does not apply.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly ADAPTER=agent-kit.json
readonly PRIVATE_ADAPTER=private/agent-kit.json
readonly STATE_OK=ok
readonly STATE_NO_TRACKER=none
if [ -f "$1/$ADAPTER" ]; then f="$1/$ADAPTER"
elif [ -f "$1/$PRIVATE_ADAPTER" ]; then f="$1/$PRIVATE_ADAPTER"
else exit "$EXIT_NOT_APPLICABLE"
fi
command -v jq >/dev/null 2>&1 || exit "$EXIT_CANNOT_CHECK"
name="${f#"$1"/}"
problem="$(jq -r --arg ok "$STATE_OK" --arg none "$STATE_NO_TRACKER" '
  def moments: ["planning-started", "spec-approved", "build-started", "build-finished", "landed", "release-checked", "released", "sent-back"];
  if type != "object" or (.tracker | type) != "object" then $none
  elif (.tracker.moments | type) != "object" or (.tracker.moments | length) == 0 then "has a tracker block with no tracker.moments map"
  else ([moments[] as $m | select(.tracker.moments | has($m) | not) | $m]) as $miss
    | if ($miss | length) > 0 then "has a tracker.moments map with no \($miss | map("\"" + . + "\"") | join(", ")) key"
      elif (.tracker.writes | . == "auto" or . == "ask" or . == "never") | not then "has a tracker block with no tracker.writes of auto, ask or never"
      else $ok end
  end' "$f" 2>/dev/null)" || exit "$EXIT_CANNOT_CHECK"
case "$problem" in
  "$STATE_NO_TRACKER") exit "$EXIT_NOT_APPLICABLE" ;;
  "$STATE_OK") exit 0 ;;
esac
echo "$name $problem, so the stages cannot tell what each moment does in your tracker"
echo "Run /scaffold in this project: it proposes a moment for each status of your tracker, asks which you want, and writes tracker.writes and tracker.moments."
echo "The eight moments are planning-started, spec-approved, build-started, build-finished, landed, release-checked, released and sent-back; each takes a command, an agent: line, an owner: line or null."
echo "Until then kit-bin/stages/tracker-moment exits 2 and the stages cannot update your tracker (docs/project-adapter.md)."
exit 1
