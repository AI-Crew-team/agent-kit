#!/usr/bin/env bash
# /scaffold, new mode, several parts in one repo: one copy of the checks at the top, a profile for each part in `parts`, and
# a check command that runs the layout rule, the structure check and the code checks before the parts.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/scaffold.sh
source "$(dirname "$0")/lib/scaffold.sh"
readonly LAYOUT_CALL='bash scripts/check-layout.sh'
readonly PARTS_TAIL='bash scripts/check-parts.sh && bash scripts/check-tests.sh'

server="$(generator go <<'GEN'
mkdir -p internal/tasks/domain
printf 'module demo-app\n\ngo 1.25\n' >go.mod
printf 'package domain\n' >internal/tasks/domain/task.go
GEN
)"
web="$(generator web <<'GEN'
mkdir -p src
printf '{"name":"demo-web","private":true,"dependencies":{"vue":"^3.5.0"}}\n' >package.json
printf '<template>\n  <h1></h1>\n</template>\n' >src/App.vue
GEN
)"
site="$(generator empty <<'GEN'
echo '# nothing built yet' >NOTES.md
GEN
)"
part() { jq -n --arg g "$1" '{generator: $g, needs: ["sh"], check: "true", test_file: "test/app.test.sh", test_paths: ["test/**"],
  runtime_paths: ["src/**"]}'; }
# parts CASE [FILTER]: server, web and a site with no source
parts() {
  answers "$1" "" "del(.generator, .needs, .check, .test_file, .test_paths, .runtime_paths, .preview, .preview_stop)"
  jq --argjson server "$(part "$server")" --argjson web "$(part "$web")" --argjson site "$(part "$site")" \
    '.parts = ["server", "web", "site"] | .part_stacks = {server: ($server + {profile: "go-server"}), web: $web, site: $site}' \
    "$A" | jq "${2:-.}" >"$A.new" && mv "$A.new" "$A"
}

parts mono
built parts
same_folder parts structure "$P/scripts/structure"
same_folder parts lint "$P/scripts/lint"
is "parts: the given profile" go-server "$(key .parts.server.profile)"
is "parts: the derived profile" vue "$(key .parts.web.profile)"
is "parts: a part with no source gets no profile" false "$(key '.parts.site | has("profile")')"
is "parts: no layout.profile beside parts" false "$(key '(.layout // {}) | has("profile")')"
chk="$(check_line)"
starts "parts: the check starts with the layout rule, then the structure check" "$chk" "$LAYOUT_CALL && $STRUCTURE_CALL"
matches "parts: the literals check" "$LITERALS_CALL" "$chk"
matches "parts: the template check" "$VUE_CALL" "$chk"
[[ "$chk" == *"$PARTS_TAIL"* ]] || fail "parts: the check no longer ends with the parts and the tests: $chk"
ordered "parts: the code checks before the parts" "$chk" 'code-checks.mjs literals' 'scripts/check-parts.sh'
for file in "$STRUCTURE_BASELINE" "$LITERALS_BASELINE" "$VUE_BASELINE"; do yes_ "parts: $file is in the first commit" in_head "$P" "$file"; done
check_passes parts
all_checks_pass parts "$P"

# a part whose build files fit several profiles is asked for, by name
parts ambiguous 'del(.part_stacks.server.profile)'
scaffold
exits "parts without the server's profile" "$EXIT_REFUSED"
for word in profile server go-server go-command; do matches "parts without the server's profile: names $word" "$word" "$out"; done
no_ "parts without the server's profile: no agent-kit.json" test -e "$P/agent-kit.json"

parts unknown '.part_stacks.web.profile = "angular"'
sc --answers "$A" --yes --stage generate
exits "parts: an unknown profile" "$EXIT_REFUSED"
for word in angular vue go-server; do matches "parts: an unknown profile: names $word" "$word" "$out"; done
no_ "parts: an unknown profile: nothing is created" test -e "$P"
exit "$fails"
