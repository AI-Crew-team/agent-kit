#!/usr/bin/env bash
# The database rule, the API style rule and the sign-in answers of the scaffold skill.
#   pick.sh db / api give the result and a reason line; scaffold.sh stores database, api_style, signin and their reasons;
#   references/data-rules.md holds the rule's text; the signals in the script and the doc are the same list.
# A stub generator and a trivial check keep the scaffold.sh part fast and offline; nothing is written outside a mktemp folder.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly SHIFT_HEAD=2 REASON_LINE=2 CLIENTS_TWO=2 CLIENTS_THREE=3
readonly EXIT_OK=0 EXIT_REFUSED=2 PREVIEW_PORT=4173 SKILL_MAX_LINES=100
readonly DOC_SIGNALS="variable-fields high-volume-events nested-document"
readonly KEEP_SIGNALS="money bookings stock atomic-multi-record cross-kind-reports"
readonly DB_REASON="Chat messages are nested documents at high volume."
readonly API_REASON="One web client, so plain REST is enough."
readonly GOOGLE_OFF_LINE="google sign-in is off: no client id"
readonly LINT_PREVIEW_BYTES=400
REAL_HOME="$HOME"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
FIX="$src/tests/fixtures/scaffold"
skilldir="$src/kit/skills/scaffold"
sc="$skilldir/scripts/scaffold.sh"
pick="$skilldir/scripts/pick.sh"
doc="$skilldir/references/data-rules.md"
tpl="$src/kit/templates/project"
moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh does not exist"; exit 1; }

# run_pick ARGS...: sets pout (stdout), perr (stderr), rc. A missing script gives 127 and the checks fail.
run_pick() {
  pout="$(bash "$pick" "$@" 2>"$tmp/perr")"; rc=$?; perr="$(cat "$tmp/perr")"
}
# want_pick LABEL RESULT NAME... -- ARGS...: exit 0, line 1 is RESULT, line 2 starts with "reason:" and names every NAME.
want_pick() {
  local label="$1" result="$2" n; shift "$SHIFT_HEAD"
  local names=()
  while [ "$1" != "--" ]; do names+=("$1"); shift; done; shift
  run_pick "$@"
  check "$label exits 0" "$EXIT_OK" "$rc"
  [ "$(sed -n 1p <<<"$pout")" = "$result" ] || { echo "  $label: line 1 is not '$result' (got '$(sed -n 1p <<<"$pout")')"; fails=$((fails+1)); }
  [[ "$(sed -n "${REASON_LINE}p" <<<"$pout")" == "reason: "* ]] || { echo "  $label: line 2 is not a reason line"; fails=$((fails+1)); }
  for n in "${names[@]}"; do contains "$label reason names $n" "$n" "$(sed -n "${REASON_LINE}p" <<<"$pout")"; done
}
# refused LABEL ARGS...: exit 2, nothing on stdout, a message on stderr.
refused() {
  local label="$1"; shift
  run_pick "$@"
  check "$label exits 2" "$EXIT_REFUSED" "$rc"
  [ -z "$pout" ] || { echo "  $label: stdout is not empty"; fails=$((fails+1)); }
  [ -n "$perr" ] || { echo "  $label: stderr is empty"; fails=$((fails+1)); }
}

# --- pick.sh db
want_pick "messenger" mongodb messages -- db "messages:nested-document,high-volume-events"
want_pick "shop" postgres orders customers -- db "orders:money,atomic-multi-record" "customers:"
want_pick "mix" both orders logs -- db "orders:money" "logs:high-volume-events"
want_pick "mix, other order" both orders logs -- db "logs:high-volume-events" "orders:money"
want_pick "document plus keep signal is relational" postgres invoices -- db "invoices:nested-document,money"
want_pick "no signals" postgres notes -- db "notes:"
want_pick "only document parts" mongodb feed events -- db "feed:variable-fields" "events:high-volume-events"
for s in $DOC_SIGNALS; do want_pick "document signal $s" mongodb part -- db "part:$s"; done
for s in $KEEP_SIGNALS; do want_pick "keep signal $s" postgres part -- db "part:$s"; done
for s in $KEEP_SIGNALS; do want_pick "keep signal $s beats a document signal" postgres part -- db "part:nested-document,$s"; done
refused "unknown signal" db "part:sparkles"
refused "part without a colon" db "orders"
refused "part without a name" db ":money"
refused "no part" db

