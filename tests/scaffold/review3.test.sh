#!/usr/bin/env bash
# Seven rules for the pipeline's install lines and the scaffold skill's docs, one section each.
#
# Interface these tests fix (the builder implements exactly this):
#   1. An install line for a part or a first-level folder is a subshell, `(cd <dir> && <cmd>)`, on both hosts, so the lines that
#      follow (GitLab runs all script lines in one shell) start in the project root. Executed in one shell, every install runs in
#      its folder and `bash scripts/pipeline.sh check` runs in the root.
#   2. The main-checks job has the same install lines as the check job, before `scripts/pipeline.sh main-checks`. GitHub: its
#      checkout has `fetch-depth: 0`. GitLab: GIT_DEPTH "0" is set in the main-checks job (it is set in the check job only today).
#   3. Adapt mode writes `tag_format` to agent-kit.json: the answer when given, `default` when there is none (the value /release
#      reads as release-YYYY-MM-DD.N). It agrees with the tag filter of the written pipeline.
#   4. release SKILL.md step 8 and stages.md step 8 wait for the production branch's pipeline, not the literal `main`, and give
#      `none` (with a pipeline file) a time limit as `running` has (60 minutes).
#   5. audit.sh fix uses npm in a repo with package-lock.json (or packageManager npm): `npm install -D <tool>`, `npm install` for a
#      missing lockfile, never pnpm and no pnpm-lock.yaml. node_modules is never committed.
#   6. e2e/analytics.spec.ts waits, after Accept, for a request to the event host (eu.i.posthog.com), not the assets host.
#   7. The Waiting entry of the digests README says the reviewer reads the Design pattern names digest, not scaffold or planning.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_OK=0
readonly ARGS_SKIPPED=2
readonly OUT_SHOWN=300
readonly PREVIEW_PORT=4173
readonly DEV_URL="http://localhost:8080"
readonly PROD_URL="https://app.example.test"
readonly MAIN_LINE="scripts/pipeline.sh main-checks"
readonly PNPM_CMD="pnpm install --frozen-lockfile"
readonly GO_CMD="go mod download"
readonly WEB_PART="web"
readonly SERVER_PART="server"
readonly SITE_PART="site"
readonly SUB_DIR="frontend"
readonly GO_VERSION="1.22"
readonly RELEASE_STEP_NO=8
readonly TIME_LIMIT_RE='60 minutes|limit'
readonly ASSETS_WORD="ASSETS"
readonly HOST_CONST="POSTHOG_HOST"
readonly ACCEPT_CONST="ACCEPT"
readonly REVIEWER_WORD="reviewer"
readonly WAITING_HEADING="## Waiting"
readonly WAITING_PATTERNS_AREA="Design pattern names"
readonly NPM_FIXES=("install -D oxlint" "install -D oxfmt" "install -D vitest")
readonly NPM_LOCK="package-lock.json"
readonly PNPM_LOCK="pnpm-lock.yaml"
readonly NODE_SUPPORTED=99
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/ws"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER CI AGENT_KIT_AUDIT_REPLACE_CMD
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
export AGENT_KIT_AUDIT_VULN_CMD="true"
FIX="$src/tests/fixtures/scaffold"
sk="$src/kit/skills/scaffold"
sc="$sk/scripts/scaffold.sh"
au="$sk/scripts/audit.sh"
tpl="$src/kit/templates/project"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

