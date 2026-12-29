#!/usr/bin/env bash
# /report-bug client, from draft to answer: what is written, what is shown, and that nothing leaves without the digest of
# the preview the person saw. The server is a stub on 127.0.0.1; its request log proves what was and was not sent.
# Covers kit/bin/report/bug-report, with report/stub-server.mjs as the server.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/helpers.sh"   # tests/report/helpers.sh
readonly EXIT_USAGE=2
readonly EXIT_UNCONFIRMED=4
readonly EXIT_NO_ENDPOINT=5
readonly DRAFT_DIR_MODE=700
readonly DRAFT_FILE_MODE=600
readonly ZERO_DIGEST=0000000000000000000000000000000000000000000000000000000000000000
readonly ADDRESS=reports@ai-crew.dev
readonly ID_DATE_CHARS=8
readonly ID_RANDOM_CHARS=10
readonly DIGEST_CHARS=64
readonly SENT_AFTER_RETRY=2
readonly CURL_CANNOT_CONNECT=7
readonly HTTP_SERVER=500
readonly HTTP_CONFLICT=409
readonly HTTP_TOO_LARGE=413
readonly HTTP_LIMITED=429
readonly HTTP_OK=200
readonly HTTP_ACCEPTED=202
readonly HTTP_REDIRECT=307
start_stub
use_endpoint "$stub_url"

# --- config shipped with the kit
cfg="$src/kit/report.json"
[ "$(jq -r .address "$cfg" 2>/dev/null)" = "$ADDRESS" ] || bad "kit/report.json address"
[ "$(jq -r .endpoint "$cfg" 2>/dev/null)" = "" ] || bad "kit/report.json ships an endpoint; the service is not deployed"

# --- new, list, permissions
new_draft "Guard blocks a clean command"
grep -qE "^AK-[0-9]{$ID_DATE_CHARS}-[A-Z2-7]{$ID_RANDOM_CHARS}\$" <<<"$ID" || bad "ID '$ID' does not match AK-YYYYMMDD-XXXXXXXXXX"
[ "$(mode_of "$draft")" = "$DRAFT_DIR_MODE" ] || bad "draft folder mode $(mode_of "$draft")"
while IFS= read -r f; do [ "$(mode_of "$f")" = "$DRAFT_FILE_MODE" ] || bad "mode of ${f##*/} is $(mode_of "$f")"; done < <(find "$draft" -type f)
run list; check "list" 0 "$rc"; contains "list id" "$ID" "$out"; contains "list title" "Guard blocks a clean command" "$out"
first="$ID"; new_draft; [ "$ID" != "$first" ] || bad "two drafts got one ID"

runin '{"title":"Only a title"}' new
check "new with a title only" 0 "$rc"
for m in steps expected actual; do contains "missing $m listed" "missing: $m" "$out"; done
runin '{"steps":"x"}' new; [ "$rc" -ne 0 ] || bad "new without a title passed"
runin '{"title":"t","impact":"catastrophic"}' new; [ "$rc" -ne 0 ] || bad "new with an unknown impact passed"

export AGENT_KIT_REPORTS_DIR="$tmp/elsewhere"
new_draft; [ -d "$tmp/elsewhere/$ID" ] || bad "AGENT_KIT_REPORTS_DIR is not used"
unset AGENT_KIT_REPORTS_DIR

# --- edit
new_draft "Before the edit"
runin '{"title":"After the edit","steps":"new steps here"}' edit "$ID"; check "edit" 0 "$rc"
preview_of "$ID"; contains "edited title in preview" "After the edit" "$out"; lacks "old title gone" "Before the edit" "$out"
runin '{"to":"someone@example.com"}' edit "$ID"; [ "$rc" -ne 0 ] || bad "edit accepted an unknown key"

