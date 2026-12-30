# shellcheck shell=bash disable=SC2046
# Ubuntu and Debian as root on a bare image: the README line without sudo. tests/linux/ runs it as written.
apt-get update && apt-get install -y wget ca-certificates
d=$(mktemp -d) && chmod 755 "$d" && wget -qO "$d/agent-kit.deb" https://github.com/AI-Crew-team/agent-kit/releases/latest/download/agent-kit_$(dpkg --print-architecture).deb && apt-get update && apt-get install "$d/agent-kit.deb"
