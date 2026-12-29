#!/usr/bin/env bash
# fresh-review's providers.sh lists the other vendors' agent CLIs on PATH: codex, agy (Antigravity CLI, Gemini) and grok
# (Grok Build), never cursor-agent, which left the kit.
source "$(dirname "$0")/../lib/lib.sh"
providers="$src/kit/skills/fresh-review/scripts/providers.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"; mkdir -p "$bin"
fake() { printf '#!/bin/sh\necho "%s 1.0"\n' "$1" >"$bin/$1"; chmod +x "$bin/$1"; }
# A PATH with the fakes and the tools the script itself needs, never the machine's own agent CLIs.
sys="$tmp/sys"; mkdir -p "$sys"
for t in bash head env; do ln -s "$(command -v "$t")" "$sys/$t"; done
run() { out="$(PATH="$bin:$sys" "$sys/bash" "$providers" 2>&1)"; rc=$?; }
names() { awk '{print $1}' <<<"$out" | tr '\n' ' ' | sed 's/ $//'; }

fake cursor-agent
run; check "only cursor-agent" 0 "$rc"
[ "$out" = none ] || { echo "  only cursor-agent on PATH: want 'none', got '$out'"; fails=$((fails+1)); }

fake codex; fake agy; fake grok
run; check "three CLIs" 0 "$rc"
[ "$(names)" = "codex agy grok" ] || { echo "  want 'codex agy grok', got '$(names)'"; fails=$((fails+1)); }
lacks "cursor-agent never listed" "cursor-agent" "$out"
contains "version read" "agy $bin/agy agy 1.0" "$out"

exit $((fails > 0))
