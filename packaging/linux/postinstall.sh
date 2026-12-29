#!/bin/sh
# Run by dpkg and rpm after the package is in place. It only says what to do next.
set -eu

# A package made without a repository has neither file, and then nothing brings newer versions by itself.
readonly APT_REPOSITORY=/etc/apt/sources.list.d/agent-kit.sources
readonly RPM_REPOSITORY=/etc/yum.repos.d/agent-kit.repo
readonly RELEASES=https://github.com/AI-Crew-team/agent-kit/releases/latest

echo "agent-kit: type  agent-kit  to start."
echo "agent-kit: installed it with the script before? Run /usr/bin/agent-kit once."
if [ -e "$APT_REPOSITORY" ] || [ -e "$RPM_REPOSITORY" ]; then
  echo "agent-kit: new versions come with your system's updates."
else
  echo "agent-kit: to update, install the newer package from $RELEASES the same way."
fi
