#!/usr/bin/env bash
# The scaffold's tracker default and the Lanify tracker choice.
#   scripts/pick.sh tracker CODE_HOST   CODE_HOST is git, github or gitlab (else exit 2, nothing on stdout). Line 1 is the
#     recommended tracker, line 2 is `reason: ...`.
#       lanify   when the profile's Lanify setup is configured: the file ${AGENT_KIT_LANIFY_CONFIG:-$HOME/.config/agent-kit/lanify}
#                has a `url=` line with a value and a `token_item=` line with a value, and that item name is the first word of a
#                line of the file ${AGENT_KIT_SECRETS:-$HOME/.config/agent-kit/secrets.txt} (names only: the Keychain is never
#                asked, a `security` shim on PATH must stay unused). A commented line or a longer name does not count.
#       else     github for the github host, file for git and gitlab (gitlab issues have no adapter).
#     The reason never prints the address.
#   scaffold.sh: the answers field `tracker` accepts `lanify` in new and in adapt mode; --help lists it.
#   references/options.md: a `### Lanify (tracker)` row. SKILL.md step 5 names `scripts/pick.sh tracker`.
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_USAGE=2
readonly WANT_LINES=2
readonly SECURITY_FAIL_EXIT=44
readonly PK_ARGS_SHIFT=2
readonly SKILL_MAX_LINES=100
readonly PREVIEW_PORT=4173
readonly pick="$src/kit/skills/scaffold/scripts/pick.sh"
readonly sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
readonly sk="$src/kit/skills/scaffold"
readonly SW="AGENT_KIT_LANIFY_WRITE=1"   # the switch the Lanify adapter asks of each write
readonly FAKE_URL="http://lanify.demo.example:8080"
readonly ITEM="demo-lanify-token"
readonly SECRET_WORDS=2 TIMEOUT_WORDS=1 MISE_WORDS=2 TIMEOUT_SECS=10   # the words each stubbed wrapper takes before the command
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME/.config/agent-kit" "$tmp/shim" "$tmp/cwd" "$tmp/in"
git config --file "$tmp/gitconfig" user.email t@example.com; git config --file "$tmp/gitconfig" user.name t   # no name is made up on Linux
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR
printf '#!/usr/bin/env bash\necho "$*" >>"%s/security.log"\nexit %s\n' "$tmp" "$SECURITY_FAIL_EXIT" >"$tmp/shim/security"; chmod +x "$tmp/shim/security"
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
matches() { grep -Eq -- "$2" <<<"$3" || { echo "  $1: output does not match '$2'"; fails=$((fails+1)); }; }

# pk CFG SECRETS HOST...: run pick.sh tracker with the two files ("-" = a path that does not exist); sets out, err, rc.
pk() {
  local cfg="$1" sec="$2"; shift "$PK_ARGS_SHIFT"
  [ "$cfg" = "-" ] && cfg="$tmp/no-config"; [ "$sec" = "-" ] && sec="$tmp/no-secrets"
  out="$(env -i PATH="$tmp/shim:$PATH" HOME="$HOME" AGENT_KIT_LANIFY_CONFIG="$cfg" AGENT_KIT_SECRETS="$sec" bash "$pick" tracker "$@" 2>"$tmp/err")"; rc=$?
  err="$(cat "$tmp/err")"
}
full="$tmp/full.cfg"; printf '# made-up values\nurl=%s\nworkspace=demo\nproject=DEM\ntoken_item=%s\n' "$FAKE_URL" "$ITEM" >"$full"
nourl="$tmp/nourl.cfg"; printf 'workspace=demo\nproject=DEM\ntoken_item=%s\n' "$ITEM" >"$nourl"
notoken="$tmp/notoken.cfg"; printf 'url=%s\nworkspace=demo\nproject=DEM\n' "$FAKE_URL" >"$notoken"
emptyurl="$tmp/emptyurl.cfg"; printf 'url=\ntoken_item=%s\n' "$ITEM" >"$emptyurl"
emptyitem="$tmp/emptyitem.cfg"; printf 'url=%s\ntoken_item=\n' "$FAKE_URL" >"$emptyitem"
listed="$tmp/secrets-listed.txt"; printf '# names only\nother-item  something else\n%s  Lanify agent token\n' "$ITEM" >"$listed"
unlisted="$tmp/secrets-unlisted.txt"; printf 'other-item  something else\n' >"$unlisted"
commented="$tmp/secrets-commented.txt"; printf '# %s  not listed, only a comment\n' "$ITEM" >"$commented"
longer="$tmp/secrets-longer.txt"; printf '%s-old  an older item\nx%s  a longer name\n' "$ITEM" "$ITEM" >"$longer"
[ -f "$pick" ] || { echo "  pick.sh: $pick does not exist"; exit 1; }
shape() {   # shape LABEL WANT_FIRST_LINE: two lines, the second is a reason, no address
  is "$1: first line" "$2" "$(head -n 1 <<<"$out")"
  is "$1: two lines" "$WANT_LINES" "$(wc -l <<<"$out" | tr -d ' ')"
  matches "$1: second line is a reason" '^reason: .+' "$(sed -n "${WANT_LINES}p" <<<"$out")"
  [[ "$out" != *"$FAKE_URL"* ]] || { echo "  $1: the reason prints the address"; fails=$((fails+1)); }
}

