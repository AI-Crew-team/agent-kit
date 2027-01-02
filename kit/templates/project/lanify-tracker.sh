#!/usr/bin/env bash
# tracker.sh for a project on Lanify: finds the kit and hands its arguments and stdin to `kit-bin/host/lanify`, which gets the
# token and runs the kit's own adapter. This script never sees the token, and a kit update needs no new copy of it.
# Copy it into your project as scripts/tracker.sh, set `tracker.project` in agent-kit.json to the Lanify project key, and
# start each command that writes with AGENT_KIT_LANIFY_WRITE=1, for example
#   "landed": "AGENT_KIT_LANIFY_WRITE=1 scripts/tracker.sh move <N> 'Dev Testing'"
#
# Commands: new [SIZE] | show N | size N | create-slice N [item] | file-bug Bug|Critical | move N STATUS [--close] | statuses |
#   search TEXT | set-spec-link N URL | check-spec-link N URL | description N | set-description N REVISION. The kit's templates/project/trackers/lanify.sh describes them and their exit codes. Exit 2 when no kit is found.
# It looks for kit-bin in $CLAUDE_CONFIG_DIR, ~/.claude, $CODEX_HOME, ~/.codex, ~/.gemini/config, $GROK_HOME and ~/.grok, and takes the first that has the tool.
# It runs from its own folder, so the project key is that of the repo it lies in, wherever you call it from.
set -eu
unset CDPATH   # a set CDPATH makes `cd` print and can pick another folder
readonly EXIT_USAGE=2
readonly TOOL="kit-bin/host/lanify"

tool=""
for home in "${CLAUDE_CONFIG_DIR:-}" "$HOME/.claude" "${CODEX_HOME:-}" "$HOME/.codex" "$HOME/.gemini/config" "${GROK_HOME:-}" "$HOME/.grok"; do
  if [ -n "$home" ] && [ -x "$home/$TOOL" ]; then tool="$(cd "$home" && pwd)/$TOOL"; break; fi
done
[ -n "$tool" ] || { echo "tracker: $TOOL not found in \$CLAUDE_CONFIG_DIR, ~/.claude, \$CODEX_HOME, ~/.codex, ~/.gemini/config, \$GROK_HOME or ~/.grok; install or update the kit" >&2; exit "$EXIT_USAGE"; }
case "${AGENT_KIT_PROJECT:-}" in '' | /*) ;; *) export AGENT_KIT_PROJECT="$PWD/$AGENT_KIT_PROJECT" ;; esac
cd "$(dirname "$0")"
exec "$tool" "$@"
