#!/usr/bin/env bash
# changelog: Commit messages follow Conventional Commits 1.0.0 in every project.
# A project with an agent-kit.json needs `commits_since` in it (catch-up checks commit messages only from that time on)
# and the kit's commit-msg and pre-push hooks in its repo, the current copy (kit-bin/checks/commit-hooks repo --check).
# A folder with no agent-kit.json, or that is not a git repo, does not apply.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_CANNOT_CHECK=3
readonly ADAPTER=agent-kit.json
readonly PRIVATE_ADAPTER=private/agent-kit.json
readonly UTC_STAMP=+%Y-%m-%dT%H:%M:%SZ
here="$(cd -P "$(dirname "$0")" && pwd)"
if [ -f "$1/$ADAPTER" ]; then f="$1/$ADAPTER"
elif [ -f "$1/$PRIVATE_ADAPTER" ]; then f="$1/$PRIVATE_ADAPTER"
else exit "$EXIT_NOT_APPLICABLE"
fi
git -C "$1" rev-parse --git-dir >/dev/null 2>&1 || exit "$EXIT_NOT_APPLICABLE"
command -v jq >/dev/null 2>&1 || exit "$EXIT_CANNOT_CHECK"
name="${f#"$1"/}"
since="$(jq -r 'if type == "object" then (.commits_since // "") else "" end' "$f" 2>/dev/null)" || exit "$EXIT_CANNOT_CHECK"
hook="$("$here/../bin/checks/commit-hooks" repo "$1" --check 2>&1)"; hrc=$?
if [ -n "$since" ] && [ "$hrc" -eq 0 ]; then exit 0; fi
if [ -z "$since" ]; then
  echo "$name has no commits_since, so catch-up does not check commit messages before it lands a branch"
  echo "Add the time the project takes up Conventional Commits 1.0.0, for example: \"commits_since\": \"$(date -u "$UTC_STAMP")\". Older commits are never checked."
else
  echo "This repo does not have the kit's current commit-msg and pre-push hooks, so git takes commit messages that are not Conventional Commits, or pushes branches named any way"
fi
[ "$hrc" -eq 0 ] || echo "$hook"
echo "The rule and the hook: kit/templates/project/AGENTS.md (Branches and worktrees) and kit-bin/checks/commit-hooks --help."
exit 1
