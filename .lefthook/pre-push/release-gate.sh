#!/bin/sh
# Runs bin/release-gate as a lefthook script, not a command. lefthook 2.2.2 skips a pre-push command when
# `git diff --name-only HEAD @{push}` is empty, so a tag pushed after its commit never reached the gate.
# A script job is not skipped that way. lefthook passes git's pre-push lines on stdin (use_stdin in lefthook.yml), and
# to one script only, so this one also runs the branch name check (check-branch.sh) on the same lines.
top="$(git rev-parse --show-toplevel)"
input="$(cat)"
printf '%s\n' "$input" | bash "$top/kit/templates/project/check-branch.sh" --pre-push || exit 1
printf '%s\n' "$input" | exec "$top/bin/release-gate"
