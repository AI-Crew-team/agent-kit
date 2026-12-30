#!/usr/bin/env bash
# scaffold.sh and the monorepo layout, with stub generators (fast, no network). New answers fields (new mode only):
#   repo_layout   one-repo or per-part. Anything else: exit 2 naming `repo_layout`. Absent: one-repo for 2 or more parts.
#   parts         a non-empty list of names from server, web, site, macos, iphone, ipad, android, windows, linux, no repeats. Absent: a flat
#                 single-part project exactly as before. Refused with exit 2 naming `parts` and nothing created: a name outside
#                 the list, a repeat, an empty list, a value that is no list, `parts` in adapt mode.
#   part_stacks   an object: part name -> the stack fields of a flat answers file (generator, needs, check, test_file, test_paths,
#                 runtime_paths, package_manager, preview, preview_stop) plus the optional commands lint, format and up. A part
#                 with no entry, or an entry for a part that is not listed: exit 2 naming `part_stacks`.
#   With parts, the top-level generator, needs, check, test_file, test_paths and runtime_paths are not needed (platform and
#   package_manager stay). 2 or more parts with one-repo: server/ web/ site/ clients/<platform>/ plus contracts/, each part's generator
#   runs in its folder, per-part AGENTS.md, a root Taskfile.yml, one root agent-kit.json whose check is
#   `bash scripts/check-parts.sh`, docs/adr/0001-project-shape.md. One part, or per-part: today's flat path (per-part makes only
#   the first part, records repo_layout in agent-kit.json and the hand-over names the other parts as to be scaffolded in their own repo).
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly MONO_FIRST='bash scripts/check-layout.sh && bash scripts/structure/check-structure.sh && '
readonly MONO_LAST=' && bash scripts/check-parts.sh && bash scripts/check-tests.sh'
readonly EXIT_USAGE=2
readonly PREVIEW_BYTES=300
readonly PREVIEW_PORT=4173
readonly KEY_VALUE="phc_test_key"
readonly TASKFILE_VERSION=3
readonly SKILL_MAX_LINES=100
readonly CLIENT_SENTENCE='`clients/<platform>/`: one folder per client app, named after exactly the platform it runs on, for example `macos`, `iphone`, `ipad`, `android` or `windows`.'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/ws"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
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

# The stub generators. part-gen.sh records the folder it ran in and makes one test. vue-gen.sh is the layout of `pnpm create vue --bare`.
cat >"$tmp/part-gen.sh" <<'GEN'
#!/bin/sh
pwd -P >where.txt
mkdir -p test src
echo 'exit 0' >test/app.test.sh
echo 'x' >src/main.txt
GEN
cat >"$tmp/vue-gen.sh" <<'GEN'
#!/bin/sh
pwd -P >where.txt
mkdir -p src test public
printf '{\n  "name": "demo-app",\n  "version": "0.0.0",\n  "private": true,\n  "type": "module",\n  "scripts": { "test": "vitest run" },\n  "dependencies": { "pinia": "^3.0.0", "vue": "^3.5.0" },\n  "devDependencies": { "typescript": "~5.8.0", "vite": "^7.0.0", "vitest": "^3.0.0" }\n}\n' >package.json
printf "import { createApp } from 'vue'\nimport { createPinia } from 'pinia'\n\nimport App from './App.vue'\n\nconst app = createApp(App)\n\napp.use(createPinia())\n\napp.mount('#app')\n" >src/main.ts
printf '<script setup lang="ts"></script>\n\n<template>\n  <h1>You did it!</h1>\n</template>\n' >src/App.vue
printf '<!doctype html>\n<html><body><div id="app"></div></body></html>\n' >index.html
echo 'exit 0' >test/app.test.sh
GEN

