#!/usr/bin/env bash
# The pipeline's install lines for projects with parts and for adapted repositories. Every case is red until the fix lands.
#
# Interface these tests fix (the builder implements exactly this):
#   1. Several parts in one repo (repo_layout one-repo): the check job installs once per part, in that part's folder, before
#      `scripts/pipeline.sh check`: `cd <part> && pnpm install --frozen-lockfile` for a part whose package_manager is pnpm
#      (`npm ci` for npm), `cd <part> && go mod download` for a part whose needs list go. A part that needs neither gets no line.
#      GitHub and GitLab alike. A single-part project keeps its unfolded lines (no `cd`).
#   2. Adapt mode (own-machine, pipeline file written): the install lines come from the repository. pnpm-lock.yaml gives
#      `pnpm install --frozen-lockfile`, package-lock.json gives `npm ci`, go.mod gives `go mod download`. The same file in a
#      first-level folder gives `cd <folder> && <command>`. No lockfile and no go.mod: no install line.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly ARGS_SKIPPED=2
readonly OUT_SHOWN=300
readonly PREVIEW_PORT=4173
readonly DEV_URL="http://localhost:8080"
readonly PROD_URL="https://app.example.test"
readonly CHECK_LINE="scripts/pipeline.sh check"
readonly PNPM_CMD="pnpm install --frozen-lockfile"
readonly NPM_CMD="npm ci"
readonly GO_CMD="go mod download"
readonly WEB_PART="web"
readonly SERVER_PART="server"
readonly SITE_PART="site"
readonly SUB_DIR="frontend"
readonly GO_VERSION="1.22"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/ws"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER CI
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
FIX="$src/tests/fixtures/scaffold"
sk="$src/kit/skills/scaffold"
sc="$sk/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

stub="$tmp/stub"; mkdir -p "$stub"
for t in pnpm npm npx; do cp "$FIX/fake-pm.sh" "$stub/$t"; chmod +x "$stub/$t"; done
printf '#!/bin/sh\nexit 0\n' >"$stub/go"; chmod +x "$stub/go"
export PATH="$stub:$PATH"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
bad() { echo "  $1"; fails=$((fails+1)); }
before() {
  local a b
  a="$(grep -nF -- "$3" <<<"$2" | head -1 | cut -d: -f1)"; b="$(grep -nF -- "$4" <<<"$2" | head -1 | cut -d: -f1)"
  { [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; } || bad "$1: '$3' is not before '$4'"
}
sc() {
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" PM_LOG="$tmp/log/$c.pm" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
job() {
  case "$2" in
    github) awk '/^  check:/{f=1;next} f&&/^  [a-z0-9-]+:/{f=0} f' "$1" ;;
    gitlab) awk '/^check:/{f=1;next} f&&/^[a-z]/{f=0} f' "$1" ;;
  esac
}
pipefile() { case "$1" in github) echo ".github/workflows/pipeline.yml" ;; gitlab) echo ".gitlab-ci.yml" ;; esac; }
# root_lines TEXT NEEDLE: the number of lines of TEXT that hold NEEDLE and change no folder
root_lines() { { grep -F -- "$2" <<<"$1" || true; } | { grep -vc 'cd ' || true; }; }

