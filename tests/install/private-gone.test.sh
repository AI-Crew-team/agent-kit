#!/usr/bin/env bash
# The private layer is gone. install knows one brain only:
# 1. --private and --no-private are unknown options (exit 2, usage text that names no private layer);
# 2. a profile whose manifest still holds a `private` key (an older install) loses the key and everything placed from the
#    layer, and prints one notice line; the layer's folder may be gone from disk by then;
# 3. install writes no BRAIN_PRIVATE_DIR and no .agent-kit-private marker;
# 4. install writes no private-layer hook entry and removes one an older install wrote, owned or not.
# Fixtures only: a throwaway HOME and profile under one temp folder; the older install is built by hand into the profile.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../../kit/bin/lib.sh
source "$src/kit/bin/lib.sh"
readonly EXIT_USAGE=2 EDIT_ARGS=2
readonly NOTICE_PREFIX="install: the private layer is gone; dropping "
readonly NOTICE_SUFFIX=" from this profile"
readonly OLD_ENV=BRAIN_PRIVATE_DIR OLD_MARKER=.agent-kit-private OLD_HOOK=hooks/private-layer/run.sh
readonly OLD_FLOW_HOOK=hooks/flow-gate/run.sh LEFT_ALONE="left alone" RETIRED_LINE_PREFIX="- settings.json hooks: "
readonly OLD_DENY=PrivDeny OLD_RULE="- private rule" OLD_HOOK_TIMEOUT=5
readonly OLD_HOOK_MATCHER="Bash|Read|Edit|Write|MultiEdit|NotebookEdit|Glob|Grep"
readonly USAGE_WORD_PATTERN='private'
# shellcheck disable=SC2034  # out="$(inst ...)" keeps install output out of the test log, read or not
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR
brain="$tmp/brain"; priv="$tmp/private"
mkdir -p "$brain/skills/notes" "$priv/skills/pnotes" "$priv/agents" "$priv/settings/claude"
echo '# brain index' >"$brain/index.md"; echo '# private index' >"$priv/index.md"
printf -- '---\nname: notes\ndescription: Notes.\nmetadata:\n  origin: own\n  licence: own\n  share: no\n---\nBody.\n' >"$brain/skills/notes/SKILL.md"
printf -- '---\nname: pnotes\ndescription: Pnotes.\nmetadata:\n  origin: own\n  licence: own\n  share: no\n---\nBody.\n' >"$priv/skills/pnotes/SKILL.md"
printf -- '---\nname: pagent\ndescription: Private.\ntier: strong\n---\nPrivate.\n' >"$priv/agents/pagent.md"
echo "{\"permissions\": {\"deny\": [\"$OLD_DENY\"]}}" >"$priv/settings/claude/p.json"
: >"$priv/$OLD_MARKER"