# --- text fields are redacted on the way in
key="sk-""ant-api03-$(printf 'A%.0s' {1..40})"
new_draft "Crash with $key" "mail me at person@example.org from /home/someone/code"
preview_of "$ID"
lacks "key in preview" "$key" "$out"; lacks "email in preview" "person@example.org" "$out"; lacks "home in preview" "/home/someone" "$out"
! grep -rqF -- "$key" "$draft" || bad "the key is stored in the draft"

# --- an ID is never a path
mkdir -p "$reports/../keep"; : >"$reports/../keep/sentinel"
for evil in ../keep .. . "" "$ID/../../keep"; do
  run cancel "$evil"; [ "$rc" -ne 0 ] || bad "cancel '$evil' passed"
done
[ -f "$reports/../keep/sentinel" ] && [ -d "$draft" ] || bad "cancel removed something outside its draft"
run frobnicate; check "unknown command" "$EXIT_USAGE" "$rc"
run preview AK-20000101-AAAAAAAAAA; [ "$rc" -ne 0 ] || bad "preview of a missing draft passed"
want_requests "nothing sent so far" 0

# --- preview: what the person sees
new_draft "Skill does not load"
preview_of "$ID"; shown="$out"
contains "To" "$ADDRESS" "$shown"
contains "Subject" "[agent-kit] Skill does not load ($ID)" "$shown"
contains "Discord heading" "Discord sees:" "$shown"
grep -qE "^[0-9a-f]{$DIGEST_CHARS}\$" <<<"$DIGEST" || bad "digest is not SHA-256: $DIGEST"
[ "$(tail -1 <<<"$shown")" = "confirm: $DIGEST" ] || bad "the confirm line is not last"
payload="$draft/payload.json"
contains "route shown" "$stub_url" "$shown"
# The yes covers the recipient and the route too, not only the text.
for change in '{"address":"other@example.invalid"}' '{"endpoint":"https://other.example.invalid/v1/reports"}' '{"endpoint":""}'; do
  jq -n --arg e "$stub_url" --argjson c "$change" '{endpoint:$e} + $c' >"$tmp/override.json"
  run send "$ID" --confirm "$DIGEST"; check "send after $change" 1 "$rc"; contains "words after $change" "changed since the preview" "$out"
  [ ! -e "$draft/$ID.eml" ] || bad "an .eml was written after $change"
done
use_endpoint "$stub_url"
[ "$(mode_of "$payload")" = "$DRAFT_FILE_MODE" ] || bad "payload.json mode"
jq -e --arg id "$ID" '.schema == 1 and .id == $id and (keys == ["attachments","body","id","schema","subject","summary"])
  and (.summary | keys == ["impact","platform","provider","title","version"]) and .attachments == []
  and .summary.version == "development" and .summary.provider == "claude" and .summary.impact == "major"' "$payload" >/dev/null ||
  bad "payload.json does not have the contract's shape: $(cat "$payload")"
discord="${shown#*Discord sees:}"
contains "Discord title" "Skill does not load" "$discord"; contains "Discord ID" "$ID" "$discord"
lacks "Discord has no steps" "run a commit in any repo" "$discord"

# --- send: refused without the digest of this preview
run send "$ID"; [ "$rc" -eq 1 ] || [ "$rc" -eq "$EXIT_USAGE" ] || bad "send without --confirm: exit $rc"
run send "$ID" --confirm "$ZERO_DIGEST"; check "send with a wrong digest" 1 "$rc"; contains "wrong digest words" "changed since the preview" "$out"
old="$DIGEST"
runin '{"actual":"it now hangs"}' edit "$ID"
run send "$ID" --confirm "$old"; check "send after an edit, old digest" 1 "$rc"; contains "old digest words" "changed since the preview" "$out"
preview_of "$ID"; old="$DIGEST"
printf 'late file\n' >"$tmp/late.txt"; run attach "$ID" "$tmp/late.txt"
run send "$ID" --confirm "$old"; check "send after an attach, old digest" 1 "$rc"
new_draft "Never previewed"
run send "$ID" --confirm "$ZERO_DIGEST"; check "send without a preview" 1 "$rc"
want_requests "refused sends" 0

