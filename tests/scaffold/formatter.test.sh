#!/usr/bin/env bash
# The answers fields `formatter` (oxfmt|prettier) and `formatter_reason` of scaffold.sh. New-project web answers only.
#   formatter oxfmt: accepted, no reason allowed. formatter prettier: a one-line `formatter_reason` is required.
#   Any other value, a reason with oxfmt, or a formatter on a platform other than web: exit 2 (a refusal) naming the field.
# A stub generator and a trivial check keep it fast and offline; nothing is written outside a mktemp folder.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_REFUSED=2 PREVIEW_PORT=4173
readonly REASON_TEXT="oxfmt does not format the Vue style block the way the fixture expects"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
FIX="$src/tests/fixtures/scaffold"
sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh does not exist"; exit 1; }

# ans CASE FILTER: an answers file for the web platform with the stub stack, then FILTER applied.
ans() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --argjson m "$moments" --arg port "$PREVIEW_PORT" '{
    name: "demo-app", target: $t, goal: "A small app for the formatter tests.", platform: "web", package_manager: "none",
    generator: ("sh " + $f + "/gen.sh"), needs: ["sh"], check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"],
    test_file: "test/app.test.sh", runtime_paths: ["src/**"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private", design: "no",
    tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }' | jq --arg reason "$REASON_TEXT" "$2" >"$tmp/$1.json"
}
# plan CASE: the script with no action flag (it validates the answers and changes nothing); sets out and rc.
plan() { out="$(cd "$tmp/cwd" && bash "$sc" --answers "$tmp/$1.json" 2>&1)"; rc=$?; }

ans ok-oxfmt '.formatter = "oxfmt"'
plan ok-oxfmt
check "formatter oxfmt is accepted" 0 "$rc"
lacks "formatter oxfmt is accepted" "formatter" "$out"

ans pre-ok '.formatter = "prettier" | .formatter_reason = $reason'
plan pre-ok
check "formatter prettier with a reason is accepted" 0 "$rc"

ans pre-noreason '.formatter = "prettier"'
plan pre-noreason
check "formatter prettier without a reason is refused" "$EXIT_REFUSED" "$rc"
contains "prettier without a reason names the field" "formatter_reason" "$out"

ans pre-emptyreason '.formatter = "prettier" | .formatter_reason = ""'
plan pre-emptyreason
check "formatter prettier with an empty reason is refused" "$EXIT_REFUSED" "$rc"

ans bad-value '.formatter = "biome"'
plan bad-value
check "another formatter is refused" "$EXIT_REFUSED" "$rc"
contains "another formatter names the field" "formatter" "$out"

ans oxfmt-reason '.formatter = "oxfmt" | .formatter_reason = $reason'
plan oxfmt-reason
check "a reason with oxfmt is refused" "$EXIT_REFUSED" "$rc"
contains "a reason with oxfmt names the field" "formatter_reason" "$out"

ans reason-only '.formatter_reason = $reason'
plan reason-only
check "a reason without a formatter is refused" "$EXIT_REFUSED" "$rc"

for platform in desktop mobile server other; do
  ans "plat-$platform" ".platform = \"$platform\" | .formatter = \"oxfmt\""
  plan "plat-$platform"
  check "formatter on platform $platform is refused" "$EXIT_REFUSED" "$rc"
  contains "formatter on platform $platform names the field" "formatter" "$out"
done

# the stored answers keep both fields (full run on the stub stack)
ans store '.formatter = "prettier" | .formatter_reason = $reason'
P="$tmp/ws/store/demo-app"
out="$(cd "$tmp/cwd" && bash "$sc" --answers "$tmp/store.json" --yes --stage generate 2>&1)"; rc=$?
check "generate call with a formatter" 0 "$rc"
jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/files.json" 2>/dev/null || echo '{}' >"$tmp/files.json"
out="$(cd "$tmp/cwd" && bash "$sc" --answers "$tmp/store.json" --generator-files "$tmp/files.json" --yes 2>&1)"; rc=$?
check "create call with a formatter" 0 "$rc"
stored="$P/private/scaffold-answers.json"
[ "$(jq -r '.formatter // empty' "$stored" 2>/dev/null)" = prettier ] || { echo "  stored answers lack formatter prettier"; fails=$((fails+1)); }
[ "$(jq -r '.formatter_reason // empty' "$stored" 2>/dev/null)" = "$REASON_TEXT" ] || { echo "  stored answers lack the formatter_reason"; fails=$((fails+1)); }

# --help documents both fields
helptext="$(bash "$sc" --help 2>&1)"
contains "--help documents formatter" "formatter " "$helptext"
contains "--help documents formatter_reason" "formatter_reason" "$helptext"
contains "--help names oxfmt" "oxfmt" "$helptext"
contains "--help names prettier" "prettier" "$helptext"

[ "$fails" -eq 0 ] || exit 1
exit 0