sc() {   # sc CASE ARGS...: the script run from a neutral folder; sets out and rc
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
# stack PART: one part_stacks entry on the stub generator; the commands name the part so a Taskfile can be told apart
stack() {
  local gen="sh $tmp/part-gen.sh"; [ "$1" != web ] || gen="sh $tmp/vue-gen.sh"
  jq -n --arg g "$gen" --arg n "$1" --arg port "$PREVIEW_PORT" '{
    generator: $g, needs: ["sh"], check: ("echo check-" + $n), test_file: "test/app.test.sh", test_paths: ["test/**"],
    runtime_paths: ["src/**"], package_manager: "none", preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped" }'
}
# mkp CASE PARTS_JSON [JQ_FILTER]: answers with parts. Commands: server has lint and up, web has format, every part has a check.
mkp() {
  local c="$1" parts="$2" ps="{}" p plat=web
  for p in $(jq -r '.[]' <<<"$parts" 2>/dev/null); do ps="$(jq --arg p "$p" --argjson s "$(stack "$p")" '. + {($p): $s}' <<<"$ps")"; done
  ps="$(jq '(if .server then .server += {lint: "echo lint-server", up: "echo up-server"} else . end) | (if .web then .web += {format: "echo fmt-web"} else . end)' <<<"$ps")"
  jq -e 'index("web") == null' >/dev/null 2>&1 <<<"$parts" && plat=server
  mkdir -p "$tmp/ws/$c"
  jq -n --arg t "$tmp/ws/$c/demo-app" --arg plat "$plat" --argjson m "$tpl_moments" --argjson parts "$parts" --argjson ps "$ps" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: $plat, package_manager: "none", tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me",
    visibility: "private", design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: [],
    parts: $parts, part_stacks: $ps }' | jq "${3:-.}" >"$tmp/in/$c.json"
  A="$tmp/in/$c.json"; P="$tmp/ws/$c/demo-app"
}
go() {   # go CASE: the two calls of a new project; sets r1 r2 o2
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/$1.files.json" 2>/dev/null || echo '{}' >"$tmp/in/$1.files.json"
  sc "$1" --answers "$A" --generator-files "$tmp/in/$1.files.json" --yes; r2=$rc; o2=$out
}
k() { jq -r "$1" "$P/agent-kit.json" 2>&1; }

# --- --help ------------------------------------------------------------------------------------------------------------------
sc help --help
is "--help: exit" 0 "$rc"
for w in repo_layout parts part_stacks one-repo per-part macos iphone ipad 'clients/<platform>/'; do
  grep -Fq -- "$w" <<<"$out" || bad "--help does not document '$w'"
done

# --- refusals: exit 2, the field is named, nothing is created ---------------------------------------------------------------------
refuse() {   # refuse LABEL PARTS FILTER FIELD
  mkp "rf-${1// /-}" "$2" "$3"
  sc "rf-${1// /-}" --answers "$A" --yes
  is "$1: exit" "$EXIT_USAGE" "$rc"
  contains "$1: names $4" "$4" "$out"
  no_ "$1: nothing is created" test -e "$P"
}
refuse "a part outside the list" '["server","mobile"]' . parts
refuse "a repeated part" '["server","server"]' . parts
refuse "an empty parts list" '[]' . parts
refuse "parts that is no list" '"server"' . parts
refuse "an unknown repo_layout" '["server","web"]' '.repo_layout = "mono"' repo_layout
refuse "a part with no stack entry" '["server","web"]' 'del(.part_stacks.web)' part_stacks
refuse "a stack entry for a part not listed" '["server","web"]' '.part_stacks.site = .part_stacks.web' part_stacks
refuse "a stack entry with no generator" '["server","web"]' 'del(.part_stacks.web.generator)' part_stacks
refuse "parts without part_stacks" '["server","web"]' 'del(.part_stacks)' part_stacks
# the old part name apple: the message names the three parts that replace it
refuse "the old part apple" '["server","apple"]' . parts
for w in apple macos iphone ipad; do contains "the old part apple: names $w" "\`$w\`" "$out"; done
refuse "a stack entry for the old part apple" '["server","macos"]' '.part_stacks.apple = .part_stacks.macos' part_stacks
for w in apple macos iphone ipad; do contains "a stack entry for apple: names $w" "\`$w\`" "$out"; done
# adapt mode takes no parts
mkdir -p "$tmp/ws/ad/proj"; git -C "$tmp/ws/ad/proj" init -q -b main
printf 'x\n' >"$tmp/ws/ad/proj/a.txt"; git -C "$tmp/ws/ad/proj" add -A; git -C "$tmp/ws/ad/proj" commit -q -m first
jq -n --arg t "$tmp/ws/ad/proj" '{
  mode: "adapt", name: "proj", target: $t, layout: "committed", code_host: "git", dev_branch: "develop", prod_branch: "main",
  dev_deploy: "", prod_deploy: "", check: "true", test_paths: ["test/**"], runtime_paths: ["src/**"], preview: "echo x", preview_stop: "echo y",
  smoke: "", smoke_prod: "", e2e: "", tracker: "file", writes: "ask",
  moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, "landed": null, "release-checked": null, "released": null, "sent-back": null},
  sizes: {}, mutation: "off", lookups: [], parts: ["server", "web"] }' >"$tmp/in/ad.json"