# --- cancel sends nothing
new_draft; preview_of "$ID"
run cancel "$ID"; check "cancel" 0 "$rc"
[ ! -e "$draft" ] || bad "cancel left the draft"
run send "$ID" --confirm "$DIGEST"; check "send after cancel" 1 "$rc"
want_requests "cancel" 0

# --- accepted: the preview is what the server got
new_draft "Preview equals the request"
printf 'log line one\nlog line two\n' >"$tmp/run.log"; run attach "$ID" "$tmp/run.log"; check "attach a log" 0 "$rc"
preview_of "$ID"; shown="$out"
cp "$draft/payload.json" "$tmp/approved.json"
prepared="$(find "$draft/attachments" -type f -name run.log | head -1)"
contains "prepared path shown" "$prepared" "$shown"
prepared_sha="$(sha "$prepared")"
run send "$ID" --confirm "$DIGEST"; check "send" 0 "$rc"; contains "accepted line" "accepted: $ID" "$out"
want_requests "one POST" 1
body="$tmp/log/req-1.body"
cmp -s "$body" "$tmp/approved.json" || bad "the sent bytes are not payload.json"
jq -e --arg id "$ID" --arg d "$(sha "$body")" '.method == "POST" and .headers["content-type"] == "application/json"
  and .headers["idempotency-key"] == $id and .headers["x-payload-digest"] == $d' "$tmp/log/req-1.json" >/dev/null || bad "request headers: $(cat "$tmp/log/req-1.json")"
contains "subject shown is subject sent" "$(jq -r .subject "$body")" "$shown"
[[ "$shown" == *"$(jq -r .body "$body")"* ]] || bad "the preview does not show the body that was sent"
while IFS= read -r v; do contains "Discord value shown" "$v" "${shown#*Discord sees:}"; done < <(jq -r '.summary[]' "$body")
contains "attachment name shown" "run.log" "$shown"
contains "attachment sha shown" "$prepared_sha" "$shown"
[ "$(jq -r '.attachments[0].sha256' "$body")" = "$prepared_sha" ] || bad "sent sha256 is not the prepared file's"
[ "$(jq -r '.attachments[0].content_base64' "$body" | base64 -d | sha "/dev/stdin")" = "$prepared_sha" ] || bad "sent content is not the prepared file"
[ ! -e "$draft/attachments" ] && [ ! -e "$draft/payload.json" ] || bad "accepted draft keeps attachments or payload"
contains "status accepted" "accepted" "$(status_text)"
run send "$ID" --confirm "$DIGEST"; check "send again" 0 "$rc"; contains "already accepted" "already accepted" "$out"
want_requests "an accepted draft is not sent again" 1
run list; contains "list says accepted" "accepted" "$(grep -F "$ID" <<<"$out")"

# --- offline, then retry with the same ID
new_draft "Offline then online"; preview_of "$ID"
printf '#!/usr/bin/env bash\ncat >/dev/null\nexit %s\n' "$CURL_CANNOT_CONNECT" >"$tmp/offline"; chmod +x "$tmp/offline"
export AGENT_KIT_CURL="$tmp/offline"   # the same endpoint, not reachable: another one would need a new yes
run send "$ID" --confirm "$DIGEST"; check "offline" "$EXIT_UNCONFIRMED" "$rc"
contains "offline words" "not confirmed" "$out"; contains "retry names the ID" "$ID" "$out"; contains "retry is a send" "send" "$out"
[ -f "$draft/report.json" ] || bad "offline: the draft is gone"
! grep -qE '"(sent|accepted)"' "$draft/status.json" 2>/dev/null || bad "offline: status claims delivery: $(status_text)"
unset AGENT_KIT_CURL
run send "$ID" --confirm "$DIGEST"; check "retry" 0 "$rc"; want_requests "retry sends once" "$SENT_AFTER_RETRY"
[ "$(jq -r '.headers["idempotency-key"]' "$tmp/log/req-$SENT_AFTER_RETRY.json")" = "$ID" ] || bad "the retry used another ID"

