#!/usr/bin/env bash
# kit/bin/models/resolve-models: the newest ID per vendor family goes into the resolved-models file; tier and model read it.
source "$(dirname "$0")/../lib/lib.sh"
resolve="$src/kit/bin/models/resolve-models"; tier="$src/kit/bin/models/tier"; model="$src/kit/bin/models/model"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
readonly WEEK=604800 DAY=86400 OLD_STAMP=5 SIX=6
unset AGENT_KIT_TOOL CLAUDECODE CODEX_THREAD_ID CODEX_SANDBOX
export AGENT_KIT_RESOLVED="$tmp/resolved.json" CODEX_HOME="$tmp/codex" PATH="$tmp/bin:$PATH"
mkdir -p "$CODEX_HOME" "$tmp/bin"
# The real agy is never called: until a case installs its own, agy fails with no output.
printf '#!/bin/sh\nexit 1\n' >"$tmp/bin/agy"; chmod +x "$tmp/bin/agy"
stamp() { jq -r --arg k "$1" '.[$k] // "none"' "$AGENT_KIT_RESOLVED"; }
age() { jq --arg k "$1" --argjson at "$(($(date +%s) - $2))" '.[$k] = $at' "$AGENT_KIT_RESOLVED" >"$tmp/x" && mv "$tmp/x" "$AGENT_KIT_RESOLVED"; }
same() { [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }; }
cache() { jq -n --argjson s "$1" '{models: ($s | map({slug: ., visibility: "list"}))}' >"$CODEX_HOME/models_cache.json"; }

# First run: the highest version of each family wins; an unversioned ID counts as version 0; hidden models are skipped.
jq -n '{models: [{slug:"gpt-6-sol",visibility:"list"},{slug:"gpt-6.2-sol",visibility:"list"},{slug:"gpt-6.1-sol",visibility:"list"},
  {slug:"gpt-9-sol",visibility:"hide"},{slug:"gpt-6-luna",visibility:"list"},{slug:"gpt-5.6-luna",visibility:"list"},{slug:"gpt-6.3-astra",visibility:"list"}]}' >"$CODEX_HOME/models_cache.json"
out="$("$resolve")"; rc=$?
check "first run" 0 "$rc"; same "first resolution is silent" "" "$out"
same "sol" "gpt-6.2-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"
same "luna" "gpt-6-luna" "$(jq -r .ids.codex.luna "$AGENT_KIT_RESOLVED")"
same "astra" "gpt-6.3-astra" "$(jq -r .ids.codex.astra "$AGENT_KIT_RESOLVED")"
same "tier reads the file" "gpt-6.3-astra" "$("$tier" top --tool codex)"
same "effort stays" "high" "$("$tier" strong --tool codex --effort)"
same "model reads the file" "gpt-6.2-sol" "$("$model" sol --tier strong --tool codex)"
same "claude is untouched" "sonnet" "$("$tier" standard --tool claude)"
same "gemini with no ID is unset" "" "$("$tier" light --tool gemini)"

# --if-stale: under a week old does nothing, even when the list changed.
cache '["gpt-6.4-sol","gpt-6-luna","gpt-6.3-astra"]'
out="$("$resolve" --if-stale)"; same "fresh file is not rechecked" "" "$out"
same "sol unchanged" "gpt-6.2-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"
jq --argjson at "$(($(date +%s) - DAY * SIX))" '.checked_at = $at' "$AGENT_KIT_RESOLVED" >"$tmp/x" && mv "$tmp/x" "$AGENT_KIT_RESOLVED"
"$resolve" --if-stale >/dev/null; same "6 days old: not rechecked" "gpt-6.2-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"

# A week old: rechecked, a changed ID is reported in one line, an unchanged one is silent.
jq --argjson at "$(($(date +%s) - WEEK - 1))" '.checked_at = $at' "$AGENT_KIT_RESOLVED" >"$tmp/x" && mv "$tmp/x" "$AGENT_KIT_RESOLVED"
out="$("$resolve" --if-stale)"
same "change reported" "sol: gpt-6.2-sol -> gpt-6.4-sol" "$out"
same "new ID stored" "gpt-6.4-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"
out="$("$resolve")"; same "no change is silent" "" "$out"

# A failing source keeps the last known IDs.
rm "$CODEX_HOME/models_cache.json"
out="$("$resolve")"; rc=$?; check "missing list" 0 "$rc"; same "missing list is silent" "" "$out"
same "last ID kept" "gpt-6.4-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"

