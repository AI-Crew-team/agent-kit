# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # the suites read out, rc, ID and DIGEST; src is lib.sh's
# Shared by the suites of /report-bug. Source it after lib.sh; it is not a test.
# HOME is a throwaway folder, every session variable is unset, and the only endpoint a suite can reach is a stub on 127.0.0.1.
readonly RUN_SECONDS=60
readonly PORT_WAIT_TRIES=100
readonly PORT_WAIT_STEP=0.1
readonly HASH_BITS=256
report="$src/kit/bin/report/bug-report"
redact="$src/kit/bin/report/redact.pl"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
stub_pid=""
cleanup() { [ -z "$stub_pid" ] || kill "$stub_pid" 2>/dev/null; chmod -R u+rwX "${tmp:?}" 2>/dev/null; rm -rf "${tmp:?}"; }
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR CLAUDE_CODE_SESSION_ID CLAUDE_SESSION_ID CODEX_HOME CODEX_THREAD_ID T3CODE_THREAD_ID SSH_CONNECTION \
  WSL_DISTRO_NAME AGENT_KIT_REPORTS_DIR AGENT_KIT_REPORT_CONFIG AGENT_KIT_CURL XDG_CONFIG_HOME XDG_STATE_HOME
export NO_PROXY="127.0.0.1,localhost" no_proxy="127.0.0.1,localhost"
USER="$(id -un)"; export USER LOGNAME="$USER"
reports="$HOME/.local/state/agent-kit/reports"

bad() { echo "  $1"; fails=$((fails+1)); }
[ -x "$report" ] || bad "${report#"$src"/} is missing or not executable"

# run ARGS...: the client with nothing on stdin; out is stdout and stderr, rc its exit code
run() { out="$(perl "$src/tests/lib/bounded.pl" "$RUN_SECONDS" "$report" "$@" 2>&1 </dev/null)"; rc=$?; }
# runin JSON ARGS...: the same with JSON on stdin
runin() { local json="$1"; shift; out="$(printf '%s' "$json" | perl "$src/tests/lib/bounded.pl" "$RUN_SECONDS" "$report" "$@" 2>&1)"; rc=$?; }

# new_draft [TITLE] [STEPS]: a draft with every field; sets ID and draft
new_draft() {
  local json
  json="$(jq -cn --arg t "${1:-Hook fails on commit}" --arg s "${2:-run a commit in any repo}" \
    '{title:$t, steps:$s, expected:"the commit passes", actual:"exit 1 with no message", impact:"major"}')"
  runin "$json" new --provider "${PROVIDER:-claude}"
  ID="$(sed -n 's/^id: //p' <<<"$out" | head -1)"
  [ "$rc" -eq 0 ] && [ -n "$ID" ] || { bad "new failed (exit $rc): $out"; ID=AK-00000000-MISSING234; }
  draft="$reports/$ID"
}
# preview_of ID: runs preview; sets DIGEST
preview_of() {
  run preview "$1"
  DIGEST="$(sed -n 's/^confirm: //p' <<<"$out" | tail -1)"
  [ "$rc" -eq 0 ] && [ -n "$DIGEST" ] || bad "preview failed (exit $rc): $out"
}

sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a "$HASH_BITS" "$1" | cut -d' ' -f1; fi; }
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

# start_stub: a node server that logs into $tmp/log; sets stub_url. use_endpoint points the client at a URL.
start_stub() {
  mkdir -p "$tmp/log"; local tries=0
  node "$src/tests/report/stub-server.mjs" "$tmp/port" "$tmp/log" "$tmp/plan.json" >"$tmp/stub.out" 2>&1 &
  stub_pid=$!
  while [ ! -s "$tmp/port" ] && [ "$tries" -lt "$PORT_WAIT_TRIES" ]; do sleep "$PORT_WAIT_STEP"; tries=$((tries+1)); done
  [ -s "$tmp/port" ] || { bad "the stub did not start: $(cat "$tmp/stub.out")"; exit 1; }
  stub_url="http://127.0.0.1:$(cat "$tmp/port")/v1/reports"
}
use_endpoint() { jq -n --arg e "$1" '{endpoint:$e}' >"$tmp/override.json"; export AGENT_KIT_REPORT_CONFIG="$tmp/override.json"; }
requests() { find "$tmp/log" -name 'req-*.json' 2>/dev/null | wc -l | tr -d ' '; }
want_requests() { local n; n="$(requests)"; [ "$n" = "$2" ] || bad "$1: the server saw $n requests, want $2"; }   # want_requests LABEL N
plan() { jq -n --argjson s "$1" --arg b "${2:-}" --arg l "${3:-}" '{status:$s} + (if $b == "" then {} else {body:$b} end) + (if $l == "" then {} else {location:$l} end)' >"$tmp/plan.json"; }
status_text() { cat "$draft/status.json" 2>/dev/null; }