newprof() { prof="$tmp/profile-$1"; mkdir -p "$prof"; m="$prof/.agent-kit/manifest.json"; s="$prof/settings.json"; }
inst() { "$src/kit/bin/install" --profile "$prof" "$@" 2>&1; }
hasnt() { ! grep -qF -- "$2" "$1" || { echo "  $3: $(basename "$1") has '$2'"; fails=$((fails+1)); }; }
edit_json() {   # FILE JQ-FILTER [jq args]: rewrite FILE in place
  local f="$1" filter="$2"; shift "$EDIT_ARGS"
  jq "$@" "$filter" "$f" >"$f.edit" && mv "$f.edit" "$f"
}
# Turn a brain-only profile into what an older install with `--private "$priv"` left: the manifest key, a skill link, a
# rendered agent, the layer's rules and index line in AGENTS.md, its settings env and deny, and the private-layer hook.
make_legacy() {   # NAME: sets prof, m, s
  newprof "$1"
  out="$(inst --brain "$brain" --no-projects)"; check "legacy $1: base install" 0 $?
  local hookcmd="bash $src/kit/$OLD_HOOK" agent="$prof/agents/pagent.md" rules="$prof/AGENTS.md" link="$prof/skills/pnotes"
  ln -s "$priv/skills/pnotes" "$link"
  printf 'legacy private agent\n' >"$agent"
  printf '%s\nRead `%s/index.md` at the start of every session.\n' "$OLD_RULE" "$priv" >>"$rules"
  edit_json "$s" '.env[$e] = $v | .permissions.deny += [$d] | .hooks.PreToolUse += [{matcher: $mt, hooks: [{type: "command", command: $c, timeout: $to}]}]' \
    --arg e "$OLD_ENV" --arg v "$priv" --arg d "$OLD_DENY" --arg mt "$OLD_HOOK_MATCHER" --arg c "$hookcmd" --argjson to "$OLD_HOOK_TIMEOUT"
  edit_json "$m" '.private = $v
    | .links += [{src: $ls, dest: $ld, hash: $lh}]
    | .rendered = (.rendered | map(if .dest == $rd then .hash = $rh else . end))
    | .rendered += [{src: $asrc, dest: $ad, kind: "agent", hash: $ah, tier: "strong", model: "opus"}]
    | .settings += [{path: ["env", $e], value: $v, file: "settings.json"},
                    {path: ["permissions", "deny"], item: $d, file: "settings.json"},
                    {path: ["hooks", "PreToolUse"], item: {matcher: $mt, hooks: [{type: "command", command: $c, timeout: $to}]}, file: "settings.json"}]
    | .file_hashes["settings.json"] = $sh' \
    --arg v "$priv" --arg ls "$priv/skills/pnotes" --arg ld "$link" --arg lh "$(tree_hash "$priv/skills/pnotes")" \
    --arg rd "$rules" --arg rh "$(file_hash "$rules")" \
    --arg asrc "$priv/agents/pagent.md" --arg ad "$agent" --arg ah "$(file_hash "$agent")" \
    --arg e "$OLD_ENV" --arg d "$OLD_DENY" --arg mt "$OLD_HOOK_MATCHER" --arg c "$hookcmd" --argjson to "$OLD_HOOK_TIMEOUT" --arg sh "$(file_hash "$s")"
}
assert_dropped() {   # LABEL: the profile in $prof holds nothing of the layer
  local label="$1"
  [ "$(jq -r 'has("private")' "$m")" = false ] || { echo "  $label: the manifest still has a private key"; fails=$((fails+1)); }
  { [ ! -e "$prof/skills/pnotes" ] && [ ! -L "$prof/skills/pnotes" ]; } || { echo "  $label: skills/pnotes is still there"; fails=$((fails+1)); }
  [ ! -e "$prof/agents/pagent.md" ] || { echo "  $label: agents/pagent.md is still there"; fails=$((fails+1)); }
  hasnt "$prof/AGENTS.md" "$OLD_RULE" "$label"
  hasnt "$prof/AGENTS.md" "$priv/index.md" "$label"
  [ "$(jq -r --arg e "$OLD_ENV" '.env | has($e)' "$s")" = false ] || { echo "  $label: settings env still has $OLD_ENV"; fails=$((fails+1)); }
  hasnt "$s" "$OLD_DENY" "$label"
  hasnt "$s" "$OLD_HOOK" "$label"
  hasnt "$m" "$priv" "$label"
  hasnt "$m" "$OLD_HOOK" "$label"
  jq -e --arg b "$brain" '.brain == $b' "$m" >/dev/null || { echo "  $label: the manifest lost the brain"; fails=$((fails+1)); }
  [ "$(jq -r '.env.BRAIN_DIR' "$s")" = "$brain" ] || { echo "  $label: BRAIN_DIR lost"; fails=$((fails+1)); }
  [ "$(readlink "$prof/skills/notes")" = "$brain/skills/notes" ] || { echo "  $label: the brain skill link is gone"; fails=$((fails+1)); }
}

