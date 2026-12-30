#!/usr/bin/env bash
# PostHog analytics and the consent banner in scaffold. New answers fields (new-project mode only; adapt mode refuses them):
#   analytics     on or off. Absent means off. Anything else: exit 2 naming `analytics`, nothing created.
#   posthog_key   a non-empty one-line string, allowed only with analytics on. Absent with on means no key yet. Otherwise: exit 2
#                 naming `posthog_key`, nothing created.
# Web with analytics off or absent: no PostHog text, file or dependency anywhere (the .git folder, node_modules and the stored
#   private/scaffold-answers.json excepted), no contracts/events.json, no consent component.
# Web with analytics on: the files of kit/templates/analytics/web/ are copied and wired (see the cases below). With a key, .env
#   (gitignored) holds it and no tracked file or hand-over line shows it. With no key, .env has an empty key and the hand-over says
#   `analytics is off: no PostHog key` and names an item to add the key.
# Other platforms with analytics on: the hand-over says `no PostHog code for <platform> yet` and none of the files exist.
# The proof: a project from the real Vue row (network, pnpm, Chromium) sends nothing before consent, and the generated
#   e2e/analytics.spec.ts passes under the project's own Playwright config.
# SKILL.md asks the product question and links references/analytics.md, which has three headings and the facts the build session
#   decided. SKILL.md stays within 100 lines.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_USAGE=2
readonly PREVIEW_BYTES=300
readonly NOT_TEXT_VALUE=3
readonly SKILL_MAX_LINES=100
readonly PREVIEW_PORT=4173
readonly DEV_PORT=5173
readonly HEADLESS_CONFIG=playwright.headless.config.ts
readonly PROOF_NAME=house-proof
readonly KEY_VALUE="phc_madeupkey0123456789abcdef"
readonly EU_HOST="eu.i.posthog.com"
readonly EVENT_RE='^[a-z]+(_[a-z]+)+$'
readonly PW_TIMEOUT_SECONDS=900
readonly PW_POLL_SECONDS=2
readonly TAIL_LINES=25
readonly MIN_EVENTS=2
readonly CURL_TIMEOUT=2
readonly ROW_VUE='Vue 3 (web)'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
real_home="$HOME"
export MISE_DATA_DIR="${MISE_DATA_DIR:-$real_home/.local/share/mise}" MISE_CONFIG_DIR="${MISE_CONFIG_DIR:-$real_home/.config/mise}" MISE_CACHE_DIR="${MISE_CACHE_DIR:-$real_home/.cache/mise}"
PW_BROWSERS="${PLAYWRIGHT_BROWSERS_PATH:-$real_home/Library/Caches/ms-playwright}"
pids=()
kill_tree() {   # kill_tree PID: the process and its children, by PID
  local c; for c in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$c"; done
  kill "$1" 2>/dev/null || true
}
cleanup() { local p; for p in "${pids[@]:-}"; do [ -z "$p" ] || kill_tree "$p"; done; chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"; }
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/ws"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER CI
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
sk="$src/kit/skills/scaffold"
sc="$sk/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
matches() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/ in: $(head -c "$PREVIEW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
yes_() { local l="$1"; shift; "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
no_() { local l="$1"; shift; ! "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
bad() { echo "  $1"; fails=$((fails+1)); }

# The stub generator: the layout `pnpm create vue --bare` writes, with no network.
cat >"$tmp/vuegen.sh" <<'GEN'
#!/bin/sh
mkdir -p src test public
cat >package.json <<'J'
{
  "name": "demo-app",
  "version": "0.0.0",
  "private": true,
  "type": "module",
  "scripts": { "dev": "vite", "build": "vite build", "test": "vitest run" },
  "dependencies": { "pinia": "^3.0.0", "vue": "^3.5.0" },
  "devDependencies": { "typescript": "~5.8.0", "vite": "^7.0.0", "vitest": "^3.0.0" }
}
J
cat >src/main.ts <<'M'
import { createApp } from 'vue'
import { createPinia } from 'pinia'

import App from './App.vue'

const app = createApp(App)

app.use(createPinia())

app.mount('#app')
M
cat >src/App.vue <<'V'
<script setup lang="ts"></script>

<template>
  <h1>You did it!</h1>
</template>
V
printf '<!doctype html>\n<html><body><div id="app"></div></body></html>\n' >index.html
cat >test/app.test.sh <<'T'
exit 0
T
GEN

# sc CASE ARGS...: the script run from a neutral folder; sets out (stdout and stderr) and rc
sc() {
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
# mk CASE [JQ_FILTER]: a web answers file on the stub generator (file tracker, code host git, no analytics answer)
mk() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg g "sh $tmp/vuegen.sh" --arg port "$PREVIEW_PORT" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none", generator: $g, needs: ["sh"],
    check: "true", test_paths: ["test/**"], test_file: "test/app.test.sh",
    runtime_paths: ["src/**", "package.json"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }' | jq "${2:-.}" >"$tmp/in/$1.json"
  A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"
}
# go CASE: the two calls of a new project; sets r1 r2 o2
go() {
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/$1.files.json" 2>/dev/null || echo '{}' >"$tmp/in/$1.files.json"
  sc "$1" --answers "$A" --generator-files "$tmp/in/$1.files.json" --yes; r2=$rc; o2=$out
}
# posthog_hits DIR: files and text under DIR that mention posthog, outside .git, node_modules and the stored answers
posthog_hits() {
  local d="$1" f
  find "$d" \( -name .git -o -name node_modules \) -prune -o -iname '*posthog*' -print 2>/dev/null
  grep -rIil --exclude-dir=.git --exclude-dir=node_modules --exclude=scaffold-answers.json posthog "$d" 2>/dev/null || true
}

# --- --help ------------------------------------------------------------------------------------------------------------------
sc help --help
is "--help: exit" 0 "$rc"
for w in analytics posthog_key; do grep -Fq -- "$w" <<<"$out" || bad "--help does not document '$w'"; done

# --- refusals: nothing is created ----------------------------------------------------------------------------------------------
refuse() {   # refuse LABEL CASE FILTER FIELD
  mk "$2" "$3"; sc "$2" --answers "$A"
  is "$1: exit" "$EXIT_USAGE" "$rc"; contains "$1: names $4" "$4" "$out"
  no_ "$1: no project folder" test -e "$P"
}
refuse "an unknown analytics" r1 '.analytics = "maybe"' analytics
refuse "analytics that is not text" r2 ".analytics = $NOT_TEXT_VALUE" analytics
refuse "a key with analytics off" r3 ".analytics = \"off\" | .posthog_key = \"$KEY_VALUE\"" posthog_key
refuse "a key with no analytics answer" r4 ".posthog_key = \"$KEY_VALUE\"" posthog_key
refuse "an empty key" r5 '.analytics = "on" | .posthog_key = ""' posthog_key
refuse "a multi-line key" r6 '.analytics = "on" | .posthog_key = "phc_one\nphc_two"' posthog_key
refuse "a key that is not text" r7 ".analytics = \"on\" | .posthog_key = $NOT_TEXT_VALUE" posthog_key

# adapt mode refuses both fields
adapt_refuse() {   # adapt_refuse LABEL CASE FILTER FIELD
  local p="$tmp/ws/$2/proj"; mkdir -p "$p/src"; git -C "$p" init -q -b main
  printf 'echo hello\n' >"$p/src/app.sh"; printf '# Proj\n' >"$p/README.md"
  git -C "$p" add -A; git -C "$p" commit -q -m first; git -C "$p" branch develop
  jq -n --arg t "$p" --arg port "$PREVIEW_PORT" '{
    mode: "adapt", name: "proj", target: $t, layout: "committed", code_host: "git",
    dev_branch: "develop", prod_branch: "main", dev_deploy: "", prod_deploy: "", check: "true", test_paths: ["test/**"],
    runtime_paths: ["src/**"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped", smoke: "", smoke_prod: "",
    e2e: "echo e2e", tracker: "file", writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: []}' | jq "$3" >"$tmp/in/$2.json"
  sc "$2" --answers "$tmp/in/$2.json" --yes
  is "$1: exit" "$EXIT_USAGE" "$rc"; contains "$1: names $4" "$4" "$out"
}
adapt_refuse "adapt with analytics" ad1 '.analytics = "on"' analytics
adapt_refuse "adapt with a key" ad2 ".posthog_key = \"$KEY_VALUE\"" posthog_key

# --- web, analytics off or absent: no PostHog code at all ------------------------------------------------------------------------
for c in absent off; do
  if [ "$c" = off ]; then mk "web-$c" '.analytics = "off"'; else mk "web-$c"; fi
  go "web-$c"
  is "web $c: both calls succeed" "0 0" "$r1 $r2"
  hits="$(posthog_hits "$P")"
  is "web $c: nothing mentions posthog" "" "$hits"
  no_ "web $c: package.json has no posthog dependency" jq -e '[(.dependencies // {}), (.devDependencies // {})] | map(keys[]) | map(select(test("posthog"; "i"))) | length > 0' "$P/package.json"
  no_ "web $c: no contracts/events.json" test -e "$P/contracts/events.json"
  no_ "web $c: no ConsentBanner" test -e "$P/src/components/ui/ConsentBanner.vue"
  is "web $c: no file named consent" "" "$(find "$P" \( -name .git -o -name node_modules \) -prune -o -iname '*consent*' -print)"
  no_ "web $c: no .env.example" test -e "$P/.env.example"
done

# --- web, analytics on, with a key ----------------------------------------------------------------------------------------------
mk web-key ".analytics = \"on\" | .posthog_key = \"$KEY_VALUE\""; go web-key
is "web on with a key: both calls succeed" "0 0" "$r1 $r2"
T="$sk/../../templates/analytics/web"
yes_ "the template folder kit/templates/analytics/web exists" test -d "$T"
for f in src/analytics/consent.ts src/analytics/posthog.ts src/components/ui/ConsentBanner.vue contracts/events.json .env.example e2e/analytics.spec.ts; do
  yes_ "web on: $f exists" test -f "$P/$f"
done
is "web on: package.json lists posthog-js in dependencies" true "$(jq -r '.dependencies["posthog-js"] != null' "$P/package.json" 2>&1)"
matches "web on: consent.ts uses the storage key analytics_consent" 'analytics_consent' "$(cat "$P/src/analytics/consent.ts" 2>/dev/null)"
matches "web on: consent.ts stores granted" 'granted' "$(cat "$P/src/analytics/consent.ts" 2>/dev/null)"
matches "web on: consent.ts stores denied" 'denied' "$(cat "$P/src/analytics/consent.ts" 2>/dev/null)"
ph="$(cat "$P/src/analytics/posthog.ts" 2>/dev/null)"
matches "web on: posthog.ts uses the EU host" 'https://eu\.i\.posthog\.com' "$ph"
matches "web on: posthog.ts reads VITE_POSTHOG_KEY" 'VITE_POSTHOG_KEY' "$ph"
matches "web on: posthog.ts tags every event with client" 'client' "$ph"
matches "web on: posthog.ts waits for consent" 'consent' "$ph"
is "web on: the EU host appears once in the template" 1 "$(grep -rFo 'https://eu.i.posthog.com' "$T" 2>/dev/null | wc -l | tr -d ' ')"
banner="$(cat "$P/src/components/ui/ConsentBanner.vue" 2>/dev/null)"
matches "web on: the banner has an Accept button" 'Accept' "$banner"
matches "web on: the banner has a Decline button" 'Decline' "$banner"
matches "web on: App.vue mounts the banner" 'ConsentBanner' "$(cat "$P/src/App.vue" 2>/dev/null)"
matches "web on: main.ts runs the init" 'analytics' "$(cat "$P/src/main.ts" 2>/dev/null)"
for n in consent_granted consent_denied; do
  contains "web on: events.json lists $n" "$n" "$(cat "$P/contracts/events.json" 2>/dev/null)"
  contains "web on: the consent code uses $n" "$n" "$(cat "$P/src/analytics/consent.ts" "$P/src/components/ui/ConsentBanner.vue" "$P/src/analytics/posthog.ts" 2>/dev/null)"
done
is "web on: events.json is an object with an events array" true "$(jq -r --argjson min "$MIN_EVENTS" '(.events | type) == "array" and (.events | length) >= $min' "$P/contracts/events.json" 2>&1)"
is "web on: every event name is object_action" 0 "$(jq -r --arg re "$EVENT_RE" '[.events[] | select(type != "string" or (test($re) | not))] | length' "$P/contracts/events.json" 2>&1)"
matches "web on: .env.example has the key line" '^VITE_POSTHOG_KEY=$' "$(grep -E '^VITE_POSTHOG_KEY=' "$P/.env.example" 2>/dev/null)"
matches "web on: .env.example names the client" '^VITE_CLIENT_NAME=web$' "$(grep -E '^VITE_CLIENT_NAME=' "$P/.env.example" 2>/dev/null)"
is "web on: .env holds the key" "VITE_POSTHOG_KEY=$KEY_VALUE" "$(grep -E '^VITE_POSTHOG_KEY=' "$P/.env" 2>/dev/null)"
yes_ "web on: .env is ignored by git" git -C "$P" check-ignore -q .env
is "web on: .env is not tracked" "" "$(git -C "$P" ls-files -- .env)"
leak="$(git -C "$P" ls-files -z | (cd "$P" && xargs -0 grep -lF -- "$KEY_VALUE" 2>/dev/null) || true)"
is "web on: no tracked file holds the key" "" "$leak"
lacks "web on: the hand-over does not print the key" "$KEY_VALUE" "$o2"
matches "web on: the hand-over says the key is set" 'PostHog key[: ]+set' "$o2"
is "web on: clean tree after the first commit" "" "$(git -C "$P" status --porcelain 2>&1)"

# --- web, analytics on, no key yet --------------------------------------------------------------------------------------------------
mk web-nokey '.analytics = "on"'; go web-nokey
is "web on without a key: both calls succeed" "0 0" "$r1 $r2"
for f in src/analytics/consent.ts src/analytics/posthog.ts src/components/ui/ConsentBanner.vue contracts/events.json .env.example e2e/analytics.spec.ts; do
  yes_ "web on, no key: $f exists" test -f "$P/$f"
done
is "web on, no key: .env has an empty key" "VITE_POSTHOG_KEY=" "$(grep -E '^VITE_POSTHOG_KEY=' "$P/.env" 2>/dev/null)"
yes_ "web on, no key: .env is ignored by git" git -C "$P" check-ignore -q .env
contains "web on, no key: the hand-over says analytics is off" 'analytics is off: no PostHog key' "$o2"
matches "web on, no key: the hand-over names an item to add the key" 'add (the|a) PostHog key' "$o2"

# --- other platforms: no code yet ------------------------------------------------------------------------------------------------------
for plat in desktop server; do
  mk "plat-$plat" ".platform = \"$plat\" | .analytics = \"on\" | .posthog_key = \"$KEY_VALUE\""; go "plat-$plat"
  is "$plat with analytics on: both calls succeed" "0 0" "$r1 $r2"
  contains "$plat: the hand-over says there is no PostHog code yet" "no PostHog code for $plat yet" "$o2"
  is "$plat: nothing mentions posthog" "" "$(posthog_hits "$P")"
  no_ "$plat: no contracts/events.json" test -e "$P/contracts/events.json"
  no_ "$plat: no .env.example" test -e "$P/.env.example"
done

# --- the text: SKILL.md and references/analytics.md -----------------------------------------------------------------------------------------
skill="$sk/SKILL.md"; ref="$sk/references/analytics.md"
skill_text="$(cat "$skill")"
is "SKILL.md stays within $SKILL_MAX_LINES lines" 1 "$([ "$(wc -l <"$skill" | tr -d ' ')" -le "$SKILL_MAX_LINES" ] && echo 1 || echo 0)"
contains "SKILL.md asks the product question" 'Will anyone besides you use this app?' "$skill_text"
contains "SKILL.md links references/analytics.md" 'references/analytics.md' "$skill_text"
matches "SKILL.md asks for the PostHog key" 'PostHog key' "$skill_text"
matches "SKILL.md says PostHog Cloud EU" 'Cloud EU|EU' "$skill_text"
if [ -f "$ref" ]; then
  rt="$(cat "$ref")"
  for h in '## Consent' '## Events' '## Keys'; do grep -qxF "$h" "$ref" || bad "analytics.md has no heading '$h'"; done
  matches "analytics.md: banner before PostHog starts" 'banner.*before|before.*(PostHog|it) starts|only after consent' "$rt"
  matches "analytics.md: the choice is stored" 'stored|stores' "$rt"
  matches "analytics.md: native apps show the choice on first launch" 'native.*first launch|first launch' "$rt"
  contains "analytics.md: name format" 'object_action' "$rt"
  matches "analytics.md: the client property on every event" '`client`.*every event|every event.*`client`|client.*(property|name).*every|every event.*client' "$rt"
  matches "analytics.md: two projects, dev and production" 'two PostHog projects|dev and production' "$rt"
  matches "analytics.md: personal API key in the Keychain" 'Keychain' "$rt"
  matches "analytics.md: the personal key is never in a file" 'never in a file' "$rt"
  matches "analytics.md: error tracking replaces a separate error service" 'error tracking.*(replaces|instead of)|replaces.*error' "$rt"
  matches "analytics.md: no session replay for native desktop apps" 'session replay.*(native )?desktop|desktop.*session replay' "$rt"
else
  bad "references/analytics.md does not exist"
fi

# --- the proof: the real Vue row, sends an event only after consent ---------------------------------------------------------------------------
val() {   # val FILE HEADING KEY: the backticked value of `- KEY: ` under `### HEADING`
  awk -v h="### $2" -v k="- $3: \`" '
    $0 == h { f = 1; next }
    /^##/ && f { exit }
    f && index($0, k) == 1 { v = substr($0, length(k) + 1); sub(/`[[:space:]]*$/, "", v); print v; exit }' "$1"
}
port_free() { ! curl -s -o /dev/null --max-time "$CURL_TIMEOUT" "http://localhost:$1" 2>/dev/null; }
stk="$sk/references/stacks.md"
proof="$tmp/proof"; mkdir -p "$proof/home"
pt="$proof/$PROOF_NAME"
gen="$(val "$stk" "$ROW_VUE" generator)"; gen="${gen//<name>/$PROOF_NAME}"
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$proof/gitconfig"
jq -n --arg t "$pt" --arg gen "$gen" --arg name "$PROOF_NAME" --arg key "$KEY_VALUE" --argjson m "$tpl_moments" \
  --arg chk "$(val "$stk" "$ROW_VUE" check)" --arg tf "$(val "$stk" "$ROW_VUE" test_file)" --arg pm "$(val "$stk" "$ROW_VUE" package_manager)" \
  --arg pv "$(val "$stk" "$ROW_VUE" preview)" --arg ps "$(val "$stk" "$ROW_VUE" preview_stop)" \
  --argjson needs "$(val "$stk" "$ROW_VUE" needs)" --argjson tp "$(val "$stk" "$ROW_VUE" test_paths)" --argjson rp "$(val "$stk" "$ROW_VUE" runtime_paths)" '
  { name: $name, target: $t, goal: "A small proof that analytics waits for consent.", platform: "web", package_manager: $pm,
    generator: $gen, needs: $needs, check: $chk, test_paths: $tp, test_file: $tf, runtime_paths: $rp,
    preview: $pv, preview_stop: $ps, tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me",
    visibility: "private", design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: [],
    analytics: "on", posthog_key: $key }' >"$proof/answers.json"
penv() { env HOME="$proof/home" GIT_CONFIG_GLOBAL="$proof/gitconfig" GIT_CONFIG_NOSYSTEM=1 PLAYWRIGHT_BROWSERS_PATH="$PW_BROWSERS" "$@"; }
for p in "$DEV_PORT" "$PREVIEW_PORT"; do port_free "$p" || bad "proof: port $p is already in use; free it first"; done
(cd "$proof" && penv bash "$sc" --answers "$proof/answers.json" --yes --stage generate >"$proof/out1" 2>&1); rc=$?
if [ "$rc" != 0 ]; then bad "proof: the generator call exited $rc: $(tail -n "$TAIL_LINES" "$proof/out1" | tr '\n' ' ')"
else
  jq '[.generator_paths | . as $p | range(0; length) | {key: $p[.], value: "Generated line"}] | from_entries' "$pt/private/scaffold-state.json" >"$proof/files.json" 2>/dev/null || echo '{}' >"$proof/files.json"
  (cd "$proof" && penv bash "$sc" --answers "$proof/answers.json" --generator-files "$proof/files.json" --yes >"$proof/out2" 2>&1); rc=$?
  [ "$rc" = 0 ] || bad "proof: the create call exited $rc: $(tail -n "$TAIL_LINES" "$proof/out2" | tr '\n' ' ')"
  # Nobody decides about the install script of core-js otherwise, and pnpm 11 then refuses every later command.
  contains "proof: the committed pnpm settings keep core-js's script off" "  core-js: false" "$(git -C "$pt" show HEAD:pnpm-workspace.yaml 2>&1)"
  spec="$pt/e2e/analytics.spec.ts"
  if [ ! -f "$spec" ]; then bad "proof: the project has no e2e/analytics.spec.ts"
  else
    st="$(cat "$spec")"
    for w in 'page.route' 'Accept' 'Decline' "$EU_HOST"; do contains "proof: the spec contains $w" "$w" "$st"; done
    # The generated config opens a visible browser unless CI is set, and CI also switches the server under test.
    printf '%s\n' "import base from './playwright.config'" 'export default { ...base, use: { ...base.use, headless: true } }' >"$pt/$HEADLESS_CONFIG"
    (cd "$pt" && exec env HOME="$proof/home" PLAYWRIGHT_BROWSERS_PATH="$PW_BROWSERS" pnpm exec playwright test e2e/analytics.spec.ts --config="$HEADLESS_CONFIG" --project=chromium >"$proof/pw.out" 2>&1) &
    pw=$!; pids+=("$pw"); waited=0
    while kill -0 "$pw" 2>/dev/null && [ "$waited" -lt "$PW_TIMEOUT_SECONDS" ]; do sleep "$PW_POLL_SECONDS"; waited=$((waited + PW_POLL_SECONDS)); done
    if kill -0 "$pw" 2>/dev/null; then kill_tree "$pw"; bad "proof: playwright did not finish within $PW_TIMEOUT_SECONDS seconds"
    else wait "$pw"; rc=$?; [ "$rc" = 0 ] || bad "proof: playwright exited $rc: $(tail -n "$TAIL_LINES" "$proof/pw.out" | tr '\n' ' ')"; fi
    for p in "$DEV_PORT" "$PREVIEW_PORT"; do port_free "$p" || bad "proof: a listener is left on port $p after the test"; done
  fi
fi
exit "$fails"