sc ad --answers "$tmp/in/ad.json" --yes
is "adapt with parts: exit" "$EXIT_USAGE" "$rc"
contains "adapt with parts: names parts" parts "$out"

# --- server and web, one repo (the default) ---------------------------------------------------------------------------------------
mkp mono '["server","web"]'; go mono
is "mono: both calls succeed" "0 0" "$r1 $r2"
for d in server web contracts contracts/api contracts/tokens docs/adr scripts; do yes_ "mono: folder $d exists" test -d "$P/$d"; done
for f in contracts/README.md contracts/api/.gitkeep contracts/tokens/.gitkeep; do yes_ "mono: $f exists" test -f "$P/$f"; done
no_ "mono: no contracts/events.json without analytics" test -e "$P/contracts/events.json"
is "mono: the server generator ran in server/" "$P/server" "$(cat "$P/server/where.txt" 2>/dev/null)"
is "mono: the web generator ran in web/" "$P/web" "$(cat "$P/web/where.txt" 2>/dev/null)"
no_ "mono: no generator output at the root" test -e "$P/where.txt"
# the part AGENTS.md files
sa="$(cat "$P/server/AGENTS.md" 2>/dev/null)"; wa="$(cat "$P/web/AGENTS.md" 2>/dev/null)"; ra="$(cat "$P/AGENTS.md" 2>/dev/null)"
[ -n "$sa" ] || bad "mono: server/AGENTS.md is missing or empty"
[ -n "$wa" ] || bad "mono: web/AGENTS.md is missing or empty"
contains "mono: server/AGENTS.md has the check command" "echo check-server" "$sa"
contains "mono: server/AGENTS.md has the lint command" "echo lint-server" "$sa"
contains "mono: web/AGENTS.md has the check command" "echo check-web" "$wa"
contains "mono: web/AGENTS.md has the format command" "echo fmt-web" "$wa"
matches "mono: server rule, domain imports nothing from the project" 'domain.*imports? nothing' "$sa"
matches "mono: server rule, app imports domain" 'app.*imports? domain' "$sa"
matches "mono: server rule, adapters import app and domain" 'adapters.*import.*app.*domain' "$sa"
matches "mono: web rule, domain then data then ui, inward" 'domain.*data.*ui' "$wa"
matches "mono: web rule says inward" 'inward' "$wa"
contains "mono: the root AGENTS.md lists the server part" "server/" "$ra"
contains "mono: the root AGENTS.md lists the web part" "web/" "$ra"
contains "mono: the root AGENTS.md names the task runner file" "Taskfile.yml" "$ra"
# the Taskfile: parsed as YAML, no `task` binary needed
tf="$P/Taskfile.yml"
if [ -f "$tf" ]; then
  cat >"$tmp/taskfile.py" <<'PY'
