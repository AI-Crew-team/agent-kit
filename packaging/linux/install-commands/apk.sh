# shellcheck shell=sh
# Alpine, as root: the README line. tests/linux/ runs it as written. -U reads the list of the repository just added.
wget -qO /etc/apk/keys/agent-kit.rsa.pub https://packages.ai-crew.dev/apk/agent-kit.rsa.pub && echo https://packages.ai-crew.dev/apk/stable >>/etc/apk/repositories && apk -U add agent-kit
