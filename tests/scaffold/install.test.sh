#!/usr/bin/env bash
# The pipeline's install lines for projects with parts. Every case is red until the fix lands.
#
# Interface these tests fix (the builder implements exactly this):
#   1. Several parts in one repo (repo_layout one-repo): the check job installs once per part, in that part's folder, before
#      `scripts/pipeline.sh check`: `cd <part> && pnpm install --frozen-lockfile` for a part whose package_manager is pnpm
#      (`npm ci` for npm), `cd <part> && go mod download` for a part whose needs list go. A part that needs neither gets no line.
#      GitHub and GitLab alike. A single-part project keeps its unfolded lines (no `cd`).
# reads: kit/skills/scaffold kit/templates/project kit/bin/doctor tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-install.sh
source "$(dirname "$0")/../setup/scaffold-install.sh"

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

[ "$fails" = 0 ] && echo "install: all tests pass"
exit "$fails"
