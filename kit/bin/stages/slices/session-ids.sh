# shellcheck shell=bash
# Which session holds a claim: a slice record of slice-run or its finish.json. Sourced by stages/slice-run and
# gates/build-ended. A session has a T3 Code thread id and a Claude Code or Codex id, each in a field of its own, so an
# id of one kind never matches another. AGENT_KIT_SESSION_ID is the id the next-step hook got: of Claude Code or of Codex.

# session_ids_json: the ids of the calling session as an object, without the ones it does not have.
session_ids_json() {
  jq -nc --arg t "${T3CODE_THREAD_ID:-}" --arg c "${CLAUDE_CODE_SESSION_ID:-}" --arg x "${CODEX_THREAD_ID:-}" \
    '{t3_thread: $t, claude_session: $c, codex_thread: $x} | with_entries(select(.value != ""))'
}
# session_holds FILE: the calling session is the one FILE names, by any of its ids.
session_holds() {
  jq -e --arg t "${T3CODE_THREAD_ID:-}" --arg c "${CLAUDE_CODE_SESSION_ID:-}" --arg x "${CODEX_THREAD_ID:-}" --arg h "${AGENT_KIT_SESSION_ID:-}" \
    'def is($id): . != null and . != "" and . == $id;
     (.t3_thread | is($t)) or (.claude_session | is($c) or is($h)) or (.codex_thread | is($x) or is($h))' "$1" >/dev/null 2>&1
}
# session_named FILE: FILE names some session.
session_named() { jq -e '[.t3_thread, .claude_session, .codex_thread] | any(. != null and . != "")' "$1" >/dev/null 2>&1; }
