#!/usr/bin/env bash
# The pipeline's install lines for adapted repositories. Every case is red until the fix lands.
#
# Interface these tests fix (the builder implements exactly this):
#   2. Adapt mode (own-machine, pipeline file written): the install lines come from the repository. pnpm-lock.yaml gives
#      `pnpm install --frozen-lockfile`, package-lock.json gives `npm ci`, go.mod gives `go mod download`. The same file in a
#      first-level folder gives `cd <folder> && <command>`. No lockfile and no go.mod: no install line.
# reads: kit/skills/scaffold kit/templates/project tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-install.sh
source "$(dirname "$0")/../setup/scaffold-install.sh"

# --- 2. adapt mode ------------------------------------------------------------------------------------------------------------------
fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for e in "$src"/kit/*; do n="$(basename "$e")"; case "$n" in bin|skills) ;; *) ln -s "$e" "$fk/$n" ;; esac; done
for e in "$src"/kit/bin/*; do n="$(basename "$e")"; [ "$n" = doctor ] || ln -s "$e" "$fk/bin/$n"; done
cp -R "$sk" "$fk/skills/scaffold"
printf '#!/bin/sh\necho "doctor: stub"\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
fksc="$fk/skills/scaffold/scripts/scaffold.sh"
# arepo CASE FILE...: a repository with commits and the given files (paths relative to the root, each with one line)
arepo() {
  local c="$1" f p="$tmp/ws/$1/proj"; shift
  mkdir -p "$p/src"; git -C "$p" init -q -b main
  printf 'echo hello\n' >"$p/src/app.sh"; printf '# Proj\n' >"$p/README.md"; printf '# Rules\n\nUse tabs.\n' >"$p/AGENTS.md"; printf '@AGENTS.md\n' >"$p/CLAUDE.md"
  for f in "$@"; do mkdir -p "$(dirname "$p/$f")"; printf 'x\n' >"$p/$f"; done
  git -C "$p" add -A; git -C "$p" commit -q -m first; git -C "$p" branch develop
}
# go_profile CASE: the answers filter that names the profile of a repository with a Go module
go_profile() {
  if [ -f "$tmp/ws/$1/proj/go.mod" ] || [ -f "$tmp/ws/$1/proj/$SERVER_PART/go.mod" ]; then echo '.profile = "go-server"'; else echo .; fi
}
aans() {
  jq -n --arg t "$tmp/ws/$1/proj" --arg host "$2" --arg port "$PREVIEW_PORT" --arg da "$DEV_URL" --arg pa "$PROD_URL" '{
    mode: "adapt", name: "proj", target: $t, layout: "committed", code_host: $host,
    dev_branch: "develop", prod_branch: "main", dev_deploy: "", prod_deploy: "",
    check: "true", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    smoke: "", smoke_prod: "", e2e: "echo e2e", tracker: "file", writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: [], hosting: "own-machine", dev_address: $da, prod_address: $pa, tag_format: "semver"
  }' | jq "$(go_profile "$1")" >"$tmp/in/$1.json"
  AA="$tmp/in/$1.json"
}
# adapted CASE HOST FILE...: adapt the repository and set body to the check job of the written pipeline
adapted() {
  local c="$1" h="$2"; shift "$ARGS_SKIPPED"
  arepo "$c" "$@"; aans "$c" "$h"
  SC="$fksc" sc "$c" --answers "$AA" --yes; unset SC
  is "adapt $c: exit" 0 "$rc"
  [ "$rc" = 0 ] || echo "  adapt $c output: $(head -c "$OUT_SHOWN" <<<"$out")"
  rm -rf "${tmp:?}/k-$c"; mkdir -p "$tmp/k-$c"; git -C "$tmp/ws/$c/proj" archive kit-setup | tar -x -C "$tmp/k-$c"
  body="$(job "$tmp/k-$c/$(pipefile "$h")" "$h")"
  [ -n "$body" ] || bad "adapt $c: no check job found"
}
for host in github gitlab; do
  adapted "ad-pnpm-$host" "$host" pnpm-lock.yaml
  contains "adapt pnpm/$host: the pnpm install" "$PNPM_CMD" "$body"
  before "adapt pnpm/$host: install before the check" "$body" "$PNPM_CMD" "$CHECK_LINE"
  adapted "ad-npm-$host" "$host" package-lock.json
  contains "adapt npm/$host: npm ci" "$NPM_CMD" "$body"
  before "adapt npm/$host: install before the check" "$body" "$NPM_CMD" "$CHECK_LINE"
  adapted "ad-go-$host" "$host" go.mod
  contains "adapt go/$host: the module download" "$GO_CMD" "$body"
  before "adapt go/$host: download before the check" "$body" "$GO_CMD" "$CHECK_LINE"
  adapted "ad-bare-$host" "$host"
  lacks "adapt bare/$host: no install line" "install" "$body"
  lacks "adapt bare/$host: no npm ci" "$NPM_CMD" "$body"
  lacks "adapt bare/$host: no module download" "mod download" "$body"
done
adapted "ad-sub" github "$SUB_DIR/pnpm-lock.yaml" "server/go.mod"
contains "adapt subfolder: the lockfile's folder" "cd $SUB_DIR && $PNPM_CMD" "$body"
contains "adapt subfolder: the go.mod's folder" "cd server && $GO_CMD" "$body"
before "adapt subfolder: installs before the check" "$body" "cd $SUB_DIR && $PNPM_CMD" "$CHECK_LINE"

[ "$fails" = 0 ] && echo "install: all tests pass"
exit "$fails"
