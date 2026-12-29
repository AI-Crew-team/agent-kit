# shellcheck shell=bash disable=SC2046
# Ubuntu and Debian: the README line. tests/linux/ runs it as written.
d=$(mktemp -d) && chmod 755 "$d" && wget -qO "$d/agent-kit.deb" https://github.com/AI-Crew-team/agent-kit/releases/latest/download/agent-kit_$(dpkg --print-architecture).deb && sudo apt-get update && sudo apt-get install "$d/agent-kit.deb"