for host in git github gitlab; do
  pk "$full" "$listed" "$host"
  check "configured, $host" 0 "$rc"; shape "configured, $host" lanify
done
case_fallback() {   # case_fallback LABEL CFG SECRETS
  local want host
  for host in git github gitlab; do
    case "$host" in github) want=github ;; *) want="file" ;; esac
    pk "$2" "$3" "$host"
    check "$1, $host" 0 "$rc"; shape "$1, $host" "$want"
  done
}
case_fallback "no config" - "$listed"
case_fallback "config without token_item" "$notoken" "$listed"
case_fallback "config without url" "$nourl" "$listed"
case_fallback "empty url" "$emptyurl" "$listed"
case_fallback "empty token_item" "$emptyitem" "$listed"
case_fallback "token item missing from the secrets list" "$full" "$unlisted"
case_fallback "no secrets file" "$full" -
case_fallback "token item only in a comment" "$full" "$commented"
case_fallback "token item only a prefix or suffix of other names" "$full" "$longer"
case_fallback "neither file" - -

# the default paths under HOME
cp "$full" "$HOME/.config/agent-kit/lanify"; cp "$listed" "$HOME/.config/agent-kit/secrets.txt"
out="$(env -i PATH="$tmp/shim:$PATH" HOME="$HOME" bash "$pick" tracker github 2>&1)"; rc=$?
check "default paths under HOME" 0 "$rc"; is "default paths: lanify" lanify "$(head -n 1 <<<"$out")"
rm -f "$HOME/.config/agent-kit/secrets.txt"
out="$(env -i PATH="$tmp/shim:$PATH" HOME="$HOME" bash "$pick" tracker github 2>&1)"; rc=$?
is "default paths: no secrets list under HOME, the host's own issues" github "$(head -n 1 <<<"$out")"
is "the Keychain was never asked" "" "$(cat "$tmp/security.log" 2>/dev/null)"

# bad input
for bad in "" bitbucket GIT "git github"; do
  pk "$full" "$listed" $bad
  check "tracker with '$bad': exit 2" "$EXIT_USAGE" "$rc"
  is "tracker with '$bad': nothing on stdout" "" "$out"
  [ -n "$err" ] || { echo "  tracker with '$bad': no message on stderr"; fails=$((fails+1)); }
done
out="$(env -i PATH="$PATH" bash "$pick" --help 2>&1)"; contains "pick.sh --help names tracker" "tracker" "$out"

# ---- scaffold.sh: the answers field accepts lanify -------------------------------------------------------------------------------------
FIX="$src/tests/fixtures/scaffold"
tpl_moments="$(jq -c '.tracker.moments' "$src/kit/templates/project/agent-kit.json")"
sx() { out="$(cd "$tmp/cwd" && env -i PATH="$PATH" HOME="$HOME" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$sc" "$@" 2>&1)"; rc=$?; }
new_answers() {   # new_answers NAME TRACKER
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --arg port "$PREVIEW_PORT" --arg tr "$2" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none", generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh", runtime_paths: ["src/**", "package.json"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: $tr, writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }' >"$tmp/in/$1.json"
}
new_answers newf file; sx --answers "$tmp/in/newf.json"
check "new answers with tracker file (the control)" 0 "$rc"
new_answers newm lanify; sx --answers "$tmp/in/newm.json"
check "new answers with tracker lanify" 0 "$rc"
launcher="$src/kit/templates/project/lanify-tracker.sh"
with_key() { jq --arg k "$2" '.tracker_project = $k' "$tmp/in/$1.json" >"$tmp/in/$1-key.json"; }
new_answers newk lanify
# one moment of each kind beside the template's commands: an interpreter word, a switch already there, agent: and owner: lines
jq --arg sw "$SW" '.moments["build-started"] = "bash scripts/tracker.sh move <N> Doing"
  | .moments["build-finished"] = "\($sw) scripts/tracker.sh move <N> Review"
  | .moments["release-checked"] = "agent: run scripts/tracker.sh move <N> Ready"
  | .moments["sent-back"] = "owner: run scripts/tracker.sh move <N> Doing"' "$tmp/in/newk.json" >"$tmp/in/newk.tmp" && mv "$tmp/in/newk.tmp" "$tmp/in/newk.json"
