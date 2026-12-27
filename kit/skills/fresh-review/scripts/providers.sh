#!/usr/bin/env bash
# List the other vendors' agent CLIs installed on this machine, one per line: NAME PATH VERSION.
# Prints "none" when there are none. Read-only: runs only `<cli> --version`.
# Usage: scripts/providers.sh
set -euo pipefail
readonly EXIT_USAGE=2
readonly PROVIDER_CLIS=(codex agy grok opencode)
readonly NONE_FOUND=none
[ $# -eq 0 ] || { echo "usage: $0 (no arguments)" >&2; exit "$EXIT_USAGE"; }
found=0
for cli in "${PROVIDER_CLIS[@]}"; do
  path="$(command -v "$cli" 2>/dev/null)" || continue
  ver="$("$cli" --version 2>/dev/null | head -1)" || ver="(--version failed)"
  echo "$cli $path ${ver:-(no version)}"
  found=1
done
[ "$found" -eq 1 ] || echo "$NONE_FOUND"
