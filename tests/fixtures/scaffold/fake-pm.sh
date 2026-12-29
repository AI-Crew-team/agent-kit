#!/bin/sh
# Fake package manager. The test copies this file to a folder first on PATH as pnpm, npm and npx. It records its
# arguments, one line per call (the tool's name, then each argument, all joined by 0x1f), to $PM_LOG, and it never
# touches the network. Installing a package writes the lockfile of that tool and a node_modules folder, as the real one does.
tool="$(basename "$0")"
ARG_SEP="$(printf '\037')"
readonly ARG_SEP
if [ -n "${PM_LOG:-}" ]; then { printf '%s' "$tool"; for a in "$@"; do printf '%s%s' "$ARG_SEP" "$a"; done; printf '\n'; } >>"$PM_LOG"; fi
# The real pnpm refuses -w / --workspace-root outside a workspace (no pnpm-workspace.yaml in this folder or above it).
if [ "$tool" = pnpm ]; then
  for a in "$@"; do
    case "$a" in
      -w | --workspace-root)
        d="$PWD"; found=0
        while :; do
          if [ -f "$d/pnpm-workspace.yaml" ]; then found=1; break; fi
          [ "$d" != / ] || break
          d="$(dirname "$d")"
        done
        if [ "$found" = 0 ]; then
          echo "ERR_PNPM_NOT_IN_WORKSPACE  --workspace-root may only be used inside a workspace" >&2
          exit 1
        fi ;;
    esac
  done
fi
case "$tool ${1:-}" in
  "pnpm add") lock=pnpm-lock.yaml ;;
  "npm install" | "npm i" | "npm add") lock=package-lock.json ;;
  *) exit 0 ;;
esac
mkdir -p node_modules/@playwright/mcp
echo '{"name":"@playwright/mcp"}' >node_modules/@playwright/mcp/package.json
echo "lockfileVersion: fake" >"$lock"
exit 0