# --- 1. the options are gone ---------------------------------------------------------------------------------
newprof opts
for flag in "--private $priv" "--no-private"; do
  # shellcheck disable=SC2086  # the flag and its value are two words
  out="$(inst --brain "$brain" $flag)"; rc=$?
  check "install $flag" "$EXIT_USAGE" "$rc"
  contains "install $flag: unknown option named" "unknown argument ${flag%% *}" "$out"
  contains "install $flag: usage printed" "--brain" "$out"
  ! grep -qi -- "$USAGE_WORD_PATTERN" <<<"$(sed '/unknown argument/d' <<<"$out")" || { echo "  install $flag: the usage text names the private layer"; fails=$((fails+1)); }
  [ ! -e "$m" ] || { echo "  install $flag wrote a manifest"; fails=$((fails+1)); }
done
out="$("$src/kit/bin/install" --help 2>&1)"; check "install --help" "$EXIT_USAGE" $?
! grep -qi -- "$USAGE_WORD_PATTERN" <<<"$out" || { echo "  install --help names the private layer"; fails=$((fails+1)); }
! grep -qE -e "$OLD_ENV|$OLD_MARKER" "$src/kit/bin/install" || { echo "  kit/bin/install still names the old variable or marker"; fails=$((fails+1)); }
# the leading comment block (header and usage notes) must not name the layer; the one notice line may
header="$(awk 'NR == 1 && /^#!/ {next} /^#/ {print; next} {exit}' "$src/kit/bin/install")"
! grep -qi -- "private layer" <<<"$header" || { echo "  the header comment of kit/bin/install names the private layer"; fails=$((fails+1)); }

# --- 2. an older manifest with a private key ------------------------------------------------------------------
make_legacy older
grep -q "$OLD_HOOK" "$s" || { echo "  fixture: the private-layer hook entry was not set up"; fails=$((fails+1)); }
out="$(inst)"; rc=$?; check "install over an older private install" 0 "$rc"
contains "notice line" "${NOTICE_PREFIX}${priv}${NOTICE_SUFFIX}" "$out"
[ "$(grep -c "^$NOTICE_PREFIX" <<<"$out")" = 1 ] || { echo "  the notice is not exactly one line"; fails=$((fails+1)); }
assert_dropped "older install"
out="$(inst)"; rc=$?; check "rerun" 0 "$rc"
lacks "rerun: no second notice" "the private layer is gone" "$out"
contains "rerun changes nothing" "nothing to change" "$out"

# the layer's folder gone from disk (the owner moved its files into the brain): a bare install still drops it
make_legacy gone
mv "$priv" "$tmp/private-moved"
out="$(inst)"; rc=$?; check "install with the layer's folder gone" 0 "$rc"
contains "notice line, folder gone" "${NOTICE_PREFIX}${priv}${NOTICE_SUFFIX}" "$out"
assert_dropped "folder gone"
mv "$tmp/private-moved" "$priv"

# a profile that never had a layer gets no notice
newprof never
out="$(inst --brain "$brain" --no-projects)"; check "install without a layer" 0 $?
lacks "no notice without a layer" "the private layer is gone" "$out"

# --- 3. no variable, no marker --------------------------------------------------------------------------------
rm -f "${priv:?}/${OLD_MARKER:?}"
newprof clean
out="$(inst --brain "$brain" --no-projects)"; check "fresh brain install" 0 $?
[ "$(jq -r --arg e "$OLD_ENV" '.env | has($e)' "$s")" = false ] || { echo "  fresh install wrote $OLD_ENV"; fails=$((fails+1)); }
hasnt "$m" "$OLD_ENV" "fresh manifest"
[ ! -e "$brain/$OLD_MARKER" ] && [ ! -e "$priv/$OLD_MARKER" ] || { echo "  fresh install wrote a $OLD_MARKER marker"; fails=$((fails+1)); }
make_legacy marker
out="$(inst)"; check "install drops the layer" 0 $?
[ "$(jq -r --arg e "$OLD_ENV" '.env | has($e)' "$s")" = false ] || { echo "  the update kept $OLD_ENV"; fails=$((fails+1)); }
[ ! -e "$priv/$OLD_MARKER" ] || { echo "  the update wrote a $OLD_MARKER marker"; fails=$((fails+1)); }

