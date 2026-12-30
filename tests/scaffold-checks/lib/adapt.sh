# shellcheck shell=bash
# Shared helpers of the adapt mode suites: an existing project made in a mktemp folder, its answers, and scaffold.sh run
# from a copy of the kit whose bin/doctor is a stub (one real doctor takes about a minute).
# the constants are read by the suites that source this file
# shellcheck disable=SC2034

# shellcheck source=tests/scaffold-checks/lib/scaffold.sh
source "$(dirname "${BASH_SOURCE[0]}")/scaffold.sh"
readonly OWN_CHECK='make check'

fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for entry in "$src"/kit/*; do name="$(basename "$entry")"; case "$name" in bin | skills) ;; *) ln -s "$entry" "$fk/$name" ;; esac; done
for entry in "$src"/kit/bin/*; do name="$(basename "$entry")"; [ "$name" = doctor ] || ln -s "$entry" "$fk/bin/$name"; done
cp -R "$src/kit/skills/scaffold" "$fk/skills/scaffold"
printf '#!/bin/sh\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
export SC="$fk/skills/scaffold/scripts/scaffold.sh"

# repo CASE: an empty project, P; put PATH LINE...; commit: main and develop at one commit
repo() { P="$tmp/ws/$1/proj"; A="$tmp/in/$1.json"; mkdir -p "$P"; git -C "$P" init -q -b main; put Makefile 'check:' "	true"
  put AGENTS.md '# Proj rules'; }
put() { local path="$1"; shift; mkdir -p "$(dirname "$P/$path")"; printf '%s\n' "$@" >"$P/$path"; }
commit() { git -C "$P" add -A; git -C "$P" commit -q -m first; git -C "$P" branch develop; }
# adapt_answers LAYOUT [JQ_FILTER]
adapt_answers() {
  jq -n --arg t "$P" --arg lay "$1" --arg check "$OWN_CHECK" --argjson m "$moments" '{
    mode: "adapt", name: "proj", target: $t, layout: $lay, code_host: "git", dev_branch: "develop", prod_branch: "main",
    dev_deploy: "echo deploy dev", prod_deploy: "echo deploy prod", check: $check, test_paths: ["test/**"],
    runtime_paths: ["src/**"], preview: "echo started", preview_stop: "echo stopped", smoke: "echo smoke",
    smoke_prod: "echo smoke prod", e2e: "echo e2e", tracker: "file", writes: "ask", moments: $m, sizes: {}, mutation: "off",
    lookups: [] }' | jq "${2:-.}" >"$A"
}
adapt() { sc --answers "$A" --yes; }
# on_kit_branch LABEL: the branch the kit's files are on is checked out
on_kit_branch() { git -C "$P" checkout -q kit-setup 2>/dev/null || fail "$1: no kit-setup branch"; }
# nothing_written LABEL: a refused project is as it was
nothing_written() {
  is "$1: no change in the tree" "" "$(git -C "$P" status --porcelain 2>&1)"
  no_ "$1: no kit-setup branch" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
  no_ "$1: no private/scripts" test -e "$P/private/scripts"
}
