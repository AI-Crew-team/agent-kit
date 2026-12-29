#!/usr/bin/env bash
# kit/bin/models/model and the unavailable-model list: a model name first, a tier second, the session model last.
# Also kit/bin/models/tier honouring the list, resolve_model in kit/bin/lib.sh, kit/models.json, and lib/lib.sh keeping the owner's list out.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
unset AGENT_KIT_TOOL AGENT_KIT_TIERS CLAUDECODE
same() { [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }; }

# A fixture kit: the real scripts, the real tiers.json, and a test models.json where `sol` maps to a model that is not the codex
# strong tier's, so step 1 and step 2 of the resolution are told apart. Tiers variant: claude standard is not sonnet.
mkkit() {   # mkkit NAME: sets $fk to the fixture kit folder
  fk="$tmp/$1"; mkdir -p "$fk/bin"; cp -R "$src"/kit/bin/. "$fk/bin/"
  cp "$src/kit/tiers.json" "$fk/tiers.json"
  cat >"$fk/models.json" <<'J'
{"claude": {"haiku": {"model": "haiku"}, "sonnet": {"model": "sonnet"}, "opus": {"model": "opus"}, "fable": {"model": "fable"}},
 "codex": {"sol": {"model": "gpt-sol-alt", "effort": "medium"}},
 "gemini": {}, "grok": {}}
J
}
off() { printf '%s' "$1" >"$tmp/off.txt"; export AGENT_KIT_MODELS_OFF="$tmp/off.txt"; }
off_none() { export AGENT_KIT_MODELS_OFF="$tmp/no-such-list.txt"; }
# run BIN ARGS...: sets out (stdout only) and rc; stderr goes to $tmp/err
run() { out="$("$@" 2>"$tmp/err")"; rc=$?; }

realmodel="$src/kit/bin/models/model"; realtier="$src/kit/bin/models/tier"
[ -x "$realmodel" ] || echo "  kit/bin/models/model is missing or not executable"

# --- kit/models.json: the contract's content ---------------------------------------------------------------------------------
want='{"claude":{"haiku":{"model":"haiku"},"sonnet":{"model":"sonnet"},"opus":{"model":"opus"},"fable":{"model":"fable"}},"codex":{"sol":{"family":"sol","effort":"high"}},"gemini":{},"grok":{}}'
got="$(jq -cS . "$src/kit/models.json" 2>&1)"
same "kit/models.json content" "$(jq -cS . <<<"$want")" "$got"

# --- the real files -----------------------------------------------------------------------------------------------
off_none
run "$realmodel" sol --tier strong --tool codex; check "real: sol codex" 0 "$rc"; same "real: sol on codex" "fixture-sol" "$out"
run "$realmodel" sol --tier strong --tool codex --effort; check "real: sol effort" 0 "$rc"; same "real: sol effort" "high" "$out"
off 'sol
'
run "$realmodel" sol --tier strong --tool codex; check "real: sol off" 0 "$rc"; same "real: sol off prints nothing (the strong tier is the same model)" "" "$out"
run "$realmodel" sol --tier strong --tool codex --effort; same "real: sol off prints no effort" "" "$out"
off 'opus
'
run "$realmodel" opus --tier strong --tool claude; check "real: opus off, claude" 0 "$rc"; same "real: opus off prints nothing, not inherit" "" "$out"

# --- kit/bin/models/tier honours the list ------------------------------------------------------------------------------
off 'opus
'
run "$realtier" strong --tool claude; check "tier: opus off" 0 "$rc"; same "tier strong prints nothing when opus is off" "" "$out"
run "$realtier" standard --tool claude; same "tier standard is untouched by opus off" "sonnet" "$out"
off 'sol
'
run "$realtier" strong --tool codex; same "tier: a kit name turns off the model it resolves to (codex strong)" "" "$out"
run "$realtier" standard --tool codex; same "tier: sol off turns off codex standard too" "" "$out"
run "$realtier" light --tool codex; same "tier: another codex tier stays" "fixture-luna" "$out"
off 'fixture-sol
'
run "$realtier" strong --tool codex; same "tier: a resolved model name in the list" "" "$out"
run "$realmodel" sol --tier strong --tool codex; same "model: a resolved model name in the list" "" "$out"
run "$realtier" nonesuch --tool codex; check "tier: unknown tier still exits 2" "$EXIT_USAGE" "$rc"