# --- answers that are not an acceptance
n="$SENT_AFTER_RETRY"
# refuse_case LABEL STATUS [BODY] [LOCATION]: one POST, exit 4, draft kept; sets words to the output without ID and digest
refuse_case() {
  local label="$1"; shift
  new_draft "Server answers"; printf 'kept\n' >"$tmp/kept.txt"; run attach "$ID" "$tmp/kept.txt"; preview_of "$ID"
  plan "$@"
  run send "$ID" --confirm "$DIGEST"; check "$label" "$EXIT_UNCONFIRMED" "$rc"
  contains "$label words" "not confirmed" "$out"
  n=$((n+1)); want_requests "$label" "$n"
  [ -d "$draft/attachments" ] && [ -f "$draft/report.json" ] || bad "$label: the draft is gone"
  ! grep -qE '"(sent|accepted)"' "$draft/status.json" 2>/dev/null || bad "$label: status claims delivery"
  words="${out//$ID/ID}"; words="${words//$DIGEST/DIGEST}"
}
refuse_case "server error" "$HTTP_SERVER" '{"error":"boom"}'; w500="$words"
refuse_case "conflict" "$HTTP_CONFLICT" '{"error":"conflict"}'; w409="$words"
refuse_case "too large" "$HTTP_TOO_LARGE" '{"error":"too large"}'; w413="$words"
refuse_case "rate limited" "$HTTP_LIMITED" '{"error":"slow down"}'; w429="$words"
for pair in "$HTTP_CONFLICT:$w409" "$HTTP_TOO_LARGE:$w413" "$HTTP_LIMITED:$w429"; do
  [ "${pair#*:}" != "$w500" ] || bad "${pair%%:*} has no words of its own"
done
[ "$w409" != "$w413" ] && [ "$w413" != "$w429" ] && [ "$w409" != "$w429" ] || bad "409, 413 and 429 share their words"
refuse_case "200 for another ID" "$HTTP_OK" '{"id":"AK-20000101-AAAAAAAAAA","status":"accepted"}'
refuse_case "202 pending" "$HTTP_ACCEPTED" '{"status":"pending"}'
refuse_case "200 that is not JSON" "$HTTP_OK" '<html>ok</html>'
refuse_case "a redirect is not followed" "$HTTP_REDIRECT" '{}' "$stub_url"
plan "$HTTP_OK"
run send "$ID" --confirm "$DIGEST"; check "a 200 acceptance" 0 "$rc"
rm -f "${tmp:?}/plan.json"

# --- no endpoint: an .eml and exit 5, never "sent"
unset AGENT_KIT_REPORT_CONFIG
sent_before="$(requests)"
new_draft "Manual mail"; printf 'detail\n' >"$tmp/detail.txt"; run attach "$ID" "$tmp/detail.txt"; preview_of "$ID"
contains "by hand: said in the preview" "by hand" "$out"
lacks "by hand: Discord gets no title" "Manual mail" "${out#*Discord sees:}"
subject="$(jq -r .subject "$draft/payload.json")"; wanted_sha="$(jq -r '.attachments[0].sha256' "$draft/payload.json")"
jq -r .body "$draft/payload.json" >"$tmp/body.txt"
run send "$ID" --confirm "$DIGEST"; check "no endpoint" "$EXIT_NO_ENDPOINT" "$rc"
eml="$draft/$ID.eml"
[ -f "$eml" ] || bad "no .eml written"
contains "the .eml is named" "$ID.eml" "$out"; contains "address in the how-to" "$ADDRESS" "$out"
contains "status not sent" "not sent" "$(status_text)"
mail="$(node "$src/services/bug-report/test/helpers/mime.mjs" "$eml" 2>&1)"
jq -e --arg s "$subject" --arg a "$ADDRESS" --arg h "$wanted_sha" --rawfile b "$tmp/body.txt" '
  .headers.subject == $s and (.headers.to | contains($a))
  and ([.leaves[] | select(.filename == "detail.txt") | .sha256] == [$h])
  and ([.leaves[] | select(.filename == null) | .text | gsub("\r"; "") | sub("\n+$"; "")] | index($b | sub("\n+$"; "")) != null)' <<<"$mail" >/dev/null ||
  bad "the .eml does not carry the previewed mail: $mail"
