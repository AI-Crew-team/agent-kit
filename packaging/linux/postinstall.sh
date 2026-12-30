#!/bin/sh
# Run by dpkg, rpm and apk after the package is in place, on Alpine with busybox's sh. It links the repository file
# where zypper looks for it and says what to do next.
set -eu

# A package made without a repository has neither file, and then nothing brings newer versions by itself.
readonly APT_REPOSITORY=/etc/apt/sources.list.d/agent-kit.sources
readonly RPM_REPOSITORY=/etc/yum.repos.d/agent-kit.repo
# zypper reads its own folder, not the one of the rpm repository file.
readonly ZYPP_FOLDER=/etc/zypp/repos.d
readonly ZYPP_REPOSITORY=$ZYPP_FOLDER/agent-kit.repo
# On Alpine the person adds the repository and this key before the install.
readonly APK_KEY=/etc/apk/keys/agent-kit.rsa.pub
readonly RELEASES=https://github.com/AI-Crew-team/agent-kit/releases/latest

if [ -e "$RPM_REPOSITORY" ] && [ -d "$ZYPP_FOLDER" ] && [ ! -e "$ZYPP_REPOSITORY" ] && [ ! -L "$ZYPP_REPOSITORY" ]; then
  ln -s "$RPM_REPOSITORY" "$ZYPP_REPOSITORY"
fi

echo "agent-kit: type  agent-kit  to start."
echo "agent-kit: installed it with the script before? Run /usr/bin/agent-kit once."
if [ -e "$APK_KEY" ]; then
  echo "agent-kit: to update, run: apk -U upgrade"
elif [ -e "$APT_REPOSITORY" ] || [ -e "$RPM_REPOSITORY" ]; then
  echo "agent-kit: new versions come with your system's updates."
else
  echo "agent-kit: to update, install the newer package from $RELEASES the same way."
fi