# --- 4. the hook entry -----------------------------------------------------------------------------------------
[ ! -e "$src/kit/hooks/private-layer" ] || { echo "  kit/hooks/private-layer still exists"; fails=$((fails+1)); }
[ ! -e "$src/kit/settings/claude/private-layer.json" ] || { echo "  kit/settings/claude/private-layer.json still exists"; fails=$((fails+1)); }
hasnt "$tmp/profile-clean/settings.json" "$OLD_HOOK" "fresh settings.json"
hasnt "$tmp/profile-clean/.agent-kit/manifest.json" "$OLD_HOOK" "fresh manifest"
# an entry no manifest owns (a lost manifest, an older profile) goes too, and the owner's own hooks stay
newprof unowned
echo '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo owner-hook"}]}]}}' >"$s"
edit_json "$s" '.hooks.PreToolUse += [{matcher: $mt, hooks: [{type: "command", command: $c, timeout: $to}]}]' \
  --arg mt "$OLD_HOOK_MATCHER" --arg c "bash $tmp/old-kit/$OLD_HOOK" --argjson to "$OLD_HOOK_TIMEOUT"
out="$(inst --no-brain --no-projects)"; check "install over an unowned private-layer entry" 0 $?
hasnt "$s" "$OLD_HOOK" "unowned entry"
[ "$(jq -r '[.hooks.PreToolUse[].hooks[].command] | index("echo owner-hook") != null' "$s")" = true ] || { echo "  the owner's own hook was lost"; fails=$((fails+1)); }
grep -q 'hooks/round-limit/run.sh' "$s" || { echo "  other kit hooks are missing"; fails=$((fails+1)); }

# --- 5. a retired hook the manifest owns leaves no stale line ------------------------------------------------
# An owned entry is dropped from the "had" list, so install must not report it as edited ("left alone"), and the
# plan line must name only the hook path that was really removed.
make_legacy owned
out="$(inst)"; check "install over an owned private-layer hook" 0 $?
lacks "owned private-layer hook: no left-alone line" "$LEFT_ALONE" "$out"
retired_line="$(grep -F -- "$RETIRED_LINE_PREFIX" <<<"$out")"
contains "owned private-layer hook: removal line names the hook" "$OLD_HOOK" "$retired_line"
lacks "owned private-layer hook: removal line names no other hook" "$OLD_FLOW_HOOK" "$retired_line"
hasnt "$s" "$OLD_HOOK" "owned entry"

newprof flowgate
out="$(inst --brain "$brain" --no-projects)"; check "flow-gate: base install" 0 $?
flowcmd="bash $tmp/old-kit/$OLD_FLOW_HOOK"
edit_json "$s" '.hooks.PreToolUse += [$e]' --argjson e "{\"matcher\":\"Bash\",\"hooks\":[{\"type\":\"command\",\"command\":\"$flowcmd\"}]}"
edit_json "$m" '.settings += [{path: ["hooks", "PreToolUse"], item: $e, file: "settings.json"}] | .file_hashes["settings.json"] = $sh' \
  --argjson e "{\"matcher\":\"Bash\",\"hooks\":[{\"type\":\"command\",\"command\":\"$flowcmd\"}]}" --arg sh "$(file_hash "$s")"
out="$(inst)"; check "install over an owned flow-gate hook" 0 $?
lacks "owned flow-gate hook: no left-alone line" "$LEFT_ALONE" "$out"
retired_line="$(grep -F -- "$RETIRED_LINE_PREFIX" <<<"$out")"
contains "owned flow-gate hook: removal line names the hook" "$OLD_FLOW_HOOK" "$retired_line"
lacks "owned flow-gate hook: removal line names no other hook" "$OLD_HOOK" "$retired_line"
hasnt "$s" "$OLD_FLOW_HOOK" "owned flow-gate entry"

exit "$fails"