stub="$tmp/stub"; mkdir -p "$stub"
for t in pnpm npm npx; do cp "$FIX/fake-pm.sh" "$stub/$t"; chmod +x "$stub/$t"; done
printf '#!/bin/sh\nexit 0\n' >"$stub/go"; chmod +x "$stub/go"
export PATH="$stub:$PATH"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
bad() { echo "  $1"; fails=$((fails+1)); }
matches() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/ in: $(head -c "$OUT_SHOWN" <<<"$3")"; fails=$((fails+1)); }; }
unmatches() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: unexpected match for /$2/ in: $(head -c "$OUT_SHOWN" <<<"$3")"; fails=$((fails+1)); }; }
before() {
  local a b
  a="$(grep -nF -- "$3" <<<"$2" | head -1 | cut -d: -f1)"; b="$(grep -nF -- "$4" <<<"$2" | head -1 | cut -d: -f1)"
  { [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; } || bad "$1: '$3' is not before '$4'"
}
sc() {
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" PM_LOG="$tmp/log/$c.pm" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
# jobof FILE KIND NAME: the body of one job of a pipeline file (github: two-space key under jobs; gitlab: top-level key)
jobof() {
  case "$2" in
    github) awk -v n="$3" '$0 == "  " n ":" {f=1;next} f&&/^  [a-z0-9-]+:/{f=0} f' "$1" ;;
    gitlab) awk -v n="$3" '$0 == n ":" {f=1;next} f&&/^[a-z]/{f=0} f' "$1" ;;
  esac
}
pipefile() { case "$1" in github) echo ".github/workflows/pipeline.yml" ;; gitlab) echo ".gitlab-ci.yml" ;; esac; }
# script_lines BODY KIND: the commands of a job, one per line, the way the host hands them to a shell
script_lines() {
  case "$2" in
    github) sed -n 's/^ *- run: //p' <<<"$1" ;;
    gitlab) awk '/^  script:/{f=1;next} f&&/^  [a-z]/{f=0} f' <<<"$1" | sed -n 's/^ *- //p' ;;
  esac
}
# install_lines BODY: the lines of a job body that install dependencies
install_lines() { { grep -E 'install|mod download|npm ci' <<<"$1" || true; } | sed 's/^ *- \(run: \)\?//'; }

