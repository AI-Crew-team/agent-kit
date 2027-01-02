#!/usr/bin/env bash
# install --target antigravity puts the guard in T3 Code's Antigravity folders too. T3 Code runs
# `agy acp --gemini-dir <T3HOME>/<state>/providers/antigravity/<hash>`, and agy reads <that folder>/config/hooks.json,
# not ~/.gemini/config/hooks.json. Fake kit and a fake HOME under mktemp; never a real ~/.gemini or ~/.t3.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_CONFLICT=1 EXIT_USAGE=2
readonly TARGET=antigravity
readonly HASH_LEN=64 SHORT_LEN=63 LONG_LEN=65
readonly STATE_USER=userdata STATE_DEV=dev
readonly GUARD=agent-kit-guard GUARD_RUN=hooks/command-guard/run.sh
readonly PROBE_COMMAND='gh pr merge 1 --repo agent-kit-guard-probe'
readonly PROBE_WAIT_MS=3000
readonly FOREIGN='{"theirs-t3": {"PreToolUse": [{"matcher": "run_command", "hooks": [{"type": "command", "command": "true"}]}]}}'
readonly HOME_FOREIGN='{"theirs-home": {"PreToolUse": [{"matcher": "run_command", "hooks": [{"type": "command", "command": "true"}]}]}}'
readonly NEW_HASH_CHAR=7 MODE_OPEN=644 HOOK_TIMEOUT=30
readonly EMPTY_OBJECT='{}'
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
# Before anything runs: no real folder may be reached.
export HOME="$tmp/user"; unset T3CODE_HOME; mkdir -p "$HOME"
kit="$tmp/kit"
mkdir -p "$kit/bin" "$kit/rules" "$kit/skills" "$kit/agents" "$kit/docs" "$kit/settings/claude" "$kit/hooks"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$src/kit/models.json" "$kit/"
echo '# global rules' >"$kit/rules/AGENTS.global.md"; echo doc >"$kit/docs/note.txt"
printf -- "---\nname: reviewer\ndescription: Reviews.\ntier: light\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n---\nReview.\n" >"$kit/agents/reviewer.md"
cp "$src/kit/settings/claude/deny.json" "$kit/settings/claude/"; cp -R "$src/kit/settings/antigravity" "$kit/settings/"
for h in command-guard agy-guard merge-word push-guard kill-guard check-guard bg-job temp-rm spec-guard; do cp -R "$src/kit/hooks/$h" "$kit/hooks/"; done
# doctor runs every hook's test.sh; the real ones have their own suite
for t in "$kit"/hooks/*/test.sh; do echo 'exit 0' >"$t"; done

# --- helpers -------------------------------------------------------------------------------------------------------
hash_of() { printf "%0${HASH_LEN}d" 0 | tr 0 "$1"; }   # hash_of CHAR: a 64-character folder name
world() {   # world NAME: a new empty HOME with an empty Gemini home, no T3CODE_HOME
  rm -rf "$tmp/w"; mkdir -p "$tmp/w/user"
  export HOME="$tmp/w/user"; unset T3CODE_HOME
  home="$HOME/.gemini"; mkdir -p "$home"; t3="$HOME/.t3"; manifest="$home/.agent-kit/manifest.json"
}
t3dir() { echo "$t3/$1/providers/antigravity/$2"; }   # t3dir STATE HASH
mk_t3() {   # mk_t3 STATE HASH: a folder agy has used, with config/
  mkdir -p "$(t3dir "$1" "$2")/config"
}
ag() { "$kit/bin/install" --target "$TARGET" --profile "$home" "$@" 2>&1; }
doc() { "$kit/bin/doctor" --profile "$home" 2>&1; }
canon() { jq -S . "$1" 2>/dev/null; }
tree_sum() { (cd "$1" 2>/dev/null && find . -print | LC_ALL=C sort | while IFS= read -r p; do
  if [ -L "$p" ]; then echo "L $p -> $(readlink "$p")"; elif [ -d "$p" ]; then echo "D $p"; else echo "F $p $(shasum "$p" | cut -d' ' -f1)"; fi; done); }
home_sum() { (cd "$home" && find . -path ./.agent-kit -prune -o -print | LC_ALL=C sort); }
guard_count() {   # guard_count FILE: entries under agent-kit-guard whose command runs the guard
  jq --arg r "$GUARD_RUN" '[(.[$ENV.GUARD_NAME].PreToolUse // [])[] | .hooks[]? | select(.command | contains($r))] | length' "$1" 2>/dev/null
}
export GUARD_NAME="$GUARD"
has_guard() { [ "$(guard_count "$1")" = 1 ] && jq -e --arg run "$kit/$GUARD_RUN" '.[$ENV.GUARD_NAME] | .enabled != false and any(.PreToolUse[]?; .matcher == "*" and any(.hooks[]?; .command | contains($run)))' "$1" >/dev/null 2>&1; }
expect() {   # expect LABEL: the next command must succeed
  local label="$1"; shift
  "$@" || { echo "  $label"; fails=$((fails+1)); }
}
line_with() { grep -F -- "$1" <<<"$3" | grep -qF -- "$2"; }   # line_with PATH WORD OUTPUT: one line has both
manifest_has_setting() { jq -e --arg p "$1" 'any(.settings[]?; .file == $p)' "$manifest" >/dev/null 2>&1; }
manifest_has_hash() { jq -e --arg p "$1" '.file_hashes | has($p)' "$manifest" >/dev/null 2>&1; }

# --- 1, 3, 5, 8: two folders at once, one under dev, existing hooks kept, rerun, dry run --------------------------------
world main
a="$(hash_of a)"; b="$(hash_of b)"; c="$(hash_of c)"; d="$(hash_of d)"; e="$(hash_of e)"
f1="$(t3dir $STATE_USER "$a")"; f2="$(t3dir $STATE_USER "$b")"; f3="$(t3dir $STATE_DEV "$c")"; f4="$(t3dir $STATE_USER "$d")"; f5="$(t3dir $STATE_USER "$e")"
mk_t3 $STATE_USER "$a"; mk_t3 $STATE_USER "$b"; mk_t3 $STATE_DEV "$c"; mk_t3 $STATE_USER "$d"
mkdir -p "$f5"   # no config/ yet: agy has not run there
echo "$FOREIGN" >"$f1/config/hooks.json"; : >"$f2/config/hooks.json"; printf ' \n\n' >"$f3/config/hooks.json"   # f4 has no file
# Names that are not 64 lowercase hex characters are ignored, even with a config/ folder.
bad_names=("A$(printf "%0${SHORT_LEN}d" 0 | tr 0 "$NEW_HASH_CHAR")" "$(printf "%0${SHORT_LEN}d" 0 | tr 0 a)" "$(printf "%0${LONG_LEN}d" 0 | tr 0 a)" "$(printf "%0${HASH_LEN}d" 0 | tr 0 g)")
for n in "${bad_names[@]}"; do mk_t3 $STATE_USER "$n"; done
mkdir -p "$home/config"; echo "$HOME_FOREIGN" >"$home/config/hooks.json"
t3_before="$(tree_sum "$t3")"; home_before="$(home_sum)"
original_f1="$(canon "$f1/config/hooks.json")"; original_home_hooks="$(canon "$home/config/hooks.json")"

out="$(ag --dry-run)"; check "dry run" 0 $?
[ "$t3_before" = "$(tree_sum "$t3")" ] || { echo "  dry run changed a T3 folder"; fails=$((fails+1)); }
[ "$home_before" = "$(home_sum)" ] && [ "$original_home_hooks" = "$(canon "$home/config/hooks.json")" ] || { echo "  dry run changed the home"; fails=$((fails+1)); }
for f in "$f1" "$f2" "$f3" "$f4"; do contains "dry run lists $f" "$f/config/hooks.json" "$out"; done

out="$(ag)"; check "install" 0 $?
for f in "$f1" "$f2" "$f3" "$f4"; do
  expect "$f/config/hooks.json lacks the guard, or has it twice, or it is not enabled for this kit" has_guard "$f/config/hooks.json"
  manifest_has_setting "$f/config/hooks.json" || { echo "  manifest .settings lacks $f/config/hooks.json"; fails=$((fails+1)); }
  manifest_has_hash "$f/config/hooks.json" || { echo "  manifest .file_hashes lacks $f/config/hooks.json"; fails=$((fails+1)); }
done
expect "home hooks.json lacks the guard" has_guard "$home/config/hooks.json"
jq -e 'any(.settings[]?; .file == "config/hooks.json") and (.file_hashes | has("config/hooks.json"))' "$manifest" >/dev/null || { echo "  home file not recorded by its relative name"; fails=$((fails+1)); }
[ "$(jq -S '.["theirs-t3"]' "$f1/config/hooks.json")" = "$(jq -S '.["theirs-t3"]' <<<"$original_f1")" ] || { echo "  the foreign hook in a T3 file changed"; fails=$((fails+1)); }
jq -e 'has("theirs-home")' "$home/config/hooks.json" >/dev/null || { echo "  the home's foreign hook was lost"; fails=$((fails+1)); }
grep -rqF 'theirs-t3' "$home/.agent-kit/backups" 2>/dev/null || { echo "  no backup of the T3 file under $home/.agent-kit/backups"; fails=$((fails+1)); }
line_with "·" "text generation" "$out" || { echo "  no · line about text generation"; fails=$((fails+1)); }
# the skipped folder
[ ! -e "$f5/config" ] || { echo "  install created config/ in a T3 folder"; fails=$((fails+1)); }
[ "$(grep -F -- "$f5" <<<"$out" | grep -c '·')" = 1 ] || { echo "  expected one · line for the folder without config/"; fails=$((fails+1)); }
line_with "$f5" "session" "$out" && line_with "$f5" "install" "$out" || { echo "  the skip line for $f5 does not say to start a session and rerun install"; fails=$((fails+1)); }
for n in "${bad_names[@]}"; do
  [ ! -e "$t3/$STATE_USER/providers/antigravity/$n/config/hooks.json" ] || { echo "  wrote into an ignored folder $n"; fails=$((fails+1)); }
  lacks "ignored folder $n" "/$n/" "$out"; lacks "ignored folder $n" "/$n:" "$out"
done
# The installed command really refuses a merge, fed agy's payload.
guard="$(jq -r --arg g "$GUARD" '.[$g].PreToolUse[] | select(.matcher == "*") | .hooks[].command' "$f1/config/hooks.json" 2>/dev/null)"
payload="$(jq -nc --arg c "$PROBE_COMMAND" --arg t "$tmp" --argjson w "$PROBE_WAIT_MS" '{toolCall: {name: "run_command", args: {CommandLine: $c, WaitMsBeforeAsync: $w, toolSummary: "x"}}, cwd: $t}')"
contains "the guard in the T3 file runs this kit's adapter" "$kit/$GUARD_RUN" "$guard"
got="$(sh -c "$guard" <<<"$payload" 2>&1)"; contains "the installed T3 guard denies a merge" '"decision":"deny"' "$got"

# rerun changes nothing
t3_before="$(tree_sum "$t3")"; home_before="$(home_sum)"
out="$(ag)"; check "rerun" 0 $?; contains "rerun no-op" "nothing to change" "$out"
[ "$t3_before" = "$(tree_sum "$t3")" ] && [ "$home_before" = "$(home_sum)" ] || { echo "  rerun changed something"; fails=$((fails+1)); }

# --- 10: doctor ---------------------------------------------------------------------------------------------------
out="$(doc)"
for f in "$f1" "$f2" "$f3" "$f4"; do
  grep -F -- "$f" <<<"$out" | grep -q '^  ok' || { echo "  doctor: no ok line for $f"; fails=$((fails+1)); }
done
lacks "doctor: settings entries read absolute names right" "kit entry removed or changed" "$out"
contains "doctor: settings entries" "settings entries present" "$out"
# a folder T3 made after the install is caught
g="$(hash_of f)"; fg="$(t3dir $STATE_USER "$g")"; mk_t3 $STATE_USER "$g"
out="$(doc)"
grep -F -- "$fg" <<<"$out" | grep '^  FAIL' | grep -qF 'install' || { echo "  doctor: a new T3 folder with config/ is not a FAIL that says rerun install"; fails=$((fails+1)); }
# one made after the install without config/
h="$(hash_of 1)"; fh="$(t3dir $STATE_USER "$h")"; mkdir -p "$fh"
out="$(doc)"
grep -F -- "$fh" <<<"$out" | grep '^  warn' | grep -F 'session' | grep -qF 'install' || { echo "  doctor: a T3 folder without config/ is not a warn that says start a session and rerun install"; fails=$((fails+1)); }
rmdir "$fh"
# registered but disabled, or by another kit
cp "$f1/config/hooks.json" "$tmp/f1.bak"
jq --arg g "$GUARD" '.[$g].enabled = false' "$tmp/f1.bak" >"$f1/config/hooks.json"
out="$(doc)"; grep -F -- "$f1" <<<"$out" | grep -q '^  FAIL' || { echo "  doctor: a disabled guard in a T3 file is not a FAIL"; fails=$((fails+1)); }
jq --arg g "$GUARD" '.[$g].PreToolUse[0].hooks[0].command = "bash /elsewhere/hooks/command-guard/run.sh antigravity"' "$tmp/f1.bak" >"$f1/config/hooks.json"
out="$(doc)"; grep -F -- "$f1" <<<"$out" | grep -q '^  FAIL' || { echo "  doctor: another kit's guard in a T3 file is not a FAIL"; fails=$((fails+1)); }
jq --arg g "$GUARD" 'del(.[$g])' "$tmp/f1.bak" >"$f1/config/hooks.json"
out="$(doc)"; grep -F -- "$f1" <<<"$out" | grep -q '^  FAIL' || { echo "  doctor: a T3 file without the guard is not a FAIL"; fails=$((fails+1)); }
cp "$tmp/f1.bak" "$f1/config/hooks.json"
rm -rf "$fg"

# --- 6: uninstall -------------------------------------------------------------------------------------------------
rm -rf "$f2"                           # a recorded folder that has gone
rm "$f3/config/hooks.json"             # a recorded folder whose file has gone
i="$(hash_of $NEW_HASH_CHAR)"; fi_="$(t3dir $STATE_USER "$i")"; mk_t3 $STATE_USER "$i"; echo '{"mine": 1}' >"$fi_/config/hooks.json"   # a new folder, never installed
out="$(doc)"; lacks "doctor: a recorded folder that is gone is no warning" "$f2" "$out"
mine_before="$(canon "$fi_/config/hooks.json")"
out="$(ag --uninstall)"; check "uninstall" 0 $?
[ ! -e "$f2" ] || { echo "  uninstall recreated a T3 folder that had gone"; fails=$((fails+1)); }
[ ! -e "$f3/config/hooks.json" ] || { echo "  uninstall recreated a T3 file that had gone"; fails=$((fails+1)); }
[ "$original_f1" = "$(canon "$f1/config/hooks.json")" ] || { echo "  the T3 file with a foreign hook differs after uninstall"; fails=$((fails+1)); }
[ "$EMPTY_OBJECT" = "$(jq -c . "$f4/config/hooks.json" 2>/dev/null)" ] || { echo "  a T3 file the install created is not {} after uninstall"; fails=$((fails+1)); }
[ "$mine_before" = "$(canon "$fi_/config/hooks.json")" ] || { echo "  uninstall changed a T3 file that never had the guard"; fails=$((fails+1)); }
[ ! -e "$f5/config" ] || { echo "  uninstall created config/"; fails=$((fails+1)); }
[ ! -e "$home/.agent-kit/manifest.json" ] || { echo "  manifest left after uninstall"; fails=$((fails+1)); }

# --- 6, 8: a file the install blanked comes back as {} ------------------------------------------------------------
world blank
a="$(hash_of a)"; b="$(hash_of b)"; f1="$(t3dir $STATE_USER "$a")"; f2="$(t3dir $STATE_USER "$b")"
mk_t3 $STATE_USER "$a"; mk_t3 $STATE_USER "$b"; : >"$f1/config/hooks.json"; printf '   \n' >"$f2/config/hooks.json"
out="$(ag)"; check "blank files install" 0 $?
expect "0 byte file has no guard" has_guard "$f1/config/hooks.json"
expect "blank file has no guard" has_guard "$f2/config/hooks.json"
out="$(ag --uninstall)"; check "blank files uninstall" 0 $?
for f in "$f1" "$f2"; do [ "$EMPTY_OBJECT" = "$(jq -c . "$f/config/hooks.json" 2>/dev/null)" ] || { echo "  $f is not {} after uninstall"; fails=$((fails+1)); }; done

# --- 3: no T3 folder, no T3 Code ----------------------------------------------------------------------------------
world none
out="$(ag)"; check "no T3 install" 0 $?
lacks "no T3: no text generation line" "text generation" "$out"
lacks "no T3: no output about T3 Code" "T3" "$out"
lacks "no T3: nothing about .t3" ".t3" "$out"
[ ! -e "$HOME/.t3" ] || { echo "  install created T3HOME"; fails=$((fails+1)); }
out="$(doc)"; lacks "no T3: doctor says nothing about T3" ".t3" "$out"
out="$(ag --uninstall)"; check "no T3 uninstall" 0 $?
world partial
mkdir -p "$t3/$STATE_USER"
out="$(ag)"; check "T3 home with no providers" 0 $?
[ ! -e "$t3/$STATE_USER/providers" ] && [ ! -e "$t3/$STATE_DEV" ] || { echo "  install created folders inside T3HOME"; fails=$((fails+1)); }
world nohash
mkdir -p "$t3/$STATE_USER/providers/antigravity"
out="$(ag)"; check "providers folder with no hash folder" 0 $?
[ -z "$(ls -A "$t3/$STATE_USER/providers/antigravity")" ] || { echo "  install created a hash folder"; fails=$((fails+1)); }
world nohome
export T3CODE_HOME="$tmp/never-made"
out="$(ag)"; check "T3CODE_HOME that does not exist" 0 $?
[ ! -e "$T3CODE_HOME" ] || { echo "  install created T3CODE_HOME"; fails=$((fails+1)); }
unset T3CODE_HOME

# --- 4: T3CODE_HOME with a space, empty T3CODE_HOME, T3CODE_HOME beating ~/.t3 ---------------------------------------
world space
export T3CODE_HOME="$tmp/t3 home with space"
a="$(hash_of a)"; t3="$T3CODE_HOME"; f1="$(t3dir $STATE_USER "$a")"; mk_t3 $STATE_USER "$a"
other="$HOME/.t3/$STATE_USER/providers/antigravity/$(hash_of b)"; mkdir -p "$other/config"
out="$(ag)"; check "install with a space in T3CODE_HOME" 0 $?
expect "no guard under a path with a space" has_guard "$f1/config/hooks.json"
[ ! -e "$other/config/hooks.json" ] || { echo "  wrote under ~/.t3 though T3CODE_HOME is set"; fails=$((fails+1)); }
manifest_has_setting "$f1/config/hooks.json" || { echo "  manifest does not record the path with a space"; fails=$((fails+1)); }
out="$(doc)"; grep -F -- "$f1" <<<"$out" | grep -q '^  ok' || { echo "  doctor: no ok line for a path with a space"; fails=$((fails+1)); }
lacks "doctor: absolute name with a space" "kit entry removed or changed" "$out"
out="$(ag --uninstall)"; check "uninstall with a space" 0 $?
[ "$EMPTY_OBJECT" = "$(jq -c . "$f1/config/hooks.json" 2>/dev/null)" ] || { echo "  file with a space in its path is not {} after uninstall"; fails=$((fails+1)); }
export T3CODE_HOME=""
t3="$HOME/.t3"; f1="$(t3dir $STATE_USER "$a")"; mk_t3 $STATE_USER "$a"
out="$(ag)"; check "install with T3CODE_HOME empty" 0 $?
expect "an empty T3CODE_HOME did not fall back to ~/.t3" has_guard "$f1/config/hooks.json"
# A recorded file stays the kit's when a later run looks in another T3CODE_HOME.
export T3CODE_HOME="$tmp/another-t3"
out="$(ag)"; check "install with another T3CODE_HOME" 0 $?
manifest_has_setting "$f1/config/hooks.json" || { echo "  a run with another T3CODE_HOME forgot a recorded T3 file"; fails=$((fails+1)); }
out="$(ag --uninstall)"; check "uninstall with another T3CODE_HOME" 0 $?
[ "$EMPTY_OBJECT" = "$(jq -c . "$f1/config/hooks.json")" ] || { echo "  uninstall with another T3CODE_HOME left the guard in a recorded file"; fails=$((fails+1)); }
unset T3CODE_HOME

# --- 2: a throwaway home leaves T3 untouched ----------------------------------------------------------------------
world throwaway
a="$(hash_of a)"; f1="$(t3dir $STATE_USER "$a")"; mk_t3 $STATE_USER "$a"; echo "$FOREIGN" >"$f1/config/hooks.json"
t3_before="$(tree_sum "$t3")"
throw="$tmp/throwaway-home"; mkdir -p "$throw"
out="$("$kit/bin/install" --target "$TARGET" --profile "$throw" 2>&1)"; check "throwaway install" 0 $?
[ "$t3_before" = "$(tree_sum "$t3")" ] || { echo "  a throwaway home install changed T3"; fails=$((fails+1)); }
lacks "throwaway: no text generation line" "text generation" "$out"
lacks "throwaway: T3 folder not planned" "$f1" "$out"
expect "throwaway home has no guard" has_guard "$throw/config/hooks.json"
out="$("$kit/bin/doctor" --profile "$throw" 2>&1)"; lacks "throwaway: doctor does not check T3" "$f1" "$out"
out="$("$kit/bin/install" --target "$TARGET" --profile "$throw" --uninstall 2>&1)"; check "throwaway uninstall" 0 $?
[ "$t3_before" = "$(tree_sum "$t3")" ] || { echo "  a throwaway home uninstall changed T3"; fails=$((fails+1)); }
# an unreadable T3 file is never read for a throwaway home
chmod 000 "$f1/config/hooks.json"
out="$("$kit/bin/install" --target "$TARGET" --profile "$throw" 2>&1)"; check "throwaway install, unreadable T3 file" 0 $?
chmod "$MODE_OPEN" "$f1/config/hooks.json"
# a different path for the same folder counts as the home
ln -s "$home" "$tmp/alias-home"
out="$("$kit/bin/install" --target "$TARGET" --profile "$tmp/alias-home" 2>&1)"; check "install through a link to the home" 0 $?
expect "a link to \$HOME/.gemini did not count as the home" has_guard "$f1/config/hooks.json"

# --- 7: an unrecorded guard of an old release is replaced, not doubled --------------------------------------------
world rollback
a="$(hash_of a)"; f1="$(t3dir $STATE_USER "$a")"; mk_t3 $STATE_USER "$a"
jq -n --argjson f "$FOREIGN" --argjson to "$HOOK_TIMEOUT" --arg g "$GUARD" '$f + {($g): {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: "bash /old/release/hooks/agy-guard/run.sh", timeout: $to}]}]}}' >"$f1/config/hooks.json"
out="$(ag)"; check "install over an old release's guard" 0 $?
expect "the old guard was doubled or kept" has_guard "$f1/config/hooks.json"
lacks "old release path gone" "/old/release" "$(cat "$f1/config/hooks.json")"
jq -e 'has("theirs-t3")' "$f1/config/hooks.json" >/dev/null || { echo "  the foreign hook was lost"; fails=$((fails+1)); }
# the install forgot it (a rollback to an older release): uninstall still removes it
jq -n --argjson f "$FOREIGN" --argjson to "$HOOK_TIMEOUT" --arg g "$GUARD" '$f + {($g): {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: "bash /older/release/hooks/agy-guard/run.sh", timeout: $to}]}]}}' >"$f1/config/hooks.json"
out="$(ag --uninstall)"; check "uninstall of an unrecorded guard" 0 $?
[ "$(guard_count "$f1/config/hooks.json")" = 0 ] && ! jq -e --arg g "$GUARD" 'has($g)' "$f1/config/hooks.json" >/dev/null || { echo "  uninstall left an old release's guard"; fails=$((fails+1)); }
jq -e 'has("theirs-t3")' "$f1/config/hooks.json" >/dev/null || { echo "  uninstall removed the foreign hook"; fails=$((fails+1)); }
# a guard of an old release in a folder with no manifest at all: install replaces it
world rollback2
a="$(hash_of a)"; f1="$(t3dir $STATE_USER "$a")"; mk_t3 $STATE_USER "$a"
jq -n --argjson to "$HOOK_TIMEOUT" --arg g "$GUARD" '{($g): {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: "bash /old/release/hooks/agy-guard/run.sh", timeout: $to}]}]}}' >"$f1/config/hooks.json"
out="$(ag)"; check "first install over an old guard" 0 $?
expect "first install doubled the old guard" has_guard "$f1/config/hooks.json"

# The same retire step in a T3 folder, and a guard of this kind that shares its group with a hook of the person's: only the
# kit's command goes.
for old in agy-guard command-guard; do
  world "mixed-$old"
  a="$(hash_of a)"; f1="$(t3dir $STATE_USER "$a")"; mk_t3 $STATE_USER "$a"
  # With agy-guard, the person's own member runs it too; with command-guard, no retired hook is in the file.
  beside="also-of-mine"; [ "$old" != agy-guard ] || beside="bash /old/release/hooks/agy-guard/run.sh"
  jq -n --arg c "bash '/old/release/hooks/$old/run.sh'" --arg g "$GUARD" --arg beside "$beside" \
    '{($g): {PreToolUse: [{matcher: "*", hooks: [{type: "command", command: $c}, {type: "command", command: "in-the-kit-group"}]}]},
      mine: {Stop: [{type: "command", command: $beside}, {type: "command", command: "stop-of-mine"}]}}' >"$f1/config/hooks.json"
  want="$(jq -c '.mine.Stop | map(select(.command | contains("agy-guard") | not))' "$f1/config/hooks.json")"
  out="$(ag)"; check "install over a mixed T3 file ($old)" 0 $?
  if [ "$old" = agy-guard ]; then contains "names the retired hook it took out" "hooks/agy-guard/run.sh (retired hooks)" "$out"
  else lacks "no retired hook was taken out" "(retired hooks)" "$out"; fi
  jq -e --argjson want "$want" 'any(.. | objects | .command?; . == "in-the-kit-group") and .mine.Stop == $want' "$f1/config/hooks.json" >/dev/null ||
    { echo "  the person's hooks in a T3 file were lost ($old):"; sed 's/^/    /' "$f1/config/hooks.json"; fails=$((fails+1)); }
done

# --- 9: links -----------------------------------------------------------------------------------------------------
world links
mkdir -p "$home/config"; echo "$HOME_FOREIGN" >"$home/config/hooks.json"
a="$(hash_of a)"; b="$(hash_of b)"; c="$(hash_of c)"
f1="$(t3dir $STATE_USER "$a")"; f2="$(t3dir $STATE_USER "$b")"; f3="$(t3dir $STATE_USER "$c")"
mkdir -p "$f1"; ln -s "$home/config" "$f1/config"                              # config/ is the home's own
mk_t3 $STATE_USER "$b"; ln -s "$home/config/hooks.json" "$f2/config/hooks.json"  # hooks.json is the home's own
mk_t3 $STATE_USER "$c"; echo '{"x": 1}' >"$tmp/other-hooks.json"; ln -s "$tmp/other-hooks.json" "$f3/config/hooks.json"
out="$(ag)"; check "install with links" 0 $?
expect "the home hooks.json lacks the guard, or has it twice" has_guard "$home/config/hooks.json"
[ "$(readlink "$f1/config")" = "$home/config" ] || { echo "  config/ link replaced"; fails=$((fails+1)); }
[ "$(readlink "$f2/config/hooks.json")" = "$home/config/hooks.json" ] || { echo "  hooks.json link to the home replaced"; fails=$((fails+1)); }
[ "$(readlink "$f3/config/hooks.json")" = "$tmp/other-hooks.json" ] || { echo "  hooks.json link elsewhere replaced"; fails=$((fails+1)); }
[ "$(jq -c . "$tmp/other-hooks.json")" = '{"x":1}' ] || { echo "  the file behind another link was written"; fails=$((fails+1)); }
[ "$(grep -F -- "$f3" <<<"$out" | grep -c '^  ?')" = 1 ] || { echo "  expected one ? line for the hooks.json that is another link"; fails=$((fails+1)); }
for f in "$f1" "$f2"; do
  ! manifest_has_setting "$f/config/hooks.json" || { echo "  manifest records a link into the home: $f"; fails=$((fails+1)); }
  lacks "linked folder $f skipped quietly" "$f" "$out"
done
out="$(ag --uninstall)"; check "uninstall with links" 0 $?
[ "$(jq -c . "$tmp/other-hooks.json")" = '{"x":1}' ] || { echo "  uninstall wrote the file behind another link"; fails=$((fails+1)); }
[ -L "$f3/config/hooks.json" ] || { echo "  uninstall replaced a link"; fails=$((fails+1)); }

# --- 1: a conflict or a refusal in a T3 file stops the whole run --------------------------------------------------
world conflict
a="$(hash_of a)"; b="$(hash_of b)"; f1="$(t3dir $STATE_USER "$a")"; f2="$(t3dir $STATE_USER "$b")"
mk_t3 $STATE_USER "$a"; mk_t3 $STATE_USER "$b"; echo "$FOREIGN" >"$f1/config/hooks.json"
jq -n --arg g "$GUARD" '{($g): {PreToolUse: "not a list"}}' >"$f2/config/hooks.json"
sum_before="$(tree_sum "$t3")"
out="$(ag)"; check "a conflict in a T3 file" "$EXIT_CONFLICT" $?
contains "the conflict names the file" "$f2" "$out"
[ "$sum_before" = "$(tree_sum "$t3")" ] || { echo "  a conflict still wrote a T3 file"; fails=$((fails+1)); }
[ ! -e "$home/config/hooks.json" ] && [ ! -e "$home/antigravity-cli/settings.json" ] && [ ! -e "$home/.agent-kit/manifest.json" ] || { echo "  a conflict in a T3 file still wrote the home"; fails=$((fails+1)); }
world notobject
a="$(hash_of a)"; b="$(hash_of b)"; f1="$(t3dir $STATE_USER "$a")"; f2="$(t3dir $STATE_USER "$b")"
mk_t3 $STATE_USER "$a"; mk_t3 $STATE_USER "$b"; echo "$FOREIGN" >"$f1/config/hooks.json"; echo '["x"]' >"$f2/config/hooks.json"
sum_before="$(tree_sum "$t3")"
out="$(ag)"; check "a T3 file that is not a JSON object" "$EXIT_USAGE" $?
contains "the refusal names the file" "$f2" "$out"
[ "$sum_before" = "$(tree_sum "$t3")" ] || { echo "  a refusal still wrote a T3 file"; fails=$((fails+1)); }
[ ! -e "$home/config/hooks.json" ] && [ ! -e "$home/.agent-kit/manifest.json" ] || { echo "  a refusal still wrote the home"; fails=$((fails+1)); }

# --- 1: a T3 file or its config/ that changes between plan and write stops the run before any write ---------------
world midrun
a="$(hash_of a)"; f1="$(t3dir $STATE_USER "$a")"; mk_t3 $STATE_USER "$a"; echo "$FOREIGN" >"$f1/config/hooks.json"
out="$(AGENT_KIT_TEST_BEFORE_WRITE="echo ' ' >>'$f1/config/hooks.json'" ag)"; check "a T3 file changed during the run" "$EXIT_CONFLICT" $?
[ "$(guard_count "$f1/config/hooks.json")" = 0 ] && [ ! -e "$home/config/hooks.json" ] || { echo "  a mid-run change of a T3 file still wrote something"; fails=$((fails+1)); }
rm "$f1/config/hooks.json"
out="$(AGENT_KIT_TEST_BEFORE_WRITE="rmdir '$f1/config'" ag)"; check "a T3 config/ removed during the run" "$EXIT_CONFLICT" $?
[ ! -e "$f1/config" ] && [ ! -e "$home/config/hooks.json" ] || { echo "  a config/ removed mid-run was recreated, or the home was written"; fails=$((fails+1)); }

exit "$((fails > 0))"
