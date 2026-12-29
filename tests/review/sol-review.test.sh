#!/usr/bin/env bash
# kit/bin/models/sol-review BRIEF OUT: runs `codex exec` read-only with the reviewer
# agent's body, an adapter text and the brief on stdin; exit 3 means unavailable. A fake codex (AGENT_KIT_CODEX) records what it got.
source "$(dirname "$0")/../lib/lib.sh"
readonly SOL="$src/kit/bin/models/sol-review"
readonly EXIT_UNAVAILABLE=3
readonly FENCE_CLOSE=2
readonly ADAPTER='You run in Codex with a read-only sandbox. Skip the mutation gate and every step that runs a command that writes, and write no file. Return the whole review, in the format the review file would have, as your final message.'
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
off() { printf '%s' "$1" >"$tmp/off.txt"; export AGENT_KIT_MODELS_OFF="$tmp/off.txt"; }
off ''
cat >"$tmp/fake-codex" <<'F'
#!/usr/bin/env bash
# Records the arguments (one per line) and stdin; writes the -o file; FAKE_CODEX_FAIL=1 exits 1 first.
printf '%s\n' "$@" >"$FAKE_CODEX_DIR/args"; cat >"$FAKE_CODEX_DIR/stdin"
[ -z "${FAKE_CODEX_FAIL:-}" ] || exit 1
while [ $# -gt 0 ]; do [ "$1" = -o ] && { printf 'FAKE REVIEW\n' >"$2"; break; }; shift; done
F
chmod +x "$tmp/fake-codex"
export AGENT_KIT_CODEX="$tmp/fake-codex" FAKE_CODEX_DIR="$tmp"
mkdir -p "$tmp/repo"
printf 'Brief line one.\nQuote "x" and '"'"'y'"'"' and $HOME and $(touch %s/ran) and `id`\n' "$tmp" >"$tmp/brief.md"
"$SOL" "$tmp/brief.md" "$tmp/review.md" --repo "$tmp/repo" >/dev/null 2>&1; check "sol-review" 0 $?
args="$(cat "$tmp/args" 2>/dev/null)"
contains "model" "fixture-sol" "$args"; contains "exec" "exec" "$args"
contains "effort" "model_reasoning_effort=high" "$args"
contains "read-only sandbox" "read-only" "$args"
contains "repo" "$tmp/repo" "$args"
[ "$(cat "$tmp/review.md" 2>/dev/null)" = "FAKE REVIEW" ] || { echo "  OUT not written"; fails=$((fails+1)); }

# stdin order: reviewer body (no frontmatter), the adapter text, then the brief.
body_first="$(awk -v nfence="$FENCE_CLOSE" 'f&&NF{print;exit} /^---$/{n++; if(n==nfence) f=1}' "$src/kit/agents/reviewer.md")"
stdin="$(cat "$tmp/stdin" 2>/dev/null)"
lacks "no frontmatter name line" "name: reviewer" "$stdin"
lacks "no tier line" "tier: strong" "$stdin"
pos() { awk -v s="$2" 'BEGIN{RS="\001"} {print index($0, s)}' <<<"$1"; }
p_body="$(pos "$stdin" "$body_first")"; p_adapt="$(pos "$stdin" "$ADAPTER")"; p_brief="$(pos "$stdin" "Brief line one.")"
{ [ "${p_body:-0}" -gt 0 ] && [ "${p_adapt:-0}" -gt "$p_body" ] && [ "${p_brief:-0}" -gt "$p_adapt" ]; } \
  || { echo "  stdin order wrong: body $p_body, adapter $p_adapt, brief $p_brief"; fails=$((fails+1)); }

# Bad case: quotes, $ and backticks in the brief reach codex unchanged, through stdin and not an argument; nothing ran.
contains "brief unchanged" 'Quote "x" and '"'"'y'"'"' and $HOME and $(touch '"$tmp"'/ran) and `id`' "$stdin"
lacks "brief not in the arguments" 'Quote "x"' "$args"
[ ! -e "$tmp/ran" ] || { echo "  the brief was executed"; fails=$((fails+1)); }

# Exit 3 with a reason on stderr: codex missing, sol and the strong tier off, codex failing.
rm -f "$tmp/review.md"
err="$(AGENT_KIT_CODEX="$tmp/no-such-codex" "$SOL" "$tmp/brief.md" "$tmp/review.md" 2>&1 >/dev/null)"; check "codex missing" "$EXIT_UNAVAILABLE" $?
[ -n "$err" ] || { echo "  codex missing: no reason on stderr"; fails=$((fails+1)); }
off 'sol
'
err="$("$SOL" "$tmp/brief.md" "$tmp/review.md" 2>&1 >/dev/null)"; check "sol off" "$EXIT_UNAVAILABLE" $?
[ -n "$err" ] || { echo "  sol off: no reason on stderr"; fails=$((fails+1)); }
off ''
err="$(FAKE_CODEX_FAIL=1 "$SOL" "$tmp/brief.md" "$tmp/review.md" 2>&1 >/dev/null)"; check "codex fails" "$EXIT_UNAVAILABLE" $?
[ -n "$err" ] || { echo "  codex fails: no reason on stderr"; fails=$((fails+1)); }

# No ID known yet: the lookup runs once from Codex's own list; with no list the refusal says to run resolve-models, not "off".
mkdir -p "$tmp/codex-home"
export CODEX_HOME="$tmp/codex-home"
saved_resolved="$AGENT_KIT_RESOLVED"; export AGENT_KIT_RESOLVED="$tmp/resolved.json"
rm -f "$tmp/review.md" "$AGENT_KIT_RESOLVED"
err="$("$SOL" "$tmp/brief.md" "$tmp/review.md" 2>&1 >/dev/null)"; check "no ID and no list" "$EXIT_UNAVAILABLE" $?
contains "says to run resolve-models" "resolve-models" "$err"
printf '{"models":[{"slug":"gpt-9.1-sol","visibility":"list"}]}' >"$CODEX_HOME/models_cache.json"
rm -f "$AGENT_KIT_RESOLVED"
"$SOL" "$tmp/brief.md" "$tmp/review.md" >/dev/null 2>&1; check "ID found by one lookup" 0 $?
contains "looked-up model used" "gpt-9.1-sol" "$(cat "$tmp/args")"
off 'sol
'
rm -f "$AGENT_KIT_RESOLVED" "$tmp/review.md"
err="$("$SOL" "$tmp/brief.md" "$tmp/review.md" 2>&1 >/dev/null)"; check "sol off with a list" "$EXIT_UNAVAILABLE" $?
contains "off message" "switched off" "$err"
off ''
export AGENT_KIT_RESOLVED="$saved_resolved"
exit "$fails"