want_requests "no endpoint sends nothing" "$sent_before"

# --- the ~/.config override
mkdir -p "$HOME/.config/agent-kit"; jq -n --arg e "$stub_url" '{endpoint:$e}' >"$HOME/.config/agent-kit/report.json"
new_draft "Config from the home folder"; preview_of "$ID"
run send "$ID" --confirm "$DIGEST"; check "send through ~/.config" 0 "$rc"
rm -f "${HOME:?}/.config/agent-kit/report.json"

# --- http only to this machine: a fake curl records whether anything was tried
printf '#!/usr/bin/env bash\necho "$@" >>%q\ncat >/dev/null\nexit %s\n' "$tmp/curl.log" "$CURL_CANNOT_CONNECT" >"$tmp/curl"; chmod +x "$tmp/curl"
export AGENT_KIT_CURL="$tmp/curl"
for url in http://reports.example.invalid/v1/reports http://127.0.0.1.example.invalid/v1/reports \
  http://localhost.example.invalid/v1/reports http://127.0.0.1@example.invalid/v1/reports ftp://127.0.0.1/v1/reports; do
  use_endpoint "$url"; rm -f "${tmp:?}/curl.log"
  new_draft "Foreign endpoint"; run preview "$ID"; DIGEST="$(sed -n 's/^confirm: //p' <<<"$out")"
  run send "$ID" --confirm "${DIGEST:-$ZERO_DIGEST}"; check "refused endpoint $url" 1 "$rc"
  [ ! -e "$tmp/curl.log" ] || bad "curl was called for $url"
done
for url in https://reports.example.invalid/v1/reports http://localhost:1/v1/reports; do
  use_endpoint "$url"; rm -f "${tmp:?}/curl.log"
  new_draft "Allowed endpoint"; preview_of "$ID"
  run send "$ID" --confirm "$DIGEST"; check "$url is tried" "$EXIT_UNCONFIRMED" "$rc"
  args="$(cat "$tmp/curl.log" 2>/dev/null)"
  [ -n "$args" ] || bad "curl was not called for $url"
  ! grep -qE -- '(^| )(--location|-[a-zA-Z]*L)( |$)' <<<"$args" || bad "curl follows redirects"
done
unset AGENT_KIT_CURL

# --- surface and runtime
export T3CODE_THREAD_ID=thread-1 WSL_DISTRO_NAME=Ubuntu
use_endpoint "$stub_url"
new_draft "Detected in WSL"; preview_of "$ID"
body_text="$(jq -r .body "$draft/payload.json" | tr '[:upper:]' '[:lower:]')"
contains "surface t3" "t3" "$body_text"; contains "runtime wsl" "wsl" "$body_text"
unset T3CODE_THREAD_ID WSL_DISTRO_NAME
export SSH_CONNECTION="192.0.2.1 1 192.0.2.2 22"
new_draft "Detected remote"; preview_of "$ID"
body_text="$(jq -r .body "$draft/payload.json" | tr '[:upper:]' '[:lower:]')"
contains "surface terminal" "terminal" "$body_text"; contains "runtime remote" "remote" "$body_text"
lacks "SSH address not sent" "192.0.2.2" "$body_text"

exit "$((fails > 0))"
