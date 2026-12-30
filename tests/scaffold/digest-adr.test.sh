#!/usr/bin/env bash
# scaffold.sh records the database and API style choices as short ADRs in the new project, from the answers file's
# database_reason / api_reason. No ADR when the field is absent. A stub generator keeps it offline; mktemp only.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_OK=0 PREVIEW_PORT=4173
readonly DB_REASON="Chat messages are nested documents at high volume."
readonly API_REASON="One web client, so plain REST is enough."
readonly DB_ADR="docs/adr/0002-database.md" API_ADR="docs/adr/0003-api-style.md"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
FIX="$src/tests/fixtures/scaffold"
sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
moments="$(jq -c '.tracker.moments' "$src/kit/templates/project/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh does not exist"; exit 1; }

ans() {   # ans CASE FILTER
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --argjson m "$moments" --arg port "$PREVIEW_PORT" '{
    name: "demo-app", target: $t, goal: "A small app for the ADR tests.", platform: "web", package_manager: "none",
    generator: ("sh " + $f + "/gen.sh"), needs: ["sh"], check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"],
    test_file: "test/app.test.sh", runtime_paths: ["src/**"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private", design: "no",
    tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }' \
    | jq --arg dr "$DB_REASON" --arg ar "$API_REASON" "$2" >"$tmp/$1.json"
}
run_case() {   # run_case CASE: generate, then create (as the data-rules suite does)
  P="$tmp/ws/$1/demo-app"
  (cd "$tmp/cwd" && bash "$sc" --answers "$tmp/$1.json" --yes --stage generate >/dev/null 2>&1); rc=$?
  check "$1 generate call" "$EXIT_OK" "$rc"
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/files.json" 2>/dev/null || echo '{}' >"$tmp/files.json"
  (cd "$tmp/cwd" && bash "$sc" --answers "$tmp/$1.json" --generator-files "$tmp/files.json" --yes >/dev/null 2>&1); rc=$?
  check "$1 create call" "$EXIT_OK" "$rc"
}

ans both '.database = "mongodb" | .database_reason = $dr | .api_style = "graphql" | .api_reason = $ar'
run_case both
P="$tmp/ws/both/demo-app"
for f in "$DB_ADR" "$API_ADR"; do
  [ -f "$P/$f" ] || { echo "  both: $f was not written"; fails=$((fails+1)); }
done
db="$(cat "$P/$DB_ADR" 2>/dev/null)"; api="$(cat "$P/$API_ADR" 2>/dev/null)"
for part in "$db" "$api"; do
  [ -n "$part" ] || continue
  grep -Eq '^# ' <<<"$part" || { echo "  an ADR has no title line"; fails=$((fails+1)); }
  for h in Status Context Decision Consequences; do grep -Eq "^## $h" <<<"$part" || { echo "  an ADR lacks '## $h'"; fails=$((fails+1)); }; done
  grep -Eq '^Accepted\.?$' <<<"$part" || { echo "  an ADR status is not Accepted"; fails=$((fails+1)); }
done
contains "database ADR names the choice" "mongodb" "$db"
contains "database ADR carries the reason" "$DB_REASON" "$db"
contains "API ADR names the choice" "graphql" "$api"
contains "API ADR carries the reason" "$API_REASON" "$api"
lacks "database ADR does not hold the API reason" "$API_REASON" "$db"
[ "$(awk '/^## Consequences/ {on=1; next} on && NF' <<<"$db" | wc -l | tr -d ' ')" = 1 ] || { echo "  database ADR: Consequences is not one line"; fails=$((fails+1)); }

# only one field: only that ADR
ans dbonly '.database = "postgres" | .database_reason = $dr'
run_case dbonly
[ -f "$tmp/ws/dbonly/demo-app/$DB_ADR" ] || { echo "  dbonly: $DB_ADR was not written"; fails=$((fails+1)); }
[ ! -e "$tmp/ws/dbonly/demo-app/$API_ADR" ] || { echo "  dbonly: $API_ADR was written without api_reason"; fails=$((fails+1)); }

# no field: no ADR
ans none '.'
run_case none
for f in "$DB_ADR" "$API_ADR"; do
  [ ! -e "$tmp/ws/none/demo-app/$f" ] || { echo "  none: $f was written without its answer"; fails=$((fails+1)); }
done

[ "$fails" = 0 ] && echo "digest-adr: all tests pass"
exit "$fails"