import json, sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
tasks = doc.get("tasks") or {}
def walk(name, seen=()):
    t = tasks.get(name) or {}
    cmds, dirs = [], []
    if t.get("dir"): dirs.append(t["dir"])
    refs = list(t.get("deps") or [])
    for c in t.get("cmds") or []:
        if isinstance(c, dict) and "task" in c: refs.append(c["task"])
        elif isinstance(c, dict): cmds.append(c.get("cmd", "")); dirs.append(c.get("dir", ""))
        else: cmds.append(str(c))
    for r in refs:
        r = r["task"] if isinstance(r, dict) else r
        if r in seen: continue
        c2, d2 = walk(r, seen + (name,)); cmds += c2; dirs += d2
    return cmds, dirs
print(json.dumps({"version": str(doc.get("version")), "tasks": sorted(tasks), "view": {n: walk(n) for n in tasks}}))
PY
  tj="$(python3 "$tmp/taskfile.py" "$tf" 2>&1)" || { bad "mono: Taskfile.yml is not valid YAML: $tj"; tj='{}'; }
  is "mono: Taskfile version" "$TASKFILE_VERSION" "$(jq -r '.version' <<<"$tj" 2>/dev/null)"
  for t in check format lint test up; do
    jq -e --arg t "$t" '.tasks | index($t) != null' >/dev/null 2>&1 <<<"$tj" || bad "mono: Taskfile.yml has no task '$t'"
  done
  tv() { jq -r --arg t "$1" '.view[$t][0] | join("\n")' <<<"$tj" 2>/dev/null; }
  td() { jq -r --arg t "$1" '.view[$t][1] | join("\n")' <<<"$tj" 2>/dev/null; }
  contains "mono: task check runs the server check" "echo check-server" "$(tv check)"
  contains "mono: task check runs the web check" "echo check-web" "$(tv check)"
  contains "mono: task check runs in server" "server" "$(td check)"
  contains "mono: task check runs in web" "web" "$(td check)"
  contains "mono: task lint runs the server lint" "echo lint-server" "$(tv lint)"
  lacks "mono: task lint has no web command (the web has none)" "check-web" "$(tv lint)"
  contains "mono: task format runs the web format" "echo fmt-web" "$(tv format)"
  lacks "mono: task format has no server command" "echo lint-server" "$(tv format)"
  contains "mono: task up runs the server up" "echo up-server" "$(tv up)"
else
  bad "mono: Taskfile.yml does not exist"