# Gemini: agy models output is searched for the family's IDs.
printf '#!/bin/sh\necho "available: gemini-3-neon gemini-4-neon gemini-4-carbon gemini-helium"\n' >"$tmp/bin/agy"; chmod +x "$tmp/bin/agy"
"$resolve" >/dev/null
same "gemini neon" "gemini-4-neon" "$(jq -r .ids.gemini.neon "$AGENT_KIT_RESOLVED")"
same "gemini helium (no version)" "gemini-helium" "$(jq -r .ids.gemini.helium "$AGENT_KIT_RESOLVED")"

# Gemini: a name is taken whole (gemini-4.1-neon-preview is not gemini-4.1-neon); agy runs once and cannot eat the loop's stdin.
rm -f "$AGENT_KIT_RESOLVED"; : >"$tmp/agy-calls"
printf '#!/bin/sh\necho x >>"%s"\ncat >/dev/null\necho "gemini-4.1-neon-preview gemini-3-neon, gemini-helium."\n' "$tmp/agy-calls" >"$tmp/bin/agy"
"$resolve" >/dev/null
same "agy asked once" "1" "$(wc -l <"$tmp/agy-calls" | tr -d ' ')"
same "suffixed name not truncated" "gemini-3-neon" "$(jq -r .ids.gemini.neon "$AGENT_KIT_RESOLVED")"
same "second family found after agy read stdin" "gemini-helium" "$(jq -r .ids.gemini.helium "$AGENT_KIT_RESOLVED")"
printf '#!/bin/sh\necho "gemini-4.1-neon-preview"\n' >"$tmp/bin/agy"
rm -f "$AGENT_KIT_RESOLVED"; "$resolve" >/dev/null
same "only a suffixed name: no bogus ID" "null" "$(jq -r .ids.gemini.neon "$AGENT_KIT_RESOLVED")"

# 6.10 is newer than 6.9.
cache '["gpt-6.9-sol","gpt-6.10-sol"]'
rm -f "$AGENT_KIT_RESOLVED"; "$resolve" >/dev/null
same "6.10 beats 6.9" "gpt-6.10-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"

# Every lookup fails: checked_at stays, tried_at is set, and --if-stale does not retry within a day.
printf '#!/bin/sh\nexit 1\n' >"$tmp/bin/agy"
rm "$CODEX_HOME/models_cache.json"; echo "{\"checked_at\": $OLD_STAMP}" >"$AGENT_KIT_RESOLVED"
"$resolve" >/dev/null
same "checked_at unchanged" "$OLD_STAMP" "$(stamp checked_at)"
[ "$(stamp tried_at)" != none ] || { echo "  tried_at not set"; fails=$((fails+1)); }
cache '["gpt-7-sol"]'
"$resolve" --if-stale >/dev/null
same "no retry within a day" "null" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"
age tried_at $((DAY + 1))
"$resolve" --if-stale >/dev/null
same "retry after a day" "gpt-7-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"
[ "$(stamp checked_at)" != "$OLD_STAMP" ] || { echo "  checked_at not set after success"; fails=$((fails+1)); }

# A non-integer checked_at counts as stale.
echo '{"ids":{},"checked_at":"soon"}' >"$AGENT_KIT_RESOLVED"
"$resolve" --if-stale >/dev/null
same "non-integer checked_at is stale" "gpt-7-sol" "$(jq -r .ids.codex.sol "$AGENT_KIT_RESOLVED")"

# Nothing to look up (only Claude cells): the check still counts, checked_at is written.
echo '{"claude":{"standard":{"family":"sonnet"}}}' >"$tmp/tiers.json"
rm -f "$CODEX_HOME/models_cache.json"
echo '{"ids":{}}' >"$AGENT_KIT_RESOLVED"
echo "{}" >"$tmp/models.json"
AGENT_KIT_TIERS="$tmp/tiers.json" AGENT_KIT_MODELS_JSON="$tmp/models.json" "$resolve" >/dev/null
[ "$(stamp checked_at)" != none ] || { echo "  nothing to look up: checked_at not set"; fails=$((fails+1)); }
same "no temp files left" "resolved.json" "$(/bin/ls -A "$tmp" | /usr/bin/grep -i 'resolved' | head -n1)"

# The off list matches a family's resolved ID.
echo gpt-7-sol >"$tmp/off"
out="$(AGENT_KIT_MODELS_OFF="$tmp/off" "$tier" standard --tool codex)"; same "resolved ID switched off" "" "$out"

exit $((fails > 0))
