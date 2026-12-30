#!/usr/bin/env bash
# fmt-probe.sh: the formatter dry run for a web project. It formats a copy of fixtures/sample.vue (a template, a script and a
# style block) with oxfmt and compares the result with fixtures/sample.expected.vue.
#   Same: prints `oxfmt`, exit 0.   Not the same, no oxfmt, or oxfmt failed: prints `prettier: <reason>`, exit 1.
# Lookup order: oxfmt on PATH, then `pnpm exec oxfmt` from the current folder (a project dev dependency), then prettier.
# AGENT_KIT_OXFMT names the command (default `oxfmt`); it formats the one path it gets in place. Writes only to a temp folder.
set -u
readonly EXIT_PRETTIER=1
readonly DEFAULT_COMMAND="oxfmt"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
cmd="${AGENT_KIT_OXFMT:-$DEFAULT_COMMAND}"
fail() { echo "prettier: $1"; exit "$EXIT_PRETTIER"; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cp "$here/fixtures/sample.vue" "$tmp/sample.vue" || fail "the fixture is missing"
# installed means it answers its version call: a version manager's shim with no version set is on PATH and fails
if command -v "$cmd" >/dev/null 2>&1 && "$cmd" --version >/dev/null 2>&1; then run=("$cmd")
elif [ -z "${AGENT_KIT_OXFMT:-}" ] && command -v pnpm >/dev/null 2>&1 && pnpm exec "$cmd" --version >/dev/null 2>&1; then run=(pnpm exec "$cmd")
else fail "$cmd not found"
fi
"${run[@]}" "$tmp/sample.vue" >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] || fail "$cmd exit $rc"
cmp -s "$tmp/sample.vue" "$here/fixtures/sample.expected.vue" || fail "the output of $cmd differs from the expected file"
echo "$DEFAULT_COMMAND"