# --- pick.sh api
want_pick "api 0" rest 0 -- api 0
want_pick "api 1" rest 1 -- api 1
want_pick "api two" graphql "$CLIENTS_TWO" -- api "$CLIENTS_TWO"
want_pick "api three" graphql "$CLIENTS_THREE" -- api "$CLIENTS_THREE"
refused "api word" api many
refused "api negative" api -1
refused "api empty" api ""
refused "api missing" api

# --- pick.sh usage
run_pick; check "no subcommand exits 2" "$EXIT_REFUSED" "$rc"; [ -n "$perr" ] || { echo "  no subcommand: stderr is empty"; fails=$((fails+1)); }
run_pick bogus; check "unknown subcommand exits 2" "$EXIT_REFUSED" "$rc"
run_pick --help; check "--help exits 0" "$EXIT_OK" "$rc"
usage="$pout$perr"
contains "pick --help names db" "db" "$usage"
contains "pick --help names api" "api" "$usage"

# --- scaffold.sh answers
# ans CASE FILTER: an answers file for the web platform with the stub stack, then FILTER applied.
ans() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --argjson m "$moments" --arg port "$PREVIEW_PORT" '{
    name: "demo-app", target: $t, goal: "A small app for the data rule tests.", platform: "web", package_manager: "none",
    generator: ("sh " + $f + "/gen.sh"), needs: ["sh"], check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"],
    test_file: "test/app.test.sh", runtime_paths: ["src/**"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private", design: "no",
    tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }' \
    | jq --arg dr "$DB_REASON" --arg ar "$API_REASON" "$2" >"$tmp/$1.json"
}
plan() { out="$(cd "$tmp/cwd" && bash "$sc" --answers "$tmp/$1.json" 2>&1)"; rc=$?; }
# ok CASE FILTER: accepted. bad CASE FILTER FIELD: refused with exit 2, the field named, nothing created.
ok() { ans "$1" "$2"; plan "$1"; check "$1 is accepted" "$EXIT_OK" "$rc"; }
bad() {
  ans "$1" "$2"; plan "$1"
  check "$1 is refused" "$EXIT_REFUSED" "$rc"
  contains "$1 names the field" "$3" "$out"
  [ ! -e "$tmp/ws/$1/demo-app" ] || { echo "  $1: the target was created"; fails=$((fails+1)); }
}
ok db-postgres '.database = "postgres" | .database_reason = $dr'
ok db-mongodb '.database = "mongodb" | .database_reason = $dr'
ok db-both '.database = "both" | .database_reason = $dr'
bad db-other '.database = "sqlite" | .database_reason = $dr' database
bad db-noreason '.database = "postgres"' database_reason
bad db-emptyreason '.database = "postgres" | .database_reason = ""' database_reason
bad db-reason-only '.database_reason = $dr' database_reason
ok api-rest '.api_style = "rest" | .api_reason = $ar'
ok api-graphql '.api_style = "graphql" | .api_reason = $ar'
bad api-other '.api_style = "soap" | .api_reason = $ar' api_style
bad api-noreason '.api_style = "rest"' api_reason
bad api-reason-only '.api_reason = $ar' api_reason
ok si-none '.signin = "none"'
ok si-all '.signin = "email,passkey,google" | .google_client = "set"'
ok si-email '.signin = "email"'
bad si-unknown '.signin = "email,magic"' signin
bad si-dup '.signin = "email,email"' signin
bad si-empty-item '.signin = "email,,passkey"' signin
bad si-none-combined '.signin = "none,email"' signin
bad si-empty '.signin = ""' signin
ok gc-set '.signin = "google" | .google_client = "set"'
ok gc-missing '.signin = "google" | .google_client = "missing"'
bad gc-bad-value '.signin = "google" | .google_client = "maybe"' google_client
bad gc-no-google '.signin = "email" | .google_client = "set"' google_client
bad gc-no-signin '.google_client = "set"' google_client

