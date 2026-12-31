#!/usr/bin/env bash
# The nine kit agents' `model:` and `tier:`, and what a fresh install renders from them
# on a machine with no unavailable list. The table below is the contract.
source "$(dirname "$0")/../lib/lib.sh"
readonly FM_KEY_SKIP=3 AGENT_COUNT=9
# agent|model in the source|tier|model rendered for Claude Code
table='builder|sonnet|standard|sonnet
test-author|sonnet|standard|sonnet
transcript-reader|sonnet|standard|sonnet
critic|opus|strong|opus
manual-tester|sonnet|standard|sonnet
mutation-judge|opus|strong|opus
researcher|haiku|light|haiku
reviewer|opus|strong|opus
brief-reader||strong|opus'
fm() { awk -v k="$2" -v skip="$FM_KEY_SKIP" 'NR==1&&$0=="---"{f=1;next} f&&$0=="---"{exit} f&&index($0,k": ")==1{print substr($0,length(k)+skip)}' "$1"; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export AGENT_KIT_MODELS_OFF="$tmp/none.txt"
mkdir -p "$tmp/profile"; "$src/kit/bin/install" --profile "$tmp/profile" >/dev/null 2>&1; check "install on the real kit" 0 $?
while IFS='|' read -r a model tier rendered; do
  f="$src/kit/agents/$a.md"
  [ -f "$f" ] || { echo "  agent $a: no file"; fails=$((fails+1)); continue; }
  [ "$(fm "$f" model)" = "$model" ] || { echo "  $a: source model '$(fm "$f" model)', want '$model'"; fails=$((fails+1)); }
  [ "$(fm "$f" tier)" = "$tier" ] || { echo "  $a: source tier '$(fm "$f" tier)', want '$tier'"; fails=$((fails+1)); }
  [ "$(fm "$tmp/profile/agents/$a.md" model)" = "$rendered" ] || { echo "  $a: rendered model '$(fm "$tmp/profile/agents/$a.md" model)', want '$rendered'"; fails=$((fails+1)); }
done <<<"$table"
[ "$(find "$src/kit/agents" -name '*.md' | wc -l | tr -d ' ')" = "$AGENT_COUNT" ] || { echo "  the kit does not hold exactly the nine agents of the table"; fails=$((fails+1)); }
exit "$fails"
