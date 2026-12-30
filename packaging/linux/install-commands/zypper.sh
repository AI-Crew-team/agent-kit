# shellcheck shell=bash disable=SC2046
# openSUSE Leap: the README line. tests/linux/ runs it as written.
sudo rpm --import https://packages.ai-crew.dev/agent-kit.asc && sudo zypper install https://github.com/AI-Crew-team/agent-kit/releases/latest/download/agent-kit.$(uname -m).rpm