# --- 1. parts in one repo -----------------------------------------------------------------------------------------------------------
cat >"$tmp/part-gen.sh" <<'GEN'
#!/bin/sh
mkdir -p test src
echo 'exit 0' >test/app.test.sh
echo 'x' >src/main.txt
GEN
printf '#!/bin/sh\nmkdir -p test src\necho "exit 0" >test/app.test.sh\necho x >src/main.txt\nprintf "module demo-app\\n\\ngo %s\\n" >go.mod\n' "$GO_VERSION" >"$tmp/go-gen.sh"
cat >"$tmp/web-gen.sh" <<'GEN'
#!/bin/sh
mkdir -p src test
printf '{\n  "name": "demo-app",\n  "version": "0.0.0",\n  "private": true,\n  "type": "module",\n  "scripts": { "test": "vitest run" },\n  "dependencies": { "vue": "^3.5.0" }\n}\n' >package.json
echo 'exit 0' >test/app.test.sh
echo 'x' >src/main.ts
GEN
# stack GEN NEEDS_JSON PM: one part_stacks entry
stack() {
  jq -n --arg g "sh $1" --argjson n "$2" --arg pm "$3" --arg port "$PREVIEW_PORT" '{
    generator: $g, needs: $n, check: "true", test_file: "test/app.test.sh", test_paths: ["test/**"],
    runtime_paths: ["src/**"], package_manager: $pm, preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped" }'
}
OWN='.hosting = "own-machine" | .dev_address = "'"$DEV_URL"'" | .prod_address = "'"$PROD_URL"'" | .tag_format = "semver"'
# mkm CASE HOST: a server (Go), a web (Vue, pnpm) and a site (nothing to install) part in one repo
mkm() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --argjson m "$tpl_moments" --arg host "$2" \
    --argjson s "$(stack "$tmp/go-gen.sh" '["sh","go"]' none)" --argjson w "$(stack "$tmp/web-gen.sh" '["sh"]' pnpm)" \
    --argjson si "$(stack "$tmp/part-gen.sh" '["sh"]' none)" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "pnpm", tracker: "file", writes: "auto", moments: $m, code_host: $host, account: "me",
    visibility: "private", design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: [],
    repo_layout: "one-repo", parts: ["server", "web", "site"], part_stacks: {server: ($s + {profile: "go-server"}), web: $w, site: $si} }' | jq "$OWN" >"$tmp/in/$1.json"
  A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"
}
go() {
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/$1.files.json" 2>/dev/null || echo '{}' >"$tmp/in/$1.files.json"
  sc "$1" --answers "$A" --generator-files "$tmp/in/$1.files.json" --yes; r2=$rc
}
for host in github gitlab; do
  mkm "mono-$host" "$host"; go "mono-$host"
  is "mono/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(job "$P/$(pipefile "$host")" "$host")"
  [ -n "$body" ] || bad "mono/$host: no check job found"
  contains "mono/$host: the web part installs in its folder" "cd $WEB_PART && $PNPM_CMD" "$body"
  contains "mono/$host: the server part downloads its modules in its folder" "cd $SERVER_PART && $GO_CMD" "$body"
  before "mono/$host: the web install comes before the check" "$body" "cd $WEB_PART && $PNPM_CMD" "$CHECK_LINE"
  before "mono/$host: the server download comes before the check" "$body" "cd $SERVER_PART && $GO_CMD" "$CHECK_LINE"
  lacks "mono/$host: the part that needs nothing gets no line" "$SITE_PART" "$body"
  is "mono/$host: no pnpm line at the root" 0 "$(root_lines "$body" "$PNPM_CMD")"
  is "mono/$host: no Go line at the root" 0 "$(root_lines "$body" "$GO_CMD")"

done

# a single-part project stays as it was: the line has no folder
mkdir -p "$tmp/ws/one"
jq -n --arg t "$tmp/ws/one/demo-app" --argjson m "$tpl_moments" --arg f "$FIX" --arg port "$PREVIEW_PORT" '{
  name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
  platform: "web", package_manager: "pnpm", generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
  check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh",
  runtime_paths: ["src/**", "package.json"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
  tracker: "file", writes: "auto", moments: $m, code_host: "github", account: "me", visibility: "private",
  design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }' | jq "$OWN" >"$tmp/in/one.json"
A="$tmp/in/one.json"; P="$tmp/ws/one/demo-app"; go one
is "single part: both calls succeed" "0 0" "$r1 $r2"
body="$(job "$P/$(pipefile github)" github)"
contains "single part: the plain pnpm line" "$PNPM_CMD" "$body"
lacks "single part: no folder change" "cd " "$body"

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
