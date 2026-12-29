#!/usr/bin/env bash
# End to end: the real client against the real service modules (services/bug-report) behind a local HTTP server.
# Mail and Discord are fakes that write files.
# Covers kit/bin/report/bug-report and report/e2e-server.mjs.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/helpers.sh"   # tests/report/helpers.sh
readonly EXIT_UNCONFIRMED=4
readonly SERVER_LOG_BYTES=600
readonly SECOND=2
readonly THIRD=3
service="$src/services/bug-report"
mkdir -p "$tmp/log"
node "$src/tests/report/e2e-server.mjs" "$tmp/port" "$tmp/log" "$service" >"$tmp/server.out" 2>&1 &
stub_pid=$!
tries=0
while [ ! -s "$tmp/port" ] && kill -0 "$stub_pid" 2>/dev/null && [ "$tries" -lt "$PORT_WAIT_TRIES" ]; do sleep "$PORT_WAIT_STEP"; tries=$((tries+1)); done
[ -s "$tmp/port" ] || { bad "the service did not start: $(cat "$tmp/server.out")"; exit 1; }
use_endpoint "http://127.0.0.1:$(cat "$tmp/port")/v1/reports"
made() { find "$tmp/log" -name "$1-*" | wc -l | tr -d ' '; }
want() { [ "$(made "$1")" = "$2" ] || bad "$3: $(made "$1") $1 files, want $2; server: $(head -c "$SERVER_LOG_BYTES" "$tmp/server.out")"; }   # want KIND N LABEL

printf 'ATTACHMENT-MARK line\n' >"$tmp/a.log"
printf 'PNG\0\1\2binary' >"$tmp/b.png"
new_draft "End to end report" "STEPS-MARK open a thread"
run attach "$ID" "$tmp/a.log"; run attach "$ID" "$tmp/b.png"; run ack "$ID" b.png
preview_of "$ID"
cp "$draft/payload.json" "$tmp/approved.json"
run send "$ID" --confirm "$DIGEST"; check "send" 0 "$rc"; contains "accepted" "accepted: $ID" "$out"
want mail 1 "one report"; want discord 1 "one report"
mail="$(node "$service/test/helpers/mime.mjs" "$tmp/log/mail-1.eml" 2>&1)"
jq -e --slurpfile p "$tmp/approved.json" '
  .headers.subject == $p[0].subject and (.headers.to | contains("reports@example.test"))
  and ([.leaves[] | select(.filename != null) | [.filename, .sha256]] == [$p[0].attachments[] | [.name, .sha256]])
  and ([.leaves[] | select(.filename == null) | .text | gsub("\r"; "") | sub("\n+$"; "")] | index($p[0].body | sub("\n+$"; "")) != null)' <<<"$mail" >/dev/null ||
  bad "the mail is not the previewed report: $mail"
posted="$(cat "$tmp/log/discord-1.json" 2>/dev/null)"
contains "Discord has the ID" "$ID" "$posted"; contains "Discord has the title" "End to end report" "$posted"
for w in STEPS-MARK ATTACHMENT-MARK a.log b.png; do lacks "Discord lacks $w" "$w" "$posted"; done
run send "$ID" --confirm "$DIGEST"; check "send again" 0 "$rc"; want mail 1 "sent again"

# mail down: not confirmed; the retry with the same ID delivers once
new_draft "Mail is down"; preview_of "$ID"
: >"$tmp/log/fail-mail"
run send "$ID" --confirm "$DIGEST"; check "mail down" "$EXIT_UNCONFIRMED" "$rc"; want mail 1 "mail down"; want discord 1 "mail down"
rm "${tmp:?}/log/fail-mail"
run send "$ID" --confirm "$DIGEST"; check "retry" 0 "$rc"; want mail "$SECOND" "retry"; want discord "$SECOND" "retry"

# Discord down: the person is told accepted and has nothing to resend
new_draft "Discord is down"; preview_of "$ID"
: >"$tmp/log/fail-discord"
run send "$ID" --confirm "$DIGEST"; check "Discord down" 0 "$rc"; contains "accepted despite Discord" "accepted: $ID" "$out"
want mail "$THIRD" "Discord down"; lacks "no word of Discord trouble" "Discord" "$out"

exit "$((fails > 0))"