# --- step 1 vs step 2 told apart with the fixture models.json -----------------------------------------------------
mkkit step; m="$fk/bin/models/model"
off_none
run "$m" sol --tier strong --tool codex; same "fixture: sol resolves to its own cell" "gpt-sol-alt" "$out"
run "$m" sol --tier strong --tool codex --effort; same "fixture: sol effort is the cell's" "medium" "$out"
off 'sol
'
run "$m" sol --tier strong --tool codex; check "fixture: sol off" 0 "$rc"; same "fixture: sol off gives the strong tier's model" "fixture-sol" "$out"
run "$m" sol --tier strong --tool codex --effort; same "fixture: sol off gives the strong tier's effort" "high" "$out"
off 'gpt-sol-alt
'
run "$m" sol --tier strong --tool codex; same "fixture: the resolved model off gives the strong tier's model" "fixture-sol" "$out"
off 'gpt-sol-alt
fixture-sol
'
run "$m" sol --tier strong --tool codex; check "fixture: both off" 0 "$rc"; same "fixture: both off prints nothing for codex (unset follows the parent)" "" "$out"
# A name absent for the tool means the tool cannot run it: sol on claude goes straight to the tier.
off_none
run "$m" sol --tier strong --tool claude; same "fixture: sol has no claude cell, so the tier answers" "opus" "$out"
# A tier whose own model is off is skipped too: sonnet and the standard tier's model both off.
off 'sonnet
'
run "$m" sonnet --tier standard --tool claude; check "fixture: sonnet off, standard is sonnet" 0 "$rc"; same "fixture: sonnet off with the tier on sonnet prints nothing" "" "$out"
jq '.claude.standard = {"model": "mid-model"}' "$fk/tiers.json" >"$tmp/t.json" && cp "$tmp/t.json" "$fk/tiers.json"
run "$m" sonnet --tier standard --tool claude; same "fixture: sonnet off falls to the standard tier's model" "mid-model" "$out"
off 'sonnet
mid-model
'
run "$m" sonnet --tier standard --tool claude; check "fixture: sonnet and mid-model off" 0 "$rc"; same "fixture: step 3 for claude prints nothing" "" "$out"
off_none
run "$m" sonnet --tier standard --tool claude; same "fixture: sonnet available" "sonnet" "$out"
# The effort of a step-1 cell comes with it; claude cells carry none.
run "$m" opus --tier strong --tool claude --effort; check "fixture: claude effort" 0 "$rc"; same "fixture: claude cell has no effort" "" "$out"

# --- usage and tool detection, as kit/bin/models/tier -------------------------------------------------------------------------------------
run "$m" opus --tier strong --tool cursor; check "unknown tool" "$EXIT_USAGE" "$rc"; contains "unknown tool named" "cursor" "$out$(cat "$tmp/err")"
run "$m" opus --tier huge --tool claude; check "unknown tier" "$EXIT_USAGE" "$rc"; contains "unknown tier named" "huge" "$out$(cat "$tmp/err")"
out="$(env -u CODEX_THREAD_ID -u CODEX_SANDBOX -u AGENT_KIT_TOOL CLAUDECODE=1 "$m" opus --tier strong 2>&1)"; rc=$?
check "claude marker picks the tool" 0 "$rc"; same "claude marker gives opus" "opus" "$out"
out="$(env -u CLAUDECODE -u CODEX_THREAD_ID -u CODEX_SANDBOX AGENT_KIT_TOOL=codex "$m" sol --tier strong 2>&1)"; rc=$?
check "AGENT_KIT_TOOL picks the tool" 0 "$rc"; same "AGENT_KIT_TOOL=codex gives sol's cell" "gpt-sol-alt" "$out"
out="$(env -u CLAUDECODE -u CODEX_THREAD_ID -u CODEX_SANDBOX -u AGENT_KIT_TOOL "$m" opus --tier strong 2>&1)"; rc=$?
check "no marker and no --tool" "$EXIT_USAGE" "$rc"