# the stored answers and the hand-over, full run on the stub stack
store_run() {   # store_run CASE: generate, then create; sets out and P
  P="$tmp/ws/$1/demo-app"
  out="$(cd "$tmp/cwd" && bash "$sc" --answers "$tmp/$1.json" --yes --stage generate 2>&1)"; rc=$?
  check "$1 generate call" "$EXIT_OK" "$rc"
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/files.json" 2>/dev/null || echo '{}' >"$tmp/files.json"
  out="$(cd "$tmp/cwd" && bash "$sc" --answers "$tmp/$1.json" --generator-files "$tmp/files.json" --yes 2>&1)"; rc=$?
  check "$1 create call" "$EXIT_OK" "$rc"
}
stored_is() {   # stored_is CASE FIELD VALUE
  [ "$(jq -r --arg k "$2" '.[$k] // empty' "$tmp/ws/$1/demo-app/private/scaffold-answers.json" 2>/dev/null)" = "$3" ] || { echo "  stored answers lack $2 = $3"; fails=$((fails+1)); }
}
ans store '.database = "mongodb" | .database_reason = $dr | .api_style = "graphql" | .api_reason = $ar | .signin = "email,google" | .google_client = "missing"'
store_run store
stored_is store database mongodb
stored_is store database_reason "$DB_REASON"
stored_is store api_style graphql
stored_is store api_reason "$API_REASON"
stored_is store signin "email,google"
stored_is store google_client missing
contains "google missing is named in the hand-over" "$GOOGLE_OFF_LINE" "$out"
ans store-set '.signin = "google" | .google_client = "set"'
store_run store-set
lacks "google set has no off line" "$GOOGLE_OFF_LINE" "$out"

# --help documents every new field
helptext="$(bash "$sc" --help 2>&1)"
for f in database database_reason api_style api_reason signin google_client; do contains "--help documents $f" "$f" "$helptext"; done

# --- the doc and the skill
[ -f "$doc" ] || { echo "  references/data-rules.md does not exist"; fails=$((fails+1)); }
docText="$(cat "$doc" 2>/dev/null || true)"
for h in "## Database" "## API style" "## Sign-in"; do contains "doc has heading $h" "$h" "$docText"; done
section() { awk -v h="$1" '/^## /{on=($0==h)} on' <<<"$docText"; }
dbSec="$(section "## Database")"; apiSec="$(section "## API style")"; siSec="$(section "## Sign-in")"
for w in $DOC_SIGNALS $KEEP_SIGNALS Redis "object storage" pgvector non-technical; do contains "Database section has $w" "$w" "$dbSec"; done
grep -qi "digest" <<<"$dbSec" || { echo "  Database section does not say the rule does not wait for a digest"; fails=$((fails+1)); }
for w in OpenAPI gqlgen; do contains "API section has $w" "$w" "$apiSec"; done
for w in argon2id passkeys Google; do contains "Sign-in section has $w" "$w" "$siSec"; done
grep -qi "per project" <<<"$siSec" || { echo "  Sign-in section does not say the client id and secret are per project"; fails=$((fails+1)); }
grep -qi "tracker" <<<"$siSec" || { echo "  Sign-in section does not say Google stays off with a tracker item"; fails=$((fails+1)); }
skill="$skilldir/SKILL.md"
contains "SKILL.md links data-rules.md" "references/data-rules.md" "$(cat "$skill")"
contains "SKILL.md names pick.sh" "scripts/pick.sh" "$(cat "$skill")"
[ "$(wc -l <"$skill")" -le "$SKILL_MAX_LINES" ] || { echo "  SKILL.md is over $SKILL_MAX_LINES lines"; fails=$((fails+1)); }

# --- F: the signal list is the same in the script and the doc
pickText="$(cat "$pick" 2>/dev/null || true)"
for s in $DOC_SIGNALS $KEEP_SIGNALS; do
  contains "pick.sh has signal $s" "$s" "$pickText"
  contains "data-rules.md lists signal $s" "$s" "$docText"
done
# every kebab-case word of the doc's Database signal lists is a known signal (a stray name in the doc fails here)
docWords="$(grep -oE '`[a-z]+(-[a-z]+)+`' <<<"$dbSec" | tr -d '`' | sort -u)"
for w in $docWords; do
  case " $DOC_SIGNALS $KEEP_SIGNALS " in *" $w "*) ;; *) echo "  data-rules.md names an unlisted signal: $w"; fails=$((fails+1)) ;; esac
done

# pick.sh is clean under the repo's shell lint (no tilde in quotes, no unused constants)
( cd "$src" && env HOME="$REAL_HOME" bash bin/lint-shell kit/skills/scaffold/scripts/pick.sh >"$tmp/lint.out" 2>&1 ); rc=$?
[ "$rc" -eq "$EXIT_OK" ] || { echo "  bin/lint-shell kit/skills/scaffold/scripts/pick.sh: exit $rc: $(head -c "$LINT_PREVIEW_BYTES" "$tmp/lint.out")"; fails=$((fails+1)); }

[ "$fails" -eq 0 ] || exit 1
exit 0