# --- fixtures: parts in one repo, a flat project, adapted repositories (as install.test.sh) --------------------------------------
cat >"$tmp/part-gen.sh" <<'GEN'
#!/bin/sh
mkdir -p test src
echo 'exit 0' >test/app.test.sh
echo 'x' >src/main.txt
GEN
printf '#!/bin/sh\nmkdir -p test src\necho "exit 0" >test/app.test.sh\necho x >src/main.txt\nprintf "module demo-app\\n\\ngo %s\\n" >go.mod\n' "$GO_VERSION" >"$tmp/go-gen.sh"
cat >"$tmp/web-gen.sh" <<'GEN'
#!/bin/sh
mkdir -p src test
printf '{\n  "name": "demo-app",\n  "version": "0.0.0",\n  "private": true,\n  "type": "module",\n  "scripts": { "test": "vitest run" },\n  "dependencies": { "vue": "^3.5.0" }\n}\n' >package.json
echo 'exit 0' >test/app.test.sh
echo 'x' >src/main.ts
GEN
stack() {
  jq -n --arg g "sh $1" --argjson n "$2" --arg pm "$3" --arg port "$PREVIEW_PORT" '{
    generator: $g, needs: $n, check: "true", test_file: "test/app.test.sh", test_paths: ["test/**"],
    runtime_paths: ["src/**"], package_manager: $pm, preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped" }'
}
OWN='.hosting = "own-machine" | .dev_address = "'"$DEV_URL"'" | .prod_address = "'"$PROD_URL"'" | .tag_format = "semver"'
mkm() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --argjson m "$tpl_moments" --arg host "$2" \
    --argjson s "$(stack "$tmp/go-gen.sh" '["sh","go"]' none)" --argjson w "$(stack "$tmp/web-gen.sh" '["sh"]' pnpm)" \
    --argjson si "$(stack "$tmp/part-gen.sh" '["sh"]' none)" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "pnpm", tracker: "file", writes: "auto", moments: $m, code_host: $host, account: "me",
    visibility: "private", design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: [],
    repo_layout: "one-repo", parts: ["server", "web", "site"], part_stacks: {server: ($s + {profile: "go-server"}), web: $w, site: $si} }' | jq "$OWN" >"$tmp/in/$1.json"
  A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"
}
mkflat() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --arg port "$PREVIEW_PORT" --argjson m "$tpl_moments" --arg host "$2" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "pnpm", generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh",
    runtime_paths: ["src/**", "package.json"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: $host, account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: [] }' | jq "$OWN" >"$tmp/in/$1.json"
  A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"
}
go() {
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/$1.files.json" 2>/dev/null || echo '{}' >"$tmp/in/$1.files.json"
  sc "$1" --answers "$A" --generator-files "$tmp/in/$1.files.json" --yes; r2=$rc
}
fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for e in "$src"/kit/*; do n="$(basename "$e")"; case "$n" in bin|skills) ;; *) ln -s "$e" "$fk/$n" ;; esac; done
for e in "$src"/kit/bin/*; do n="$(basename "$e")"; [ "$n" = doctor ] || ln -s "$e" "$fk/bin/$n"; done
cp -R "$sk" "$fk/skills/scaffold"
printf '#!/bin/sh\necho "doctor: stub"\nexit 0\n' >"$fk/bin/doctor"; chmod +x "$fk/bin/doctor"
fksc="$fk/skills/scaffold/scripts/scaffold.sh"
arepo() {
  local c="$1" f p="$tmp/ws/$1/proj"; shift
  mkdir -p "$p/src"; git -C "$p" init -q -b main
  printf 'echo hello\n' >"$p/src/app.sh"; printf '# Proj\n' >"$p/README.md"; printf '# Rules\n\nUse tabs.\n' >"$p/AGENTS.md"; printf '@AGENTS.md\n' >"$p/CLAUDE.md"
  for f in "$@"; do mkdir -p "$(dirname "$p/$f")"; printf 'x\n' >"$p/$f"; done
  git -C "$p" add -A; git -C "$p" commit -q -m first; git -C "$p" branch develop
}
# go_profile CASE: the answers filter that names the profile of a repository with a Go module
go_profile() {
  if [ -f "$tmp/ws/$1/proj/go.mod" ] || [ -f "$tmp/ws/$1/proj/$SERVER_PART/go.mod" ]; then echo '.profile = "go-server"'; else echo .; fi
}
# aans CASE HOST [FILTER]: adapt answers, own-machine, semver unless the filter changes it
aans() {
  jq -n --arg t "$tmp/ws/$1/proj" --arg host "$2" --arg port "$PREVIEW_PORT" --arg da "$DEV_URL" --arg pa "$PROD_URL" '{
    mode: "adapt", name: "proj", target: $t, layout: "committed", code_host: $host,
    dev_branch: "develop", prod_branch: "main", dev_deploy: "", prod_deploy: "",
    check: "true", test_paths: ["test/**"], runtime_paths: ["src/**"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    smoke: "", smoke_prod: "", e2e: "echo e2e", tracker: "file", writes: "ask",
    moments: {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null,
      "landed": null, "release-checked": null, "released": null, "sent-back": null},
    sizes: {}, mutation: "off", lookups: [], hosting: "own-machine", dev_address: $da, prod_address: $pa, tag_format: "semver"
  }' | jq "$(go_profile "$1")" | jq "${3:-.}" >"$tmp/in/$1.json"
  AA="$tmp/in/$1.json"
}
# adapted CASE HOST FILTER FILE...: adapt the repository; KT is the tree of the kit-setup branch
adapted() {
  local c="$1" h="$2" filt="$3"; shift "$((ARGS_SKIPPED + 1))"
  arepo "$c" "$@"; aans "$c" "$h" "$filt"
  SC="$fksc" sc "$c" --answers "$AA" --yes; unset SC
  is "adapt $c: exit" "$EXIT_OK" "$rc"
  [ "$rc" = "$EXIT_OK" ] || echo "  adapt $c output: $(head -c "$OUT_SHOWN" <<<"$out")"
  rm -rf "${tmp:?}/k-$c"; mkdir -p "$tmp/k-$c"; git -C "$tmp/ws/$c/proj" archive kit-setup | tar -x -C "$tmp/k-$c"
  KT="$tmp/k-$c"
}

# --- 1. install lines run in their folder; the check line runs in the root -----------------------------------------------------------
rec="$tmp/rec"; mkdir -p "$rec"
for t in pnpm npm go; do
  printf '#!/bin/sh\nprintf "%%s|%%s\\n" "$(basename "$0") $*" "$PWD" >>"$REC_LOG"\nexit 0\n' >"$rec/$t"; chmod +x "$rec/$t"
done
# run_check CASE BODY KIND: run the check job's lines in one shell in a fake tree; sets root and reclog
run_check() {
  root="$tmp/fake-$1"; reclog="$tmp/log/$1.rec"; : >"$reclog"
  mkdir -p "$root/scripts" "$root/$WEB_PART" "$root/$SERVER_PART" "$root/$SUB_DIR" "$root/$SITE_PART"
  printf '#!/bin/sh\nprintf "%%s|%%s\\n" "$*" "$PWD" >>"$REC_LOG"\n' >"$root/scripts/pipeline.sh"
  script_lines "$2" "$3" >"$tmp/log/$1.script"
  [ -s "$tmp/log/$1.script" ] || bad "$1: no script lines found in the check job"
  (cd "$root" && env PATH="$rec:$PATH" REC_LOG="$reclog" sh -e "$tmp/log/$1.script") >/dev/null 2>&1 || bad "$1: the script lines did not all run (a later line left the root)"
}
for host in github gitlab; do
  mkm "mono-$host" "$host"; go "mono-$host"
  is "mono/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(jobof "$P/$(pipefile "$host")" "$host" check)"
  contains "mono/$host: the web install is a subshell" "($(printf 'cd %s && %s' "$WEB_PART" "$PNPM_CMD"))" "$body"
  contains "mono/$host: the server download is a subshell" "($(printf 'cd %s && %s' "$SERVER_PART" "$GO_CMD"))" "$body"
  run_check "mono-$host" "$body" "$host"
  log="$(cat "$reclog")"
  contains "mono/$host: pnpm ran in the web folder" "$PNPM_CMD|$root/$WEB_PART" "$log"
  contains "mono/$host: go ran in the server folder" "$GO_CMD|$root/$SERVER_PART" "$log"
  contains "mono/$host: the check ran in the project root" "check|$root" "$log"
  [ "$(tail -n1 "$reclog")" = "check|$root" ] || bad "mono/$host: the last call is not the check in the root"
done
for host in github gitlab; do
  adapted "ad-sub-$host" "$host" . "$SUB_DIR/pnpm-lock.yaml" "$SERVER_PART/go.mod"
  body="$(jobof "$KT/$(pipefile "$host")" "$host" check)"
  contains "adapt/$host: the frontend install is a subshell" "(cd $SUB_DIR && $PNPM_CMD)" "$body"
  contains "adapt/$host: the server download is a subshell" "(cd $SERVER_PART && $GO_CMD)" "$body"
  run_check "ad-sub-$host" "$body" "$host"
  log="$(cat "$reclog")"
  contains "adapt/$host: pnpm ran in the frontend folder" "$PNPM_CMD|$root/$SUB_DIR" "$log"
  contains "adapt/$host: go ran in the server folder" "$GO_CMD|$root/$SERVER_PART" "$log"
  [ "$(tail -n1 "$reclog")" = "check|$root" ] || bad "adapt/$host: the last call is not the check in the root"
done

# --- 2. main-checks installs and has the full history ---------------------------------------------------------------------------------
# main_same LABEL FILE KIND: the install lines of the check job are all in main-checks, before its pipeline line
main_same() {
  local want mb cb l
  cb="$(jobof "$2" "$3" check)"; mb="$(jobof "$2" "$3" main-checks)"
  want="$(install_lines "$cb")"
  [ -n "$want" ] || bad "$1: the check job has no install line to compare"
  [ -n "$mb" ] || bad "$1: no main-checks job found"
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    contains "$1: main-checks has '$l'" "$l" "$mb"
    before "$1: main-checks installs before its step" "$mb" "$l" "$MAIN_LINE"
  done <<<"$want"
  case "$3" in
    github) contains "$1: the main-checks checkout has the full history" "fetch-depth: 0" "$mb" ;;
    gitlab)
      if ! grep -qF 'GIT_DEPTH: "0"' <<<"$mb" && ! awk '/^variables:/{f=1;next} f&&/^[a-z]/{f=0} f' "$2" | grep -qF 'GIT_DEPTH: "0"'; then bad "$1: GIT_DEPTH is not 0 for main-checks"; fi ;;
  esac
}
for host in github gitlab; do
  mkflat "flat-$host" "$host"; go "flat-$host"
  is "flat/$host: both calls succeed" "0 0" "$r1 $r2"
  main_same "flat pnpm/$host" "$P/$(pipefile "$host")" "$host"
  main_same "mono/$host" "$tmp/ws/mono-$host/demo-app/$(pipefile "$host")" "$host"
  main_same "adapt/$host" "$tmp/k-ad-sub-$host/$(pipefile "$host")" "$host"
done

# --- 3. adapt writes tag_format to agent-kit.json -------------------------------------------------------------------------------------
for host in github gitlab; do
  adapted "ad-tf-sem-$host" "$host" '.tag_format = "semver"' pnpm-lock.yaml
  is "adapt/$host semver: agent-kit.json tag_format" "semver" "$(jq -r '.tag_format // "absent"' "$KT/agent-kit.json" 2>&1)"
  unmatches "adapt/$host semver: the pipeline has no default tag filter" 'release-' "$(grep -v '^[[:space:]]*#' "$KT/$(pipefile "$host")")"
  adapted "ad-tf-def-$host" "$host" 'del(.tag_format)' pnpm-lock.yaml
  is "adapt/$host no tag_format: agent-kit.json says default" "default" "$(jq -r '.tag_format // "absent"' "$KT/agent-kit.json" 2>&1)"
  matches "adapt/$host no tag_format: the pipeline tag filter is release-" 'release-' "$(grep -v '^[[:space:]]*#' "$KT/$(pipefile "$host")")"
done

# --- 4. /release waits for the production branch's pipeline, and none has a limit -------------------------------------------------------
step8="$(grep -E "^$RELEASE_STEP_NO\. \*\*Tag and production" "$src/kit/skills/release/SKILL.md")"
st8="$(grep -E "^$RELEASE_STEP_NO\. After the merge, wait for the main pipeline" "$src/kit/docs/stages.md")"
[ -n "$step8" ] || bad "release SKILL.md: step 8 not found"
[ -n "$st8" ] || bad "stages.md: the step that waits for the main pipeline is not found"
for pair in "SKILL.md|$step8" "stages.md|$st8"; do
  n="${pair%%|*}"; t="${pair#*|}"
  unmatches "$n: the pipeline command does not hard-code main" 'code-host pipeline main' "$t"
  matches "$n: the pipeline command takes the production branch" 'pipeline[^;.]*(<production branch>|<prod branch>|production branch)' "$t"
  clause="$(tr '.;' '\n\n' <<<"$t" | grep -i 'none' | grep -Ei 'wait' || true)"
  matches "$n: a clause lets none wait and gives it a time limit" "$TIME_LIMIT_RE" "$clause"
done

# --- 5. audit fix uses npm in an npm repo, and never commits node_modules ----------------------------------------------------------------
nbin="$tmp/nbin"; mkdir -p "$nbin"
cat >"$nbin/npm" <<'FAKE'
#!/bin/sh
printf 'npm %s\n' "$*" >>"$TOOL_LOG"
mkdir -p node_modules/some-dep; echo x >node_modules/some-dep/index.js
echo '{"lockfileVersion": 3}' >package-lock.json
if [ "$1 $2" = "install -D" ]; then jq --arg n "$3" '.devDependencies[$n] = "1.0.0"' package.json >package.json.new && mv package.json.new package.json; fi
exit 0
FAKE
cat >"$nbin/pnpm" <<'FAKE'
#!/bin/sh
printf 'pnpm %s\n' "$*" >>"$TOOL_LOG"
mkdir -p node_modules/some-dep; echo x >node_modules/some-dep/index.js
echo "lockfileVersion: fake" >pnpm-lock.yaml
exit 0
FAKE
chmod +x "$nbin/npm" "$nbin/pnpm"
# mkn NAME PACKAGE_JSON LOCK: a repository whose manifest has a test script only; LOCK is a lockfile name or empty
mkn() {
  r="$tmp/$1"; mkdir -p "$r"; git -C "$r" init -q -b main
  printf '%s\n' "$2" >"$r/package.json"; printf '%s\n' "$NODE_SUPPORTED" >"$r/.nvmrc"
  if [ -n "$3" ]; then printf 'lock\n' >"$r/$3"; fi
  git -C "$r" add -A; git -C "$r" commit -q -m init
}
fix_npm() {   # fix_npm NAME: run the fix, set tools (the tool log) and tree (every file in HEAD)
  : >"$tmp/log/$1.tools"
  PATH="$nbin:$PATH" TOOL_LOG="$tmp/log/$1.tools" bash "$au" fix "$r" --check "true" >"$tmp/log/$1.out" 2>&1
  tools="$(cat "$tmp/log/$1.tools")"; tree="$(git -C "$r" ls-tree -r --name-only HEAD)"
}
mkn npm-lock '{"name":"x","scripts":{"build":"true"}}' "$NPM_LOCK"
fix_npm npm-lock
for f in "${NPM_FIXES[@]}"; do contains "npm repo: the fix runs 'npm $f'" "npm $f" "$tools"; done
unmatches "npm repo: pnpm is never run" '^pnpm' "$tools"
unmatches "npm repo: no pnpm lockfile is committed" "$PNPM_LOCK" "$tree"
unmatches "npm repo: node_modules is not committed" 'node_modules' "$tree"
mkn npm-nolock '{"name":"x","packageManager":"npm@10.0.0","scripts":{"build":"true"}}' ""
fix_npm npm-nolock
contains "npm repo without a lockfile: the fix runs npm install" "npm install" "$tools"
unmatches "npm repo without a lockfile: pnpm is never run" '^pnpm' "$tools"
unmatches "npm repo without a lockfile: no pnpm lockfile is committed" "$PNPM_LOCK" "$tree"
unmatches "npm repo without a lockfile: node_modules is not committed" 'node_modules' "$tree"
contains "npm repo without a lockfile: the lockfile is committed" "$NPM_LOCK" "$tree"
# a pnpm repo keeps pnpm, and its node_modules is not committed either
mkn pnpm-lock '{"name":"x","scripts":{"build":"true"}}' "$PNPM_LOCK"
fix_npm pnpm-lock
contains "pnpm repo: the fix runs pnpm add" "pnpm add -D oxlint" "$tools"
unmatches "pnpm repo: npm is never run" '^npm' "$tools"
unmatches "pnpm repo: node_modules is not committed" 'node_modules' "$tree"

# --- 6. the analytics spec waits for the event host after consent -------------------------------------------------------------------------
spec="$src/kit/templates/analytics/web/e2e/analytics.spec.ts"
# the click of the button that the spec's ACCEPT constant names, and that constant holds the button text
accept_click="ACCEPT\\)\\.click\\(\\)"
matches "analytics spec: $ACCEPT_CONST names the Accept button" "const $ACCEPT_CONST = \{ name: \"Accept\" \}" "$(cat "$spec")"
after="$(awk -v c="$accept_click" '$0 ~ c && !d {f=1; next} f&&/localStorage\.getItem/{f=0; d=1} f' "$spec")"
before_click="$(awk -v c="$accept_click" '$0 ~ c {exit} {print}' "$spec")"
after="$(grep -v '^[[:space:]]*//' <<<"$after")"
[ -n "$after" ] || bad "analytics spec: no wait found after the Accept click"
matches "analytics spec: after Accept it waits for the event host" "\\b$HOST_CONST\\b" "$after"
unmatches "analytics spec: after Accept it does not accept the list of hosts" "${HOST_CONST}S" "$after"
unmatches "analytics spec: after Accept it does not accept the assets host" "$ASSETS_WORD" "$after"
contains "analytics spec: the assets host is still allowed for the script (the route)" "POSTHOG_ASSETS_HOST" "$(cat "$spec")"
contains "analytics spec: nothing is sent before consent" "expect(seen).toEqual([])" "$before_click"

# --- 7. the Waiting entry names the reviewer ------------------------------------------------------------------------------------------
waiting="$(awk -v h="$WAITING_HEADING" '$0 == h {f=1; next} /^## / {f=0} f' "$src/kit/docs/digests/README.md")"
entry="$(grep -F -- "$WAITING_PATTERNS_AREA" <<<"$waiting" || true)"
[ -n "$entry" ] || bad "digests README: no waiting entry for $WAITING_PATTERNS_AREA"
matches "digests README: the Design pattern names entry names the reviewer" "$REVIEWER_WORD" "$entry"
unmatches "digests README: the entry does not name scaffold or planning" 'scaffold|planning' "$entry"

[ "$fails" = 0 ] && echo "review3: all tests pass"
exit "$fails"