# --- bad case: a trailing space, a comment, blank and space-only lines must not turn every model off -----------------------------
mkkit bad; m="$fk/bin/models/model"; t="$fk/bin/models/tier"
off '# opus is off for now

   
sonnet   
'
run "$m" opus --tier strong --tool claude; same "bad case: a comment does not turn opus off" "opus" "$out"
run "$t" strong --tool claude; same "bad case: tier strong survives blank and comment lines" "opus" "$out"
run "$m" haiku --tier light --tool claude; same "bad case: haiku survives" "haiku" "$out"
run "$m" sol --tier strong --tool codex; same "bad case: sol survives" "gpt-sol-alt" "$out"
run "$m" sonnet --tier standard --tool claude; same "bad case: 'sonnet   ' with trailing spaces still turns sonnet off" "" "$out"
off '  opus  
'
run "$m" opus --tier strong --tool claude; same "bad case: surrounding spaces are ignored" "" "$out"
# A missing file means nothing is off.
export AGENT_KIT_MODELS_OFF="$tmp/missing.txt"
run "$m" opus --tier strong --tool claude; check "missing list" 0 "$rc"; same "missing list turns nothing off" "opus" "$out"
: >"$tmp/empty.txt"; export AGENT_KIT_MODELS_OFF="$tmp/empty.txt"
run "$m" opus --tier strong --tool claude; same "empty list turns nothing off" "opus" "$out"

# --- resolve_model in kit/bin/lib.sh (the one function everything uses) -------------------------------------------------------
mkkit lib
# shellcheck source=/dev/null
source "$fk/bin/lib.sh"
off_none
if declare -F resolve_model >/dev/null; then
  r="$(resolve_model codex sol strong)"
  same "resolve_model model line" "gpt-sol-alt" "$(sed -n 1p <<<"$r")"
  same "resolve_model effort line" "medium" "$(sed -n 2p <<<"$r")"
  r="$(resolve_model claude sonnet standard)"
  same "resolve_model claude model" "sonnet" "$(sed -n 1p <<<"$r")"
  same "resolve_model claude effort is empty" "" "$(sed -n 2p <<<"$r")"
  off 'opus
'
  r="$(resolve_model claude opus strong)"
  same "resolve_model step 3 for claude is inherit" "inherit" "$(sed -n 1p <<<"$r")"
  off 'gpt-sol-alt
fixture-sol
'
  r="$(resolve_model codex sol strong)"
  same "resolve_model step 3 for codex is empty" "" "$(sed -n 1p <<<"$r")"
else
  echo "  resolve_model is not defined in kit/bin/lib.sh"; fails=$((fails+1))
fi

# --- a suite never sees the owner's list -----------------------------------------------------------------------------
home="$tmp/home"; mkdir -p "$home/.config/agent-kit"; printf 'opus\n' >"$home/.config/agent-kit/models-off"
got="$(env -u AGENT_KIT_MODELS_OFF HOME="$home" bash -c 'source "$1/tests/lib/lib.sh"; printf %s "${AGENT_KIT_MODELS_OFF:-unset}"' _ "$src")"
[ "$got" != unset ] && [ ! -e "$got" ] || { echo "  tests/lib/lib.sh leaves AGENT_KIT_MODELS_OFF '$got'; it must name a path that does not exist"; fails=$((fails+1)); }
out="$(env -u AGENT_KIT_MODELS_OFF HOME="$home" bash -c 'source "$1/tests/lib/lib.sh"; "$1/kit/bin/models/tier" strong --tool claude' _ "$src" 2>&1)"
same "a real models-off with opus does not reach a suite" "opus" "$out"
# And without the suite helper, the default place is ~/.config/agent-kit/models-off.
out="$(env -u AGENT_KIT_MODELS_OFF HOME="$home" "$realtier" strong --tool claude 2>&1)"
same "the default list is ~/.config/agent-kit/models-off" "" "$out"

exit $((fails > 0))