with_key newk DEM; sx --answers "$tmp/in/newk-key.json" --yes --stage generate
jq 'reduce .generator_paths[] as $p ({}; .[$p] = "a part of the app")' "$tmp/ws/newk/demo-app/private/scaffold-state.json" >"$tmp/in/newk-files.json"
sx --answers "$tmp/in/newk-key.json" --generator-files "$tmp/in/newk-files.json" --yes
check "lanify with a project key, built" 0 "$rc"
cmp -s "$tmp/ws/newk/demo-app/scripts/tracker.sh" "$launcher" || { echo "  new: scripts/tracker.sh is not the Lanify launcher"; fails=$((fails+1)); }
is "new: tracker.project" DEM "$(jq -r '.tracker.project' "$tmp/ws/newk/demo-app/agent-kit.json")"
nk="$tmp/ws/newk/demo-app/agent-kit.json"
key() { jq -r --arg k "$2" '.tracker[$k]' "$1"; }
mom() { jq -r --arg k "$2" '.tracker.moments[$k]' "$1"; }
is "new: tracker.new writes" "$SW scripts/tracker.sh new" "$(key "$nk" new)"
is "new: tracker.create_slice writes" "$SW scripts/tracker.sh create-slice <N>" "$(key "$nk" create_slice)"
is "new: tracker.file_bug writes" "$SW scripts/tracker.sh file-bug" "$(key "$nk" file_bug)"
is "new: tracker.show only reads" "scripts/tracker.sh show <N>" "$(key "$nk" show)"
is "new: tracker.size only reads" "scripts/tracker.sh size <N>" "$(key "$nk" size)"
is "new: tracker.children only reads" "scripts/tracker.sh children <N>" "$(key "$nk" children)"
is "new: a move moment writes" "$SW scripts/tracker.sh move <N> in-progress" "$(mom "$nk" planning-started)"
is "new: the switch goes before the interpreter word" "$SW bash scripts/tracker.sh move <N> Doing" "$(mom "$nk" build-started)"
is "new: a switch already there is not doubled" "$SW scripts/tracker.sh move <N> Review" "$(mom "$nk" build-finished)"
is "new: an agent: line is left alone" "agent: run scripts/tracker.sh move <N> Ready" "$(mom "$nk" release-checked)"
is "new: an owner: line is left alone" "owner: run scripts/tracker.sh move <N> Doing" "$(mom "$nk" sent-back)"
is "new: a moment with nothing to do stays null" null "$(mom "$nk" spec-approved)"
md="$(cat "$tmp/ws/newk/demo-app/AGENTS.md")"
contains "new: AGENTS.md files an item with the switch" "$SW bash scripts/tracker.sh new [SIZE]" "$md"
contains "new: AGENTS.md shows a moment with the switch" "run \`$SW scripts/tracker.sh move <N> in-progress\`" "$md"
contains "new: AGENTS.md keeps the interpreter word behind the switch" "run \`$SW bash scripts/tracker.sh move <N> Doing\`" "$md"
# every shape of command: the switch starts the whole command and reaches the script
eval "$(sed -n "/^readonly WRITE_SWITCH_JQ=/,/^'\$/p" "$sc")"
shim="$tmp/shim"; mkdir -p "$shim/bin" "$shim/scripts"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "${AGENT_KIT_LANIFY_WRITE:-unset}"\n' >"$shim/scripts/tracker.sh"
# each stub drops the wrapper's own words and runs the rest
stub() { printf '#!/bin/sh\nshift %s\nexec "$@"\n' "$2" >"$shim/bin/$1"; }
stub with-secret "$SECRET_WORDS"; stub timeout "$TIMEOUT_WORDS"; stub mise "$MISE_WORDS"
chmod +x "$shim"/bin/* "$shim/scripts/tracker.sh"
switched_cmd() { jq -rn --arg c "$1" --arg sw "$SW" "$WRITE_SWITCH_JQ"'$c | write_switch($sw)'; }
reaches() {   # reaches COMMAND: it starts with the switch, and run with sh -c the script gets it
  local c got; c="$(switched_cmd "$1")"
  is "the switch starts the command: $1" "$SW $1" "$c"
  got="$(cd "$shim" && env -u AGENT_KIT_LANIFY_WRITE PATH="$shim/bin:$PATH" sh -c "$c" 2>&1)"
  is "the switch reaches the script: $1" 1 "$got"
}
reaches 'scripts/tracker.sh move 1 Doing'
reaches '/bin/bash scripts/tracker.sh move 1 Doing'
reaches 'bash -e scripts/tracker.sh move 1 Doing'
reaches 'bash "scripts/tracker.sh" move 1 Doing'
reaches 'sh scripts/tracker.sh new'
reaches 'with-secret X=y -- scripts/tracker.sh move 1 Doing'
reaches "timeout $TIMEOUT_SECS scripts/tracker.sh file-bug Bug"
reaches 'mise exec -- scripts/tracker.sh create-slice 1'
reaches 'X=y scripts/tracker.sh move 1 Doing'
is "the switch starts the command: zsh" "$SW zsh scripts/tracker.sh move 1 Doing" "$(switched_cmd 'zsh scripts/tracker.sh move 1 Doing')"
# a compound command: one leading assignment would reach its first part only, so the switch is exported
for c in 'true && scripts/tracker.sh move 1 Doing' 'cd . && bash scripts/tracker.sh move 1 Doing' 'printf T | scripts/tracker.sh new' '(scripts/tracker.sh move 1 Doing)'; do
  is "a compound command exports the switch: $c" "export $SW; $c" "$(switched_cmd "$c")"
  is "the switch reaches the script: $c" 1 "$(cd "$shim" && env -u AGENT_KIT_LANIFY_WRITE sh -c "$(switched_cmd "$c")" 2>&1)"
done
for c in "$SW bash scripts/tracker.sh move 1 Doing" 'agent: run scripts/tracker.sh move 1' 'owner: run scripts/tracker.sh move 1' \
  'scripts/tracker.sh show 1' 'tools/board.sh move 1 Doing' 'scripts/lanify-tracker.sh move 1' 'tools/tracker.sh move 1'; do
  is "left alone: $c" "$c" "$(switched_cmd "$c")"
done
# the scaffold's own filing commands carry the switch too
for f in "$sk/SKILL.md" "$sk/references/adapt.md"; do
  contains "${f##*/}: filing by hand with Lanify takes the switch" "With the Lanify tracker, put \`$SW\` in front" "$(cat "$f")"
done
new_answers newfk file; with_key newfk DEM; sx --answers "$tmp/in/newfk-key.json"; check "a project key with another tracker" "$EXIT_USAGE" "$rc"
with_key newk 'a b'; sx --answers "$tmp/in/newk-key.json"; check "a bad project key" "$EXIT_USAGE" "$rc"
with_mcp() { jq --arg k "$2" '.tracker_mcp_server = $k' "$tmp/in/$1.json" >"$tmp/in/$1-mcp.json"; }
with_mcp newf linear; sx --answers "$tmp/in/newf-mcp.json"; check "an MCP server with a tracker that has an adapter" "$EXIT_USAGE" "$rc"
new_answers newa agent:Trello; with_mcp newa 'a b'; sx --answers "$tmp/in/newa-mcp.json"; check "a bad MCP server name" "$EXIT_USAGE" "$rc"; contains "a bad MCP server name: the field" tracker_mcp_server "$out"
with_mcp newa trello; sx --answers "$tmp/in/newa-mcp.json"; check "an agent: tracker with its MCP server" 0 "$rc"
new_answers newbad bogus; sx --answers "$tmp/in/newbad.json"
check "new answers with an unknown tracker" "$EXIT_USAGE" "$rc"
contains "the refusal lists lanify" "lanify" "$out"
ar="$tmp/ws/adapt/proj"; mkdir -p "$ar"; git -C "$ar" init -q -b main; echo x >"$ar/f"; git -C "$ar" add f
git -C "$ar" -c user.name=t -c user.email=t@example.com commit -q -m first; git -C "$ar" branch develop
adapt_answers() {
  jq -n --arg t "$ar" --arg tr "$1" --arg port "$PREVIEW_PORT" '{
    mode: "adapt", name: "proj", target: $t, layout: "private", code_host: "git",
    dev_branch: "develop", prod_branch: "main", dev_deploy: "echo deploy dev", prod_deploy: "echo deploy prod",
    check: "make check", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped", smoke: "echo smoke", smoke_prod: "echo smoke prod", e2e: "echo e2e",
    tracker: $tr, writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: []
  }' >"$tmp/in/adapt-$1.json"
}
adapt_answers file; sx --answers "$tmp/in/adapt-file.json"
check "adapt answers with tracker file (the control)" 0 "$rc"
adapt_answers lanify; sx --answers "$tmp/in/adapt-lanify.json"
check "adapt answers with tracker lanify" 0 "$rc"
fk="$tmp/kitcopy/kit"; mkdir -p "$fk/bin"   # the real kit, with a doctor that does nothing: a real run takes minutes
for e in "$src"/kit/*; do [ "${e##*/}" = bin ] || cp -R "$e" "$fk/"; done
for e in "$src"/kit/bin/*; do [ "${e##*/}" = doctor ] || ln -s "$e" "$fk/bin/${e##*/}"; done
printf '#!/bin/sh\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
jq '.moments["planning-started"] = "scripts/tracker.sh move <N> Planning" | .moments.landed = "bash scripts/tracker.sh move <N> Testing"
  | .writes = "auto"' "$tmp/in/adapt-lanify.json" >"$tmp/in/adapt.tmp" && mv "$tmp/in/adapt.tmp" "$tmp/in/adapt-lanify.json"
with_key adapt-lanify OTH
out="$(cd "$tmp/cwd" && env -i PATH="$PATH" HOME="$HOME" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$fk/skills/scaffold/scripts/scaffold.sh" --answers "$tmp/in/adapt-lanify-key.json" --yes 2>&1)"; rc=$?
check "adapt, lanify with a project key" 0 "$rc"
cmp -s "$ar/private/scripts/tracker.sh" "$launcher" || { echo "  adapt: private/scripts/tracker.sh is not the Lanify launcher"; fails=$((fails+1)); }
is "adapt: tracker.project" OTH "$(jq -r '.tracker.project' "$ar/private/agent-kit.json")"
ak="$ar/private/agent-kit.json"
is "adapt: tracker.new writes" "$SW private/scripts/tracker.sh new" "$(key "$ak" new)"
is "adapt: tracker.create_slice writes" "$SW private/scripts/tracker.sh create-slice <N>" "$(key "$ak" create_slice)"
is "adapt: tracker.file_bug writes" "$SW private/scripts/tracker.sh file-bug" "$(key "$ak" file_bug)"
is "adapt: tracker.show only reads" "private/scripts/tracker.sh show <N>" "$(key "$ak" show)"
is "adapt: tracker.children only reads" "private/scripts/tracker.sh children <N>" "$(key "$ak" children)"
is "adapt: a move moment writes" "$SW private/scripts/tracker.sh move <N> Planning" "$(mom "$ak" planning-started)"
is "adapt: the private path goes behind the switch and the interpreter word" "$SW bash private/scripts/tracker.sh move <N> Testing" "$(mom "$ak" landed)"
md="$(cat "$ar/CLAUDE.local.md")"
contains "adapt: the section files an item with the switch" "$SW bash private/scripts/tracker.sh new [SIZE]" "$md"
contains "adapt: the section shows a moment with the switch" "run \`$SW private/scripts/tracker.sh move <N> Planning\`" "$md"
contains "adapt: the section keeps the interpreter word behind the switch" "run \`$SW bash private/scripts/tracker.sh move <N> Testing\`" "$md"
# the kit's reader of a moment runs a command that starts with the switch, and the command sees it
printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" "${AGENT_KIT_LANIFY_WRITE:-unset}" "$*" >>"%s/tracker.log"\n' "$tmp" >"$ar/private/scripts/tracker.sh"
out="$(cd "$ar" && env -i PATH="$PATH" HOME="$HOME" GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1 bash "$src/kit/bin/stages/tracker-moment" planning-started DEM-1 2>&1)"; rc=$?
check "tracker-moment runs a command with the switch in front" 0 "$rc"
is "the command got the switch" "1 move DEM-1 Planning" "$(cat "$tmp/tracker.log" 2>/dev/null)"
adapt_answers bogus; sx --answers "$tmp/in/adapt-bogus.json"
check "adapt answers with an unknown tracker" "$EXIT_USAGE" "$rc"
sx --help
check "--help" 0 "$rc"
is "--help lists lanify for the tracker field" 1 "$(grep -E '^ +tracker +' <<<"$out" | grep -ciF lanify)"

# ---- the texts -----------------------------------------------------------------------------------------------------------------------------
options="$sk/references/options.md"; skill="$sk/SKILL.md"
row() { awk -v h="### $2" '$0 == h {f=1; next} f && /^#/ {exit} f' "$1"; }
val() { row "$1" "$2" | grep -E "^- $3: " | head -1 | sed -E 's/^- [a-z_]+: `(.*)`$/\1/'; }
la='Lanify (tracker)'
[ -n "$(row "$options" "$la")" ] || { echo "  options.md has no '### $la' row"; fails=$((fails+1)); }
is "options.md Lanify: adapter" lanify "$(val "$options" "$la" adapter)"
[ -n "$(val "$options" "$la" about)" ] || { echo "  options.md Lanify: no about line"; fails=$((fails+1)); }
contains "options.md Lanify: about names Lanify" Lanify "$(val "$options" "$la" about)"
is "options.md Lanify: needs" '["curl","jq"]' "$(val "$options" "$la" needs)"
is "options.md Lanify: signed_in" 'bash <skill folder>/../../bin/host/lanify statuses' "$(val "$options" "$la" signed_in)"
is "options.md Lanify: credentials" '["LANIFY_TOKEN"]' "$(val "$options" "$la" credentials)"
is "options.md Lanify: needs_remote" no "$(val "$options" "$la" needs_remote)"
is "options.md Lanify: setup" no "$(val "$options" "$la" setup)"
matches "options.md: the adapter line lists lanify for tracker" 'tracker.*lanify' "$(grep -F 'adapter` is the name' "$options" | head -1)"
step5="$(awk '/^[0-9]+\. \*\*Tracker/ {f=1; print; next} f && /^[0-9]+\. \*\*/ {exit} f' "$skill")"
[ -n "$step5" ] || { echo "  SKILL.md has no step 5 (Tracker)"; fails=$((fails+1)); }
contains "SKILL.md step 5: names the pick command" 'scripts/pick.sh tracker' "$step5"
contains "SKILL.md step 5: Lanify only when connected" 'only when this computer is connected to Lanify' "$step5"
contains "SKILL.md step 5: otherwise the host's own issues" "code host's own issues" "$step5"
contains "SKILL.md step 5: the answers field takes lanify" 'lanify' "$step5"
# adapt mode: a project with no tracker yet gets the same answer of pick.sh as a new one, as a recommendation
asked="$(awk '/^[0-9]+\. \*\*Tracker\.\*\*/ {f=1; print; next} f && /^[0-9]+\. \*\*/ {exit} f' "$sk/references/adapt.md")"
none_yet="$(grep -E '^ +- No:' <<<"$asked")"
[ -n "$none_yet" ] || { echo "  adapt.md: the tracker question has no 'No' answer"; fails=$((fails+1)); }
contains "adapt.md, no tracker yet: names the pick command" 'scripts/pick.sh tracker' "$none_yet"
contains "adapt.md, no tracker yet: recommends its first line" 'recommend its first line' "$none_yet"
contains "adapt.md, no tracker yet: Lanify only when connected" 'only when this computer is connected to Lanify' "$none_yet"
contains "adapt.md, no tracker yet: otherwise as before" "code host's own issues (GitHub) or the file tracker" "$none_yet"
contains "adapt.md, no tracker yet: the person chooses" 'the person chooses' "$none_yet"
contains "adapt.md, Lanify: asks for the project key" 'tracker_project' "$none_yet"
lines="$(wc -l <"$skill" | tr -d ' ')"
[ "$lines" -le "$SKILL_MAX_LINES" ] || { echo "  SKILL.md has $lines lines, the limit is $SKILL_MAX_LINES"; fails=$((fails+1)); }
exit "$((fails > 0))"
