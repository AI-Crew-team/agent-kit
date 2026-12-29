#!/usr/bin/env bash
# A check's evidence survives a same-tree amend only while its original run is fresh.
source "$(dirname "$0")/../lib/lib.sh"
readonly SECONDS_PER_DAY=86400
readonly COPY_DAY=6
readonly EXPIRY_DAY=7
readonly EXIT_REFUSED=2
tmp="$(mktemp -d)" || exit 1
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock" AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl"
export AGENT_KIT_PROJECT="$tmp/adapter.json" EVIDENCE_INPUT="$tmp/input"
repo="$tmp/repo"
git init -q -b main "$repo" || exit 1
cd "$repo" || exit 1
git config user.email t@example.com
git config user.name t
git config commit.gpgsign false
printf 'initial\n' >tracked
git add tracked && git commit -q -m first || exit 1
printf 'initial\n' >"$EVIDENCE_INPUT"

cc="$src/kit/bin/checks/check-commit"
ledger="$src/kit/bin/checks/check-ledger"
origin="$(date +%s)"
export AGENT_KIT_LEDGER_NOW="$origin"
set_adapter() {
  jq -nc --arg check "$1" --argjson inputs "${2:-[\"input\"]}" \
    '{check: $check, check_inputs: $inputs}' >"$AGENT_KIT_PROJECT"
}
run() {
  local label="$1" expected_exit="$2" expected_result="$3" out rc
  out="$("$cc" HEAD 2>&1)"; rc=$?
  check "$label exit status" "$expected_exit" "$rc"
  check "$label result (output: $out)" "$expected_result" "$(last_log .result)"
}
last_log() { tail -n 1 "$AGENT_KIT_CHECK_LOG" | jq -r "$1"; }
marker() { printf '.git/agent-kit/checks/%s\n' "$(git rev-parse HEAD)"; }
set_adapter true
run "original check" 0 pass
original_marker="$(cat "$(marker)")"
original_ledger="$("$ledger" list)"

git commit -q --amend -m amended || exit 1
export AGENT_KIT_LEDGER_NOW=$((origin + COPY_DAY * SECONDS_PER_DAY))
run "copy a six-day-old pass" 0 pass-ledger
check "copy keeps the original marker time" "$original_marker" "$(cat "$(marker)")"
check "copy leaves ledger unchanged" "$original_ledger" "$("$ledger" list)"

export AGENT_KIT_LEDGER_NOW=$((origin + EXPIRY_DAY * SECONDS_PER_DAY))
run "copied pass expires at a week" 0 pass

# Inject a later failure through the ledger because check-commit would reuse the fresh marker.
identity="$(sed -n 's/^identity=//p' "$(marker)")"
export AGENT_KIT_LEDGER_NOW=$((AGENT_KIT_LEDGER_NOW + 1))
"$ledger" record --tree --identity "$identity" --result fail || exit 1
run "later tree failure cancels a fresh commit marker" 0 pass

printf 'updated\n' >"$EVIDENCE_INPUT"
run "external input change invalidates existing evidence" 0 pass
run "unchanged external input reuses evidence" 0 pass-recorded

printf 'updated\n' >tracked
git commit -q -am mutations || exit 1
before_mutations="$("$ledger" list)"
assert_no_evidence() {
  [ ! -e "$(marker)" ] || { echo "  $1: unexpected commit marker"; fails=$((fails+1)); }
  check "$1: ledger unchanged" "$before_mutations" "$("$ledger" list)"
}
set_adapter 'printf "during check\n" >"$EVIDENCE_INPUT"'
run "check changes a declared input" 1 fail
check "input changed during the check" "during check" "$(cat "$EVIDENCE_INPUT")"
check "input mutation refusal reason" changed-during-check "$(last_log .reason)"
assert_no_evidence "changed input"
set_adapter 'printf "%s\n" "{\"check\":\"true\"}" >"$AGENT_KIT_PROJECT"'
run "check changes its own adapter" 1 fail
check "adapter changed during the check" true "$(jq -r .check "$AGENT_KIT_PROJECT")"
check "adapter mutation refusal reason" changed-during-check "$(last_log .reason)"
assert_no_evidence "changed adapter"

for malformed in '"input"' '[true]' '[""]' '["two\nlines"]' false null; do
  set_adapter 'echo BAD-INPUT-CHECK-RAN' "$malformed"
  run "malformed check_inputs $malformed" "$EXIT_REFUSED" refused
done
assert_no_evidence "malformed inputs"

exit "$fails"