fi
# one agent-kit.json
yes_ "mono: root agent-kit.json exists" test -f "$P/agent-kit.json"
no_ "mono: no agent-kit.json in server/" test -e "$P/server/agent-kit.json"
no_ "mono: no agent-kit.json in web/" test -e "$P/web/agent-kit.json"
mono_check="$(k .check | tr '\n' ' ')"; mono_check="${mono_check% }"
[[ "$mono_check" == "$MONO_FIRST"*"$MONO_LAST" ]] || bad "mono: check is not layout, structure, ..., parts, tests: $mono_check"
contains "mono: check holds the literals check" 'node scripts/lint/code-checks.mjs literals' "$mono_check"
contains "mono: check holds the Vue template check" 'node scripts/lint/code-checks.mjs vue-template' "$mono_check"
yes_ "mono: scripts/check-tests.sh is the template's" cmp -s "$P/scripts/check-tests.sh" "$tpl/check-tests.sh"
is "mono: parts server path" "server" "$(k .parts.server.path)"
is "mono: parts web path" "web" "$(k .parts.web.path)"
contains "mono: parts server check still runs the stack check" "echo check-server" "$(k .parts.server.check)"
contains "mono: parts server check also runs lint (the row defines it)" "echo lint-server" "$(k .parts.server.check)"
lacks "mono: parts web check has no lint command (the row has none)" "lint" "$(k .parts.web.check)"
is "mono: parts web check" "echo check-web" "$(k .parts.web.check)"
is "mono: parts server test_paths hold the part's glob" "true" "$(k '(.parts.server.test_paths | length > 0) and (.parts.server.test_paths | all(endswith("test/**")))')"
is "mono: parts web runtime_paths hold the part's glob" "true" "$(k '(.parts.web.runtime_paths | length > 0) and (.parts.web.runtime_paths | all(endswith("src/**")))')"
for f in check-parts.sh check-layout.sh; do
  yes_ "mono: scripts/$f is the template's" cmp -s "$P/scripts/$f" "$tpl/$f"
  yes_ "mono: scripts/$f is executable in the index" bash -c "git -C '$P' ls-files -s scripts/$f | grep -q '^100755'"
done
# the finished project passes its own checks
(cd "$P" && bash scripts/check-layout.sh >"$tmp/log/mono-layout.out" 2>&1); is "mono: check-layout.sh passes on the new project" 0 "$?"
(cd "$P" && bash scripts/check-parts.sh --all >"$tmp/log/mono-parts.out" 2>&1); is "mono: check-parts.sh --all passes on the new project" 0 "$?"
for f in Taskfile.yml server/AGENTS.md web/AGENTS.md contracts/README.md docs/adr/0001-project-shape.md; do
  yes_ "mono: $f is in the first commit" bash -c "git -C '$P' ls-tree -r --name-only HEAD | grep -qx '$f' || git -C '$P' ls-tree -r --name-only main | grep -qx '$f'"
done
# the ADR
adr="$(cat "$P/docs/adr/0001-project-shape.md" 2>/dev/null)"
[ -n "$adr" ] || bad "mono: docs/adr/0001-project-shape.md is missing or empty"
matches "mono: ADR has a title" '^# ' "$adr"
matches "mono: ADR has a Status heading" '^#+ *Status' "$adr"
matches "mono: ADR has a Context heading" '^#+ *Context' "$adr"
matches "mono: ADR has a Decision heading" '^#+ *Decision' "$adr"
for w in server web contracts clients services domain app adapters Taskfile; do contains "mono: ADR names $w" "$w" "$adr"; done
matches "mono: ADR states the import rule" 'import' "$adr"

# --- site and the clients/ folders -------------------------------------------------------------------------------------------------
mkp clients '["server","site","macos","iphone","ipad","android"]'; go clients
is "clients: both calls succeed" "0 0" "$r1 $r2"
for d in server site clients/macos clients/iphone clients/ipad clients/android contracts; do yes_ "clients: folder $d exists" test -d "$P/$d"; done
for d in web clients/windows clients/linux clients/apple macos android; do no_ "clients: no folder $d" test -e "$P/$d"; done
is "clients: the macos generator ran in clients/macos" "$P/clients/macos" "$(cat "$P/clients/macos/where.txt" 2>/dev/null)"
is "clients: the android generator ran in clients/android" "$P/clients/android" "$(cat "$P/clients/android/where.txt" 2>/dev/null)"
yes_ "clients: clients/macos/AGENTS.md exists" test -f "$P/clients/macos/AGENTS.md"
is "clients: parts macos path" "clients/macos" "$(k .parts.macos.path)"
is "clients: parts site path" "site" "$(k .parts.site.path)"
for w in "macos:the Mac app" "iphone:the iPhone app" "ipad:the iPad app"; do
  contains "clients: clients/${w%%:*}/AGENTS.md says what it is" "${w#*:}" "$(cat "$P/clients/${w%%:*}/AGENTS.md" 2>/dev/null)"
done
(cd "$P" && bash scripts/check-layout.sh >"$tmp/log/clients-layout.out" 2>&1); is "clients: check-layout.sh passes on the new project" 0 "$?"
grep -qxF -- "- $CLIENT_SENTENCE" "$P/docs/adr/0001-project-shape.md" || bad "clients: the ADR does not hold the sentence about clients/"
mkp clients2 '["server","windows","linux"]'; go clients2
is "windows and linux: both calls succeed" "0 0" "$r1 $r2"
for d in clients/windows clients/linux; do yes_ "windows and linux: folder $d exists" test -d "$P/$d"; done

# --- analytics: contracts/events.json only with a web part ----------------------------------------------------------------------
mkp an-web '["server","web"]' ".analytics = \"on\" | .posthog_key = \"$KEY_VALUE\""; go an-web
is "analytics with web: both calls succeed" "0 0" "$r1 $r2"
yes_ "analytics with web: contracts/events.json exists" test -f "$P/contracts/events.json"
yes_ "analytics with web: the consent code is inside web/" test -f "$P/web/src/analytics/consent.ts"
no_ "analytics with web: no consent code at the root" test -e "$P/src/analytics/consent.ts"
mkp an-noweb '["server","site"]' ".analytics = \"on\" | .posthog_key = \"$KEY_VALUE\""; go an-noweb
is "analytics without web: both calls succeed" "0 0" "$r1 $r2"
no_ "analytics without web: no contracts/events.json" test -e "$P/contracts/events.json"
mkp an-off '["server","web"]' '.analytics = "off"'; go an-off
no_ "analytics off: no contracts/events.json" test -e "$P/contracts/events.json"

# --- repo_layout: per-part and one part keep the flat path ----------------------------------------------------------------------
mkp pp '["server","web"]' '.repo_layout = "per-part"'; go pp
is "per-part: both calls succeed" "0 0" "$r1 $r2"
is "per-part: the first part's generator ran at the root" "$P" "$(cat "$P/where.txt" 2>/dev/null)"
for d in server web contracts; do no_ "per-part: no folder $d" test -e "$P/$d"; done
no_ "per-part: no root Taskfile.yml" test -e "$P/Taskfile.yml"
is "per-part: repo_layout is recorded in agent-kit.json" "per-part" "$(k .repo_layout)"
matches "per-part: the hand-over names web as to be scaffolded in its own repo" 'web.*(own repo|own repository|separate repo)|(own repo|own repository|separate repo).*web' "$o2"
mkp one '["server"]'; go one
is "one part: both calls succeed" "0 0" "$r1 $r2"
is "one part: the generator ran at the root" "$P" "$(cat "$P/where.txt" 2>/dev/null)"
no_ "one part: no server/ folder" test -e "$P/server"
no_ "one part: no Taskfile.yml" test -e "$P/Taskfile.yml"
is "one part: agent-kit.json has no parts key" "false" "$(k 'has("parts")')"
mkp onepp '["server"]' '.repo_layout = "per-part"'; go onepp
is "one part with per-part: both calls succeed" "0 0" "$r1 $r2"

# --- the text: SKILL.md and references/layout.md ------------------------------------------------------------------------------------
skill="$sk/SKILL.md"; ref="$sk/references/layout.md"
st="$(cat "$skill" 2>/dev/null)"
[ "$(wc -l <"$skill" | tr -d ' ')" -le "$SKILL_MAX_LINES" ] || bad "SKILL.md is longer than $SKILL_MAX_LINES lines"
matches "SKILL.md: several parts live in one repo by default" 'several parts.*one repo|one repo.*several parts' "$st"
matches "SKILL.md: the technical track sees the layout as a folder tree" 'folder tree' "$st"
matches "SKILL.md: the non-technical track gets the default layout" 'non-technical.*default|default.*non-technical' "$st"
contains "SKILL.md links references/layout.md" "references/layout.md" "$st"
if [ -f "$ref" ]; then
  rt="$(cat "$ref")"
  contains "layout.md holds the sentence about clients/" "$CLIENT_SENTENCE" "$rt"
  lacks "layout.md: no clients/apple" "clients/apple" "$rt"
  contains "the architecture digest holds the sentence about clients/" "$CLIENT_SENTENCE" "$(cat "$src/kit/docs/digests/architecture.md")"
  for h in '## Folders' '## Layers' '## Import rule' '## Checks'; do grep -qxF "$h" "$ref" || bad "layout.md has no heading '$h'"; done
  for w in server web site clients contracts services packages/ check-layout.sh check-parts.sh depguard no-restricted-imports domain adapters; do contains "layout.md names $w" "$w" "$rt"; done
  matches "layout.md: a port only when a use case reaches something outside" 'port.*only when.*(outside)|only when a use case reaches something outside' "$rt"
  matches "layout.md: no interface for code with one implementation and no outside effect" 'no interface.*one implementation|one implementation.*no (outside )?effect' "$rt"
else
  bad "references/layout.md does not exist"
fi
exit "$fails"
